@testable import CaptureComparison
import Foundation
import GamePresentation
import SandboxScenarios
import SimulationCore
import XCTest

/// The package always builds CaptureComparison with its test bundles, so a
/// missing executable is a build failure, not a reason to skip.
private struct MissingCaptureExecutable: LocalizedError {
    let path: String
    var errorDescription: String? {
        "CaptureComparison executable not found at \(path); the package build "
        + "should have produced it next to SandboxScenariosTests.xctest"
    }
}

/// A shell script standing in for ffmpeg. It records its pid, its parent's
/// pid, and the output path it was given (the partial file, which it creates),
/// then prints "stub ffmpeg: exit 1" to stderr and exits 1.
private struct FFmpegStub {
    enum Behavior {
        /// Exits without reading a byte, so the renderer's next write hits a closed pipe.
        case exitBeforeReading
        /// Reads its input to the end (recording the byte count), then exits.
        case drainThenExit
    }

    let root: String
    var ffmpeg: String { root + "/bin/ffmpeg" }
    var record: String { root + "/record" }
    var out: String { root + "/out" }

    func recorded(_ name: String) -> String? {
        (try? String(contentsOfFile: record + "/" + name, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func outContents() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: out)) ?? ["<cannot list \(out)>"]
    }
}

/// Set from the watchdog's timer queue, read on the test's thread.
private final class WatchdogState: @unchecked Sendable {
    private let lock = NSLock()
    private var firedFlag = false
    let child: Process?

    init(child: Process?) { self.child = child }

    var fired: Bool { lock.withLock { firedFlag } }
    func fire() { lock.withLock { firedFlag = true } }
}

final class ScenarioCaptureTests: XCTestCase {
    private var outDirectory: String { NSTemporaryDirectory() }

    private func assertParseFails(_ arguments: [String], _ expected: ScenarioCommandError,
                                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try ScenarioCommand.parse(arguments), file: file, line: line) { error in
            XCTAssertEqual(error as? ScenarioCommandError, expected, file: file, line: line)
            XCTAssertFalse(String(describing: error).isEmpty, file: file, line: line)
        }
    }

    // MARK: - Argument parsing

    /// Without a scenario flag the legacy `--ref` capture path runs unchanged.
    func testLegacyArgumentsAreNotAScenarioCommand() throws {
        XCTAssertNil(try ScenarioCommand.parse([]))
        XCTAssertNil(try ScenarioCommand.parse(["--ref", "main", "--ticks", "30", "--world-type", "cave", "--out", "x.mp4"]))
    }

    func testListParses() throws {
        XCTAssertEqual(try ScenarioCommand.parse(["--list-scenarios"]), .list)
        assertParseFails(["--list-scenarios", "--width", "100"], .listTakesNoArguments)
        assertParseFails(["--list-scenarios", "--scenario", "lava-meets-water"], .conflictingModes)
    }

    func testRenderParsesWithDefaultsAndExplicitSize() throws {
        let out = outDirectory + "/x.mp4"
        XCTAssertEqual(try ScenarioCommand.parse(["--scenario", "lava-meets-water", "--out", out]),
                       .render(id: "lava-meets-water", outPath: out, width: 800, height: 450))
        XCTAssertEqual(try ScenarioCommand.parse(["--out", out, "--height", "180", "--scenario", "a", "--width", "320"]),
                       .render(id: "a", outPath: out, width: 320, height: 180))
    }

    func testMissingScenarioIdRejected() {
        assertParseFails(["--scenario"], .missingScenarioId)
        assertParseFails(["--scenario", "--out", outDirectory + "/x.mp4"], .missingScenarioId)
    }

    func testScenarioWithRefRejected() {
        assertParseFails(["--scenario", "lava-meets-water", "--out", outDirectory + "/x.mp4", "--ref", "main"], .scenarioWithRef)
        assertParseFails(["--ref", "main", "--scenario", "lava-meets-water"], .scenarioWithRef)
    }

    func testOutValidated() {
        assertParseFails(["--scenario", "a"], .missingOut)
        assertParseFails(["--scenario", "a", "--out"], .missingOut)
        assertParseFails(["--scenario", "a", "--out", outDirectory + "/x.png"], .outNotMP4(outDirectory + "/x.png"))
        let missing = outDirectory + "/no-such-directory-\(UUID().uuidString)"
        assertParseFails(["--scenario", "a", "--out", missing + "/x.mp4"], .outDirectoryMissing(missing))
    }

    func testSizeAndUnknownArgumentsRejected() {
        let out = outDirectory + "/x.mp4"
        assertParseFails(["--scenario", "a", "--out", out, "--width", "321"], .invalidSize("--width", "321"))
        assertParseFails(["--scenario", "a", "--out", out, "--height", "0"], .invalidSize("--height", "0"))
        assertParseFails(["--scenario", "a", "--out", out, "--height", "-2"], .invalidSize("--height", "-2"))
        assertParseFails(["--scenario", "a", "--out", out, "--width"], .invalidSize("--width", nil))
        assertParseFails(["--scenario", "a", "--out", out, "--ticks", "30"], .unknownArgument("--ticks"))
        assertParseFails(["--scenario", "a", "--out", out, "--scenario", "b"], .repeatedArgument("--scenario"))
    }

    /// An unknown id fails before ffmpeg starts, so no output file appears.
    func testUnknownScenarioFailsWithoutCreatingAFile() throws {
        let out = outDirectory + "/unknown-\(UUID().uuidString).mp4"
        let command = try XCTUnwrap(ScenarioCommand.parse(["--scenario", "no-such-scenario", "--out", out]))
        XCTAssertThrowsError(try command.execute()) { error in
            XCTAssertEqual(error as? ScenarioCommandError, .unknownScenario("no-such-scenario"))
            XCTAssertTrue(String(describing: error).contains("--list-scenarios"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: out))
    }

    // MARK: - Render

    /// Renders every catalog scenario, Cave Run and streamed, into a counting
    /// sink: exactly ceil(durationTicks / 2) frames of the requested size, a
    /// caption band with white text, no frame with an unloaded visible chunk,
    /// and a final fingerprint equal to the scenario's end state at two output
    /// sizes (rendering only reads state). Frames are not retained.
    func testRenderStreamsCeilHalfDurationFramesAndKeepsTheFingerprint() throws {
        for scenario in SandboxCatalog.all {
            let endState = try scenario.endStateFingerprint(streamedResidency: StreamedRunCamera())

            var frames = 0
            var captionHasWhite = false
            let small = try ScenarioRender.render(scenario, width: 160, height: 90) { frame in
                XCTAssertEqual(frame.count, 160 * 90 * 4)
                if frames == 0 {
                    for y in 0..<20 {
                        for x in 0..<160 {
                            let i = (y * 160 + x) * 4
                            if frame[i] == 255 && frame[i + 1] == 255 && frame[i + 2] == 255 { captionHasWhite = true }
                        }
                    }
                }
                frames += 1
            }
            XCTAssertEqual(frames, (scenario.durationTicks + 1) / 2, scenario.id)
            XCTAssertEqual(small.frameCount, frames, scenario.id)
            XCTAssertTrue(captionHasWhite, "\(scenario.id): caption text is drawn")
            XCTAssertEqual(small.finalFingerprint, endState, scenario.id)
            XCTAssertEqual(small.framesWithUnloadedChunks, 0, scenario.id)

            let large = try ScenarioRender.render(scenario, width: 320, height: 180) { _ in }
            XCTAssertEqual(large.finalFingerprint, endState, scenario.id)
            XCTAssertEqual(large.framesWithUnloadedChunks, 0, scenario.id)
        }
    }

    /// Every material reaches the rasterizer: one 3x3 compartment per material,
    /// walled in by `.sanctuaryWall`, and each rendered frame is checked against
    /// a mirror runner stepped to the same tick.
    func testRenderDrawsEveryMaterialInView() throws {
        let authored = Material.allCases.filter { $0 != .empty }
        let rows = (authored.count + 8) / 9
        XCTAssertLessThanOrEqual(4 * rows + 1, 32 - 2)
        var shapes = [SandboxShape(.sanctuaryWall, SandboxRect(x: 1, y: 1, width: 37, height: 4 * rows + 1))]
        for (i, material) in authored.enumerated() {
            let rect = SandboxRect(x: 2 + 4 * (i % 9), y: 2 + 4 * (i / 9), width: 3, height: 3)
            shapes.append(SandboxShape(material, rect))
        }
        let scenario = SandboxFixture.scenario(
            id: "all-materials", title: "All materials", durationTicks: 3,
            worldWidth: 64, worldHeight: 32, shapes: shapes, player: CellPosition(x: 44, y: 1),
            camera: SandboxCamera(center: CellPosition(x: 32, y: 16), longEdgeCells: 64))

        let width = 128
        let height = 64
        let cave = try XCTUnwrap(scenario.cave)
        let worldBounds = FixtureViewport.CellRange(x: 0...cave.worldWidth - 1, y: 0...cave.worldHeight - 1)
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: Double(width), drawableHeight: Double(height),
                                                     center: cave.camera.center,
                                                     longEdgeCells: cave.camera.longEdgeCells,
                                                     worldBounds: worldBounds))
        let visibleX = viewport.visibleCellRange.x.clamped(to: worldBounds.x)
        let visibleY = viewport.visibleCellRange.y.clamped(to: worldBounds.y)

        var mirror = try SandboxRunner(scenario: scenario)
        var frames = 0
        let result = try ScenarioRender.render(scenario, width: width, height: height) { frame in
            XCTAssertEqual(frame.count, width * height * 4)
            let target = min((frames + 1) * ScenarioRender.ticksPerFrame, scenario.durationTicks)
            while mirror.tick < target { try mirror.step() }
            let snapshot = mirror.run.simulation.snapshot
            var seen: Set<Material> = []
            for y in visibleY {
                for x in visibleX {
                    seen.insert(try snapshot.material(at: CellPosition(x: x, y: y)))
                }
            }
            XCTAssertEqual(seen, Set(Material.allCases), "frame \(frames)")
            frames += 1
        }
        XCTAssertEqual(result.frameCount, (scenario.durationTicks + 1) / 2)
        XCTAssertEqual(frames, result.frameCount)
        XCTAssertTrue(mirror.isFinished)
        XCTAssertEqual(result.finalFingerprint, mirror.fingerprint)
    }

    /// Every scenario frame is lit: the cells pass through the game's light
    /// map over `ScenarioRender.ambientLevel` before upscale and caption: each
    /// channel is its base value times `ambientLevel` plus the light there. The
    /// exit marker is drawn over the lit cells afterward.
    func testRenderAppliesLightingOverScenarioAmbient() throws {
        XCTAssertGreaterThan(ScenarioRender.ambientLevel, RenderLightSource.defaultAmbientLevel)
        XCTAssertLessThan(ScenarioRender.ambientLevel, 1)
        let scenario = SandboxFixture.scenario(durationTicks: 2)
        let width = 128
        let height = 128
        let cave = try XCTUnwrap(scenario.cave)
        let worldBounds = FixtureViewport.CellRange(x: 0...cave.worldWidth - 1, y: 0...cave.worldHeight - 1)
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: Double(width), drawableHeight: Double(height),
                                                     center: cave.camera.center,
                                                     longEdgeCells: cave.camera.longEdgeCells,
                                                     worldBounds: worldBounds))
        var mirror = try SandboxRunner(scenario: scenario)
        try mirror.step()
        try mirror.step()
        let run = mirror.run
        let snapshot = run.simulation.snapshot
        let unlit = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: run.character,
                                            creatures: run.creatures, pickups: run.pickups, frame: 0).pixels
        let light = FixturePixels.lightMap(snapshot: snapshot, viewport: viewport, character: run.character)
        let lit = ScenarioRender.litCells(run, viewport: viewport, frame: 0)

        var dimmed = 0
        for pixel in 0..<(viewport.columns * viewport.rows) {
            let offset = pixel * 4
            for channel in offset..<(offset + 3) {
                let factor = min(max(ScenarioRender.ambientLevel + Float(light[channel]) / 255, 0), LightingPass.maxBrightness)
                let expected = min(255, (Float(unlit[channel]) * factor).rounded(.toNearestOrEven))
                XCTAssertEqual(lit[channel], UInt8(expected), "pixel \(pixel)")
                if lit[channel] < unlit[channel] { dimmed += 1 }
            }
            XCTAssertEqual(lit[offset + 3], unlit[offset + 3])
        }
        XCTAssertGreaterThan(dimmed, 0, "cells away from light are dimmed toward the ambient")

        let frameCells = ScenarioRender.frameCells(run, viewport: viewport, frame: 0)
        XCTAssertNotEqual(frameCells, lit, "the exit marker is drawn over the lit cells")
        var expectedFrame = upscaleNearest(frameCells, fromWidth: viewport.columns, fromHeight: viewport.rows,
                                           toWidth: width, toHeight: height)
        DisplayListRaster.composite(onto: &expectedFrame, ScenarioRender.captionList(title: scenario.title, width: width, height: height))
        var frames: [[UInt8]] = []
        _ = try ScenarioRender.render(scenario, width: width, height: height) { frames.append($0) }
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames.first, expectedFrame, "the rendered frame is the lit frame with the exit marker")
    }

    /// An opted-in scenario's frames carry that tick's health in the caption;
    /// every other caption is the title alone.
    func testCaptionShowsEachFramesHealthOnlyWhenOptedIn() throws {
        let plain = SandboxFixture.scenario()
        XCTAssertFalse(plain.showsPlayerHealth)
        XCTAssertEqual(ScenarioRender.captionTitle(plain, health: 57), plain.title)

        let scenario = try XCTUnwrap(SandboxCatalog.scenario(id: "hazard-damage-ticks"))
        XCTAssertEqual(ScenarioRender.captionTitle(scenario, health: 57), "\(scenario.title)  HP 57")

        let width = 640
        let height = 360
        let cave = try XCTUnwrap(scenario.cave)
        let worldBounds = FixtureViewport.CellRange(x: 0...cave.worldWidth - 1, y: 0...cave.worldHeight - 1)
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: Double(width), drawableHeight: Double(height),
                                                     center: cave.camera.center,
                                                     longEdgeCells: cave.camera.longEdgeCells,
                                                     worldBounds: worldBounds))
        var mirror = try SandboxRunner(scenario: scenario)
        var frames = 0
        var shownHealth: Set<Int> = []
        _ = try ScenarioRender.render(scenario, width: width, height: height) { frame in
            let target = min((frames + 1) * ScenarioRender.ticksPerFrame, scenario.durationTicks)
            while mirror.tick < target { try mirror.step() }
            let run = mirror.run
            let cells = ScenarioRender.frameCells(run, viewport: viewport, frame: UInt64(frames))
            var expected = upscaleNearest(cells, fromWidth: viewport.columns, fromHeight: viewport.rows,
                                          toWidth: width, toHeight: height)
            let title = ScenarioRender.captionTitle(scenario, health: run.health)
            DisplayListRaster.composite(onto: &expected, ScenarioRender.captionList(title: title, width: width, height: height))
            XCTAssertEqual(frame, expected, "frame \(frames), health \(run.health)")
            shownHealth.insert(run.health)
            frames += 1
        }
        XCTAssertGreaterThan(shownHealth.count, 10, "the caption value changes as health falls")
    }

    func testOddAndSingleTickDurationsEndOnTheFinalFrame() throws {
        for (ticks, expected) in [(1, 1), (2, 1), (5, 3)] {
            let result = try ScenarioRender.render(SandboxFixture.scenario(durationTicks: ticks), width: 64, height: 64) { _ in }
            XCTAssertEqual(result.frameCount, expected, "\(ticks) ticks")
        }
    }

    func testCaptionFallsBackToScaleOneWhenTooWide() {
        let title = String(repeating: "W", count: 48)
        let narrow = ScenarioRender.captionList(title: title, width: 320, height: 180)
        let wide = ScenarioRender.captionList(title: title, width: 800, height: 450)
        func scale(_ list: DisplayList) -> Int? {
            for item in list.items {
                if case .text(_, let runs, _) = item { return runs.first?.scale }
            }
            return nil
        }
        XCTAssertEqual(scale(narrow), 1)
        XCTAssertEqual(scale(wide), 2)
    }

    /// The unloaded fill paints exactly the pixels whose world cell lies in a
    /// visible chunk outside the resident set (column 0 = center.x - columns/2,
    /// row 0 = center.y + rows/2 - 1), on a follow view clamped to the
    /// streamed world's top row.
    func testFillUnloadedChunksPaintsOnlyNonResidentChunks() throws {
        let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(center: CellPosition(x: 8192, y: -10),
                                                                     longEdgeCells: 160, width: 160, height: 90))
        let columns = viewport.columns
        let rows = viewport.rows
        XCTAssertEqual(columns, 160)
        XCTAssertEqual(rows, 90)
        XCTAssertEqual(viewport.center.y + rows / 2 - 1, -1, "the view is clamped to the world's top row")

        let sentinel: [UInt8] = [0x11, 0x22, 0x33, 0xff]
        let fill: [UInt8] = [UnloadedChunkFill.rgba.0, UnloadedChunkFill.rgba.1,
                             UnloadedChunkFill.rgba.2, UnloadedChunkFill.rgba.3]
        let prefilled = Array(repeating: sentinel, count: columns * rows).flatMap { $0 }
        func chunkCoordinate(_ cell: Int) -> Int {
            let size = Simulation.chunkWidth
            return cell >= 0 ? cell / size : -((-cell + size - 1) / size)
        }
        func chunk(column: Int, row: Int) -> ChunkPosition {
            ChunkPosition(x: chunkCoordinate(viewport.center.x - columns / 2 + column),
                          y: chunkCoordinate(viewport.center.y + rows / 2 - 1 - row))
        }
        func pixel(_ pixels: [UInt8], column: Int, row: Int) -> [UInt8] {
            let offset = (row * columns + column) * 4
            return Array(pixels[offset..<offset + 4])
        }
        let visible = Set(viewport.visibleChunks.positions)
        let missing = chunk(column: 0, row: 0)
        XCTAssertTrue(visible.contains(missing))

        var pixels = prefilled
        XCTAssertEqual(ScenarioRender.fillUnloadedChunks(&pixels, viewport: viewport,
                                                         residentChunks: visible.subtracting([missing])), [missing])
        var filled = 0
        for row in 0..<rows {
            for column in 0..<columns {
                let isMissing = chunk(column: column, row: row) == missing
                XCTAssertEqual(pixel(pixels, column: column, row: row), isMissing ? fill : sentinel,
                               "column \(column), row \(row)")
                if isMissing { filled += 1 }
            }
        }
        XCTAssertGreaterThan(filled, 0)
        XCTAssertLessThan(filled, columns * rows)

        pixels = prefilled
        XCTAssertEqual(ScenarioRender.fillUnloadedChunks(&pixels, viewport: viewport, residentChunks: []), visible)
        XCTAssertEqual(pixels, Array(repeating: fill, count: columns * rows).flatMap { $0 })

        pixels = prefilled
        XCTAssertEqual(ScenarioRender.fillUnloadedChunks(&pixels, viewport: viewport, residentChunks: visible), [])
        XCTAssertEqual(pixels, prefilled)
    }

    // MARK: - ffmpeg failure paths

    private var shortestScenario: SandboxScenario {
        SandboxCatalog.all.min { $0.durationTicks < $1.durationTicks }!
    }

    /// A 320x180 frame (230,400 bytes) is larger than a pipe's buffer, so the
    /// first write blocks until a stub that never reads exits.
    private func renderArguments(_ stub: FFmpegStub) -> [String] {
        ["--scenario", shortestScenario.id, "--out", stub.out + "/x.mp4", "--width", "320", "--height", "180"]
    }

    /// Creates `<tmp>/ScenarioCaptureTests-<UUID>/{bin/ffmpeg,record/,out/}`;
    /// the caller removes `root`.
    private func makeStub(_ behavior: FFmpegStub.Behavior) throws -> FFmpegStub {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ScenarioCaptureTests-\(UUID().uuidString)").path
        let stub = FFmpegStub(root: root)
        for directory in ["bin", "record", "out"] {
            try FileManager.default.createDirectory(atPath: root + "/" + directory, withIntermediateDirectories: true)
        }
        let drain = behavior == .drainThenExit ? "wc -c > \"$rec/bytes\"\n" : ""
        let script = """
            #!/bin/sh
            rec='\(stub.record)'
            echo "$$" > "$rec/pid"
            echo "$PPID" > "$rec/ppid"
            for last in "$@"; do :; done
            : > "$last"
            printf '%s\\n' "$last" > "$rec/partial"
            \(drain)echo "stub ffmpeg: exit 1" >&2
            exit 1

            """
        try script.write(toFile: stub.ffmpeg, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.ffmpeg)
        return stub
    }

    private func captureComparisonExecutable() throws -> URL {
        let productsDirectory = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let url = productsDirectory.appendingPathComponent("CaptureComparison")
        guard FileManager.default.isExecutableFile(atPath: url.path) else {
            throw MissingCaptureExecutable(path: url.path)
        }
        return url
    }

    /// ffmpeg logs of process `pid` in the temporary directory.
    private func ffmpegLogs(pid: pid_t) -> Set<String> {
        let prefix = "CaptureComparison-ffmpeg-\(pid)-"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory())) ?? []
        return Set(names.filter { $0.hasPrefix(prefix) })
    }

    private func assertProcessGone(_ pid: pid_t, file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            if kill(pid, 0) == -1 && errno == ESRCH { return }
            usleep(20_000)
        }
        kill(pid, SIGKILL)
        XCTFail("ffmpeg stub \(pid) still running", file: file, line: line)
    }

    private func disposition(_ signalNumber: Int32) -> sigaction {
        var action = sigaction()
        sigaction(signalNumber, nil, &action)
        return action
    }

    private func sameDisposition(_ a: sigaction, _ b: sigaction) -> Bool {
        unsafeBitCast(a.__sigaction_u, to: UInt.self) == unsafeBitCast(b.__sigaction_u, to: UInt.self)
            && a.sa_flags == b.sa_flags && a.sa_mask == b.sa_mask
    }

    /// `execute` ignores SIGPIPE and `FFmpegStream` ignores SIGINT and SIGTERM
    /// for good; restores all three after `body`, so SIGPIPE stays ignored
    /// while a dead ffmpeg's pipe may still be written.
    private func preservingSignalDispositions(file: StaticString = #filePath, line: UInt = #line,
                                              _ body: () throws -> Void) rethrows {
        let signals = [SIGPIPE, SIGINT, SIGTERM]
        let saved = signals.map { disposition($0) }
        defer {
            for (signalNumber, action) in zip(signals, saved) {
                var restore = action
                sigaction(signalNumber, &restore, nil)
                XCTAssertTrue(sameDisposition(disposition(signalNumber), action),
                              "signal \(signalNumber) disposition not restored", file: file, line: line)
            }
        }
        try body()
    }

    /// After `seconds`, SIGKILLs the stub (pid from `record/pid`) and `child`
    /// so a blocked render can fail instead of hanging; if `body` is still
    /// blocked 10 s later the test process stops.
    private func withWatchdog(stub: FFmpegStub, child: Process? = nil, seconds: Int = 30,
                              file: StaticString = #filePath, line: UInt = #line,
                              _ body: () throws -> Void) rethrows {
        let state = WatchdogState(child: child)
        let pidFile = stub.record + "/pid"
        let killer = DispatchSource.makeTimerSource(queue: .global())
        killer.schedule(deadline: .now() + .seconds(seconds))
        killer.setEventHandler {
            state.fire()
            if let text = try? String(contentsOfFile: pidFile, encoding: .utf8),
               let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 0 {
                kill(pid, SIGKILL)
            }
            if let child = state.child, child.processIdentifier > 0 {
                kill(child.processIdentifier, SIGKILL)
            }
        }
        let stopper = DispatchSource.makeTimerSource(queue: .global())
        stopper.schedule(deadline: .now() + .seconds(seconds + 10))
        stopper.setEventHandler {
            fatalError("ScenarioCaptureTests watchdog: render still blocked")
        }
        killer.resume()
        stopper.resume()
        defer {
            killer.cancel()
            stopper.cancel()
            if state.fired {
                XCTFail("watchdog fired after \(seconds) s: the render blocked", file: file, line: line)
            }
        }
        try body()
    }

    /// Renders through a failing stub; the error names ffmpeg and its status,
    /// and nothing is left: no output, no partial file, no log, no process.
    private func assertStubRenderFailsCleanly(_ stub: FFmpegStub,
                                              file: StaticString = #filePath, line: UInt = #line) throws {
        let command = try XCTUnwrap(ScenarioCommand.parse(renderArguments(stub)))
        let logsBefore = ffmpegLogs(pid: getpid())
        try preservingSignalDispositions(file: file, line: line) {
            try withWatchdog(stub: stub, file: file, line: line) {
                XCTAssertThrowsError(try command.execute(ffmpegPath: stub.ffmpeg), file: file, line: line) { error in
                    XCTAssertEqual((error as? FFmpegFailure)?.status, 1, "\(error)", file: file, line: line)
                    let text = String(describing: error)
                    XCTAssertTrue(text.contains("ffmpeg failed (status 1)"), text, file: file, line: line)
                    XCTAssertTrue(text.contains("stub ffmpeg"), text, file: file, line: line)
                }
            }
        }
        XCTAssertEqual(stub.recorded("partial"), stub.out + "/.x.partial-\(getpid()).mp4", file: file, line: line)
        XCTAssertEqual(stub.outContents(), [], file: file, line: line)
        XCTAssertEqual(ffmpegLogs(pid: getpid()).subtracting(logsBefore), [], file: file, line: line)
        XCTAssertEqual(stub.recorded("ppid"), String(getpid()), file: file, line: line)
        let pid = try XCTUnwrap(stub.recorded("pid").flatMap { pid_t($0) }, file: file, line: line)
        assertProcessGone(pid, file: file, line: line)
    }

    func testFFmpegLocatorPrecedenceAndInvalidOverrides() throws {
        let stub = try makeStub(.exitBeforeReading)
        defer { try? FileManager.default.removeItem(atPath: stub.root) }
        let fileManager = FileManager.default
        let other = stub.root + "/bin/other-ffmpeg"
        try fileManager.copyItem(atPath: stub.ffmpeg, toPath: other)
        let plain = stub.root + "/bin/plain-file"
        XCTAssertTrue(fileManager.createFile(atPath: plain, contents: Data("x".utf8),
                                             attributes: [.posixPermissions: 0o644]))
        let missing = stub.root + "/bin/no-such-ffmpeg"
        let variable = FFmpegLocator.environmentVariable
        XCTAssertEqual(variable, "NOIRPX_FFMPEG")

        var lookups = 0
        let onPath: (String) -> String? = { name in
            lookups += 1
            return name == "ffmpeg" ? "/on/path/ffmpeg" : nil
        }
        XCTAssertEqual(try FFmpegLocator.resolve(explicit: nil, environment: [:], pathLookup: onPath), "/on/path/ffmpeg")
        XCTAssertEqual(try FFmpegLocator.resolve(explicit: nil, environment: [variable: ""], pathLookup: onPath),
                       "/on/path/ffmpeg", "an empty NOIRPX_FFMPEG is unset")
        XCTAssertEqual(lookups, 2)
        XCTAssertThrowsError(try FFmpegLocator.resolve(explicit: nil, environment: [:], pathLookup: { _ in nil })) { error in
            XCTAssertEqual(error as? FFmpegLocatorError, .notFoundInPath)
            XCTAssertEqual(String(describing: error), "ffmpeg not found in PATH. Install ffmpeg to render scenarios.")
        }

        lookups = 0
        XCTAssertEqual(try FFmpegLocator.resolve(explicit: stub.ffmpeg, environment: [variable: other], pathLookup: onPath),
                       stub.ffmpeg, "explicit beats NOIRPX_FFMPEG")
        XCTAssertEqual(try FFmpegLocator.resolve(explicit: nil, environment: [variable: other], pathLookup: onPath),
                       other, "NOIRPX_FFMPEG beats PATH")
        XCTAssertThrowsError(try FFmpegLocator.resolve(explicit: nil, environment: [variable: missing], pathLookup: onPath)) { error in
            XCTAssertEqual(error as? FFmpegLocatorError, .overrideMissing(source: "NOIRPX_FFMPEG", path: missing))
            let text = String(describing: error)
            XCTAssertTrue(text.contains("ffmpeg") && text.contains(missing), text)
            XCTAssertFalse(text.contains("not found in PATH"), text)
        }
        XCTAssertThrowsError(try FFmpegLocator.resolve(explicit: nil, environment: [variable: plain], pathLookup: onPath)) { error in
            XCTAssertEqual(error as? FFmpegLocatorError, .overrideNotExecutable(source: "NOIRPX_FFMPEG", path: plain))
            XCTAssertTrue(String(describing: error).contains(plain))
        }
        XCTAssertThrowsError(try FFmpegLocator.resolve(explicit: stub.root + "/bin", environment: [:], pathLookup: onPath)) { error in
            XCTAssertEqual(error as? FFmpegLocatorError, .overrideNotExecutable(source: "ffmpegPath", path: stub.root + "/bin"))
        }
        XCTAssertThrowsError(try FFmpegLocator.resolve(explicit: missing, environment: [variable: other], pathLookup: onPath)) { error in
            XCTAssertEqual(error as? FFmpegLocatorError, .overrideMissing(source: "ffmpegPath", path: missing),
                           "an invalid explicit path never falls through to NOIRPX_FFMPEG")
        }
        XCTAssertEqual(lookups, 0, "PATH is never searched when an override is set")
    }

    func testRenderWithFFmpegThatExitsBeforeReadingFailsCleanly() throws {
        let stub = try makeStub(.exitBeforeReading)
        defer { try? FileManager.default.removeItem(atPath: stub.root) }
        try assertStubRenderFailsCleanly(stub)
    }

    /// A stub that reads every frame fails at `finish()`: same error, and the
    /// stub saw all ceil(durationTicks / 2) frames.
    func testRenderWithFFmpegThatDrainsInputThenFailsCleanly() throws {
        let stub = try makeStub(.drainThenExit)
        defer { try? FileManager.default.removeItem(atPath: stub.root) }
        try assertStubRenderFailsCleanly(stub)
        let frames = (shortestScenario.durationTicks + 1) / 2
        XCTAssertEqual(stub.recorded("bytes").flatMap { Int($0) }, frames * 320 * 180 * 4)
    }

    func testRenderWithMissingFFmpegOverrideFailsBeforeAnyFile() throws {
        let stub = try makeStub(.exitBeforeReading)
        defer { try? FileManager.default.removeItem(atPath: stub.root) }
        let missing = stub.root + "/bin/no-such-ffmpeg"
        let command = try XCTUnwrap(ScenarioCommand.parse(renderArguments(stub)))
        let logsBefore = ffmpegLogs(pid: getpid())
        let savedPipe = disposition(SIGPIPE)
        try preservingSignalDispositions {
            XCTAssertThrowsError(try command.execute(ffmpegPath: missing)) { error in
                XCTAssertEqual(error as? FFmpegLocatorError, .overrideMissing(source: "ffmpegPath", path: missing))
                let text = String(describing: error)
                XCTAssertTrue(text.contains("ffmpeg") && text.contains(missing), text)
                XCTAssertFalse(text.contains("not found in PATH"), text)
            }
            XCTAssertTrue(sameDisposition(disposition(SIGPIPE), savedPipe),
                          "the override is rejected before SIGPIPE is touched")
        }
        XCTAssertEqual(stub.outContents(), [])
        XCTAssertEqual(ffmpegLogs(pid: getpid()).subtracting(logsBefore), [])
    }

    /// The built tool, with NOIRPX_FFMPEG pointing at a stub that exits 1 and
    /// then at a missing path: exit 1, one plain error line, nothing left.
    func testCLIReportsFFmpegFailuresAndExitsOne() throws {
        let executable = try captureComparisonExecutable()
        let stub = try makeStub(.exitBeforeReading)
        defer { try? FileManager.default.removeItem(atPath: stub.root) }

        func run(ffmpeg: String, label: String) throws -> (status: Int32, pid: pid_t, stdout: String, stderr: String) {
            let process = Process()
            process.executableURL = executable
            process.arguments = renderArguments(stub)
            var environment = ProcessInfo.processInfo.environment
            environment[FFmpegLocator.environmentVariable] = ffmpeg
            process.environment = environment
            let stdoutPath = stub.root + "/\(label).stdout"
            let stderrPath = stub.root + "/\(label).stderr"
            for path in [stdoutPath, stderrPath] {
                XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: nil))
            }
            let stdoutHandle = try FileHandle(forWritingTo: URL(fileURLWithPath: stdoutPath))
            let stderrHandle = try FileHandle(forWritingTo: URL(fileURLWithPath: stderrPath))
            defer {
                try? stdoutHandle.close()
                try? stderrHandle.close()
            }
            process.standardOutput = stdoutHandle
            process.standardError = stderrHandle
            try withWatchdog(stub: stub, child: process) {
                try process.run()
                process.waitUntilExit()
            }
            return (process.terminationStatus, process.processIdentifier,
                    (try? String(contentsOfFile: stdoutPath, encoding: .utf8)) ?? "",
                    (try? String(contentsOfFile: stderrPath, encoding: .utf8)) ?? "")
        }

        let failing = try run(ffmpeg: stub.ffmpeg, label: "stub")
        XCTAssertEqual(failing.status, 1, failing.stderr)
        XCTAssertTrue(failing.stderr.split(separator: "\n").contains {
            $0.hasPrefix("Error: ffmpeg failed (status 1): stub ffmpeg")
        }, failing.stderr)
        XCTAssertEqual(failing.stdout, "")
        XCTAssertEqual(stub.outContents(), [])
        XCTAssertEqual(stub.recorded("ppid"), String(failing.pid))
        XCTAssertEqual(ffmpegLogs(pid: failing.pid), [])
        let stubPID = try XCTUnwrap(stub.recorded("pid").flatMap { pid_t($0) })
        assertProcessGone(stubPID)

        let missing = stub.root + "/no-such-ffmpeg"
        let rejected = try run(ffmpeg: missing, label: "missing")
        XCTAssertEqual(rejected.status, 1, rejected.stderr)
        XCTAssertTrue(rejected.stderr.hasPrefix("Error: ffmpeg override NOIRPX_FFMPEG=\(missing) does not exist"),
                      rejected.stderr)
        XCTAssertFalse(rejected.stderr.contains("not found in PATH"), rejected.stderr)
        XCTAssertEqual(rejected.stdout, "")
        XCTAssertEqual(stub.outContents(), [])
        XCTAssertEqual(ffmpegLogs(pid: rejected.pid), [])
    }
}
