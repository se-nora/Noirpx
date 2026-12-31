@testable import CaptureComparison
import Darwin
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
/// then ends as its behavior says.
private struct FFmpegStub {
    enum Behavior {
        /// Prints "stub ffmpeg: exit 1" to stderr and exits 1 without reading a
        /// byte, so the renderer's next write hits a closed pipe.
        case exitBeforeReading
        /// Reads its input to the end (recording the byte count), then prints
        /// the same line and exits 1.
        case drainThenExit
        /// Becomes `sleep` (same pid), so the renderer's write stays blocked
        /// until someone kills it.
        case neverReadsOrExits
        /// Copies its whole input into the output file it was given and exits
        /// 0, so `finish()` renames the raw RGBA stream ffmpeg would have
        /// received to the output path.
        case copyInputThenSucceed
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

/// One look at what a watchdog watches.
private struct WatchdogSample: Equatable {
    /// Total CPU time (user plus system) of each watched process.
    var processCPU: [pid_t: UInt64]
    /// Watched threads that are running or waiting for a processor.
    var runnableThreads: Int
}

private enum WatchdogVerdict: Equatable { case waiting, stalled, abandon }

/// Decides from samples when watched work is stuck. A sample shows progress
/// when a watched thread is runnable (a starved one is), the set of watched
/// processes changed, or one of them used CPU time. Each sample without
/// progress adds the time since the previous one, at most `maxQuietPerSample`,
/// so a late sample cannot fire the rule on its own.
private struct WatchdogStallRule {
    static let defaultStallSeconds = 60.0
    static let abandonSeconds = 120.0
    static let sampleInterval = 0.25
    static let maxQuietPerSample = 1.0

    let stallSeconds: Double
    private(set) var fired = false
    private(set) var longestQuietSeconds = 0.0
    private var quietSeconds = 0.0
    private var previousSample: WatchdogSample?
    private var previousTime: Double

    init(stallSeconds: Double, start: Double) {
        self.stallSeconds = stallSeconds
        previousTime = start
    }

    /// `.stalled` exactly once, after `stallSeconds` without progress; then
    /// `.abandon` after `abandonSeconds` more without it.
    mutating func observe(_ sample: WatchdogSample, at now: Double) -> WatchdogVerdict {
        defer {
            previousSample = sample
            previousTime = now
        }
        guard let previous = previousSample else { return .waiting }
        if sample.runnableThreads > 0 || sample.processCPU != previous.processCPU {
            quietSeconds = 0
            return .waiting
        }
        quietSeconds += min(now - previousTime, Self.maxQuietPerSample)
        longestQuietSeconds = max(longestQuietSeconds, quietSeconds)
        if !fired && quietSeconds >= stallSeconds {
            fired = true
            quietSeconds = 0
            return .stalled
        }
        return fired && quietSeconds >= Self.abandonSeconds ? .abandon : .waiting
    }
}

/// Samples every descendant of the test process that did not exist at `init`
/// and, when `watchCallingThread`, the run state of the thread that called it.
private final class WatchdogProbe: Sendable {
    private let baseline: Set<pid_t>
    private let thread: thread_act_t?

    init(watchCallingThread: Bool) {
        baseline = Self.allDescendants()
        thread = watchCallingThread ? mach_thread_self() : nil
    }

    func descendants() -> Set<pid_t> { Self.allDescendants().subtracting(baseline) }

    /// `pids` are the new descendants; one that has exited has no CPU entry.
    func sample() -> (WatchdogSample, pids: Set<pid_t>) {
        let pids = descendants()
        var sample = WatchdogSample(processCPU: [:], runnableThreads: isThreadRunnable() ? 1 : 0)
        for pid in pids {
            var info = proc_taskinfo()
            let size = Int32(MemoryLayout<proc_taskinfo>.stride)
            if proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size {
                sample.processCPU[pid] = info.pti_total_user + info.pti_total_system
                sample.runnableThreads += Int(info.pti_numrunning)
            }
        }
        return (sample, pids)
    }

    /// Frees the thread port; no `sample` may follow.
    func close() {
        if let thread { mach_port_deallocate(mach_task_self_, thread) }
    }

    private func isThreadRunnable() -> Bool {
        guard let thread else { return false }
        var info = thread_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                thread_info(thread, thread_flavor_t(THREAD_BASIC_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS && info.run_state == TH_STATE_RUNNING
    }

    private static func allDescendants() -> Set<pid_t> {
        var found: Set<pid_t> = []
        var parents = [getpid()]
        while let parent = parents.popLast() {
            for child in children(of: parent) where found.insert(child).inserted { parents.append(child) }
        }
        return found
    }

    /// Never lists a pid <= 1 or the test process itself.
    private static func children(of parent: pid_t) -> [pid_t] {
        let bytes = proc_listpids(UInt32(PROC_PPID_ONLY), UInt32(parent), nil, 0)
        guard bytes > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(bytes) / MemoryLayout<pid_t>.stride + 16)
        let returned = pids.withUnsafeMutableBytes {
            proc_listpids(UInt32(PROC_PPID_ONLY), UInt32(parent), $0.baseAddress, Int32($0.count))
        }
        guard returned > 0 else { return [] }
        let count = min(Int(returned) / MemoryLayout<pid_t>.stride, pids.count)
        return pids.prefix(count).filter { $0 > 1 && $0 != getpid() }
    }
}

/// The watchdog's rule and what it has done: written on its timer queue, read
/// on the test's thread.
private final class WatchdogState: @unchecked Sendable {
    private let lock = NSLock()
    private var rule: WatchdogStallRule
    private var killed: Set<pid_t> = []
    private var lastSample = WatchdogSample(processCPU: [:], runnableThreads: 0)

    init(stallSeconds: Double) {
        rule = WatchdogStallRule(stallSeconds: stallSeconds, start: ProcessInfo.processInfo.systemUptime)
    }

    /// Takes one sample. Once the rule has fired, SIGKILLs every new
    /// descendant, on this call and each later one.
    func tick(_ probe: WatchdogProbe) {
        lock.withLock {
            let (sample, pids) = probe.sample()
            let verdict = rule.observe(sample, at: ProcessInfo.processInfo.systemUptime)
            lastSample = sample
            guard rule.fired else { return }
            for pid in pids where pid > 1 && pid != getpid() {
                kill(pid, SIGKILL)
                killed.insert(pid)
            }
            if verdict == .abandon {
                fatalError("ScenarioCaptureTests watchdog: still no progress \(WatchdogStallRule.abandonSeconds) s "
                    + "after killing \(killed.sorted()); \(sample)")
            }
        }
    }

    /// The test failure to report; nil while the rule has not fired.
    var failure: String? {
        lock.withLock {
            guard rule.fired else { return nil }
            return "ScenarioCaptureTests watchdog: no progress for \(rule.stallSeconds) s; "
                + "killed \(killed.sorted()); last sample \(lastSample)"
        }
    }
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

    /// Without a scenario flag `ScenarioCommand.parse` returns nil, leaving the arguments to the legacy `--ref` parser.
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
                       .render(id: "lava-meets-water", outPath: out, width: 800, height: 450, frames: []))
        XCTAssertEqual(try ScenarioCommand.parse(["--out", out, "--height", "180", "--scenario", "a", "--width", "320"]),
                       .render(id: "a", outPath: out, width: 320, height: 180, frames: []))
    }

    func testFramesParseToSortedExpandedIndices() throws {
        let out = outDirectory + "/x.mp4"
        func frames(_ list: String, orderedAfterOut: Bool = true) throws -> [Int]? {
            let arguments = orderedAfterOut
                ? ["--scenario", "a", "--out", out, "--frames", list]
                : ["--frames", list, "--out", out, "--scenario", "a"]
            guard case .render(_, _, _, _, let frames)? = try ScenarioCommand.parse(arguments) else { return nil }
            return frames
        }
        XCTAssertEqual(try frames("0,15,30-32"), [0, 15, 30, 31, 32])
        XCTAssertEqual(try frames("5,3"), [3, 5])
        XCTAssertEqual(try frames("2-2"), [2])
        XCTAssertEqual(try frames("007"), [7])
        XCTAssertEqual(try frames("0,15,30-32", orderedAfterOut: false), [0, 15, 30, 31, 32])
    }

    func testFramesListErrorsHaveTheirOwnCase() {
        let base = ["--scenario", "a", "--out", outDirectory + "/x.mp4"]
        assertParseFails(base + ["--frames", "0", "--frames", "1"], .repeatedArgument("--frames"))
        assertParseFails(base + ["--frames", ""], .emptyFrameList)
        assertParseFails(base + ["--frames"], .emptyFrameList)
        assertParseFails(["--scenario", "a", "--frames", "--out", outDirectory + "/x.mp4"], .emptyFrameList)
        assertParseFails(base + ["--frames", "0,"], .invalidFrameEntry(""))
        assertParseFails(base + ["--frames", "0,,3"], .invalidFrameEntry(""))
        for entry in ["a", "-3", "+3", "1-2-3", "100000"] {
            assertParseFails(base + ["--frames", entry], .invalidFrameEntry(entry))
        }
        assertParseFails(base + ["--frames", "5-3"], .descendingFrameRange("5-3"))
        assertParseFails(base + ["--frames", "1,1"], .duplicateFrameIndex(1))
        assertParseFails(base + ["--frames", "2,1-3"], .duplicateFrameIndex(2))
    }

    func testFramesRejectedOutsideRenderMode() throws {
        assertParseFails(["--list-scenarios", "--frames", "0"], .listTakesNoArguments)
        assertParseFails(["--record-fingerprints", outDirectory, "--frames", "0"], .recordTakesOneDirectory)
        assertParseFails(["--scenario", "a", "--out", outDirectory + "/x.mp4", "--ref", "main", "--frames", "0"],
                         .scenarioWithRef)
        XCTAssertNil(try ScenarioCommand.parse(["--frames", "0"]))

        let process = Process()
        process.executableURL = try captureComparisonExecutable()
        process.arguments = ["--frames", "0"]
        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = FileHandle.nullDevice
        try withWatchdog(workRunsInChild: true) {
            try process.run()
            process.waitUntilExit()
        }
        let text = String(decoding: errorPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        XCTAssertEqual(process.terminationStatus, 1, text)
        XCTAssertTrue(text.contains("unknown option: --frames"), text)
    }

    func testUnknownArgumentListsFrames() {
        XCTAssertTrue(String(describing: ScenarioCommandError.unknownArgument("--ticks")).contains("--frames"))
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
    /// and a final fingerprint equal to the scenario's end state (rendering
    /// only reads state). Frames are not retained. The first scenario of each
    /// run kind also renders at 320x180, which shows the same cells and chunks
    /// as 160x90 at another pixel scale.
    func testRenderStreamsCeilHalfDurationFramesAndKeepsTheFingerprint() throws {
        let renderedLarge = Set([SandboxRunKind.cave, .streamed].compactMap { kind in
            SandboxCatalog.all.first { $0.runKind == kind }?.id
        })
        XCTAssertEqual(renderedLarge.count, 2)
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

            guard renderedLarge.contains(scenario.id) else { continue }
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
                                            creatures: run.creatures, pickups: run.pickups, frame: 0,
                                            background: .cave(run.biomeName)).pixels
        let light = ScenarioRender.frameLightMap(snapshot: snapshot, viewport: viewport, character: run.character,
                                                 witch: run.witchBody, creatures: run.creatures, residentChunks: nil)
        let lit = ScenarioRender.litCells(run, viewport: viewport, frame: 0, ambient: ScenarioRender.ambientLevel).cells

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

        let scene = ScenarioRender.frameCells(run, viewport: viewport, frame: 0, ambient: ScenarioRender.ambientLevel)
        XCTAssertNotEqual(scene.cells, lit, "the exit marker is drawn over the lit cells")
        var expectedFrame = upscaleNearest(scene.cells, fromWidth: viewport.columns, fromHeight: viewport.rows,
                                           toWidth: width, toHeight: height)
        scene.witch.composite(onto: &expectedFrame, width: width, height: height, lightMap: light,
                              ambient: ScenarioRender.ambientLevel)
        scene.figures.composite(onto: &expectedFrame, width: width, height: height, lightMap: light,
                                ambient: ScenarioRender.ambientLevel)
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
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: width, destinationHeight: height))
        let band = ScenarioRender.captionBandHeight(title: scenario.title, width: width, height: height)
        let topInset = (band + canvas.pixelScale - 1) / canvas.pixelScale
        var mirror = try SandboxRunner(scenario: scenario)
        var frames = 0
        var shownHealth: Set<Int> = []
        _ = try ScenarioRender.render(scenario, width: width, height: height) { frame in
            let target = min((frames + 1) * ScenarioRender.ticksPerFrame, scenario.durationTicks)
            while mirror.tick < target { try mirror.step() }
            let run = mirror.run
            let scene = ScenarioRender.frameCells(run, viewport: viewport, frame: UInt64(frames),
                                                  ambient: ScenarioRender.ambientLevel)
            var expected = upscaleNearest(scene.cells, fromWidth: viewport.columns, fromHeight: viewport.rows,
                                          toWidth: width, toHeight: height)
            scene.witch.composite(onto: &expected, width: width, height: height, lightMap: scene.lightMap,
                                  ambient: ScenarioRender.ambientLevel)
            scene.figures.composite(onto: &expected, width: width, height: height, lightMap: scene.lightMap,
                                    ambient: ScenarioRender.ambientLevel)
            let title = ScenarioRender.captionTitle(scenario, health: run.health)
            DisplayListRaster.composite(onto: &expected, ScenarioRender.captionList(title: title, width: width, height: height))
            if let statusState = ScenarioRender.caveStatusState(run: run, canvas: canvas, topInset: topInset) {
                HeadlessHUD.composite(state: statusState, canvas: canvas, ui: ScenarioRender.readoutUI(canvas: canvas),
                                      onto: &expected, width: width, height: height)
            }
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
        let failure = "echo \"stub ffmpeg: exit 1\" >&2\nexit 1"
        let ending = switch behavior {
        case .exitBeforeReading: failure
        case .drainThenExit: "wc -c > \"$rec/bytes\"\n" + failure
        case .neverReadsOrExits: "exec /bin/sleep 3600"
        case .copyInputThenSucceed: "cat > \"$last\"\nexit 0"
        }
        let script = """
            #!/bin/sh
            rec='\(stub.record)'
            echo "$$" > "$rec/pid"
            echo "$PPID" > "$rec/ppid"
            for last in "$@"; do :; done
            : > "$last"
            printf '%s\\n' "$last" > "$rec/partial"
            \(ending)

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

    /// Runs `body` while a timer samples its progress (`WatchdogProbe`). After
    /// `stallSeconds` without any, SIGKILLs the processes started since the
    /// call, so a blocked render fails instead of hanging; after
    /// `WatchdogStallRule.abandonSeconds` more, the test process stops.
    /// `workRunsInChild`: the calling thread only waits for a child, so its run
    /// state is not progress.
    private func withWatchdog(workRunsInChild: Bool = false,
                              stallSeconds: Double = WatchdogStallRule.defaultStallSeconds,
                              file: StaticString = #filePath, line: UInt = #line,
                              _ body: () throws -> Void) rethrows {
        let probe = WatchdogProbe(watchCallingThread: !workRunsInChild)
        let state = WatchdogState(stallSeconds: stallSeconds)
        let queue = DispatchQueue(label: "ScenarioCaptureTests.watchdog")
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + WatchdogStallRule.sampleInterval,
                       repeating: WatchdogStallRule.sampleInterval)
        timer.setEventHandler { state.tick(probe) }
        timer.resume()
        defer {
            timer.cancel()
            queue.sync {}
            probe.close()
            if let failure = state.failure {
                XCTFail(failure, file: file, line: line)
            }
        }
        try body()
    }

    /// Renders through a failing stub; the error names ffmpeg and its status,
    /// and nothing is left: no output, no partial file, no log, no process.
    private func assertStubRenderFailsCleanly(_ stub: FFmpegStub, extraArguments: [String] = [],
                                              file: StaticString = #filePath, line: UInt = #line) throws {
        let command = try XCTUnwrap(ScenarioCommand.parse(renderArguments(stub) + extraArguments))
        let logsBefore = ffmpegLogs(pid: getpid())
        try preservingSignalDispositions(file: file, line: line) {
            try withWatchdog(file: file, line: line) {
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

    /// The PNGs of frames 0 and 3 are written while the stub drains the stream
    /// and deleted when `finish()` fails; the early exit writes none.
    func testRenderWithFFmpegThatDrainsInputThenFailsLeavesNoPNG() throws {
        let stub = try makeStub(.drainThenExit)
        defer { try? FileManager.default.removeItem(atPath: stub.root) }
        try assertStubRenderFailsCleanly(stub, extraArguments: ["--frames", "0,3"])
    }

    func testRenderWithFFmpegThatExitsBeforeReadingLeavesNoPNG() throws {
        let stub = try makeStub(.exitBeforeReading)
        defer { try? FileManager.default.removeItem(atPath: stub.root) }
        try assertStubRenderFailsCleanly(stub, extraArguments: ["--frames", "0,3"])
    }

    // MARK: - Frame export

    /// explosion-flash: 21 ticks, so 11 frames (0...10), at 160x90.
    private func frameExportArguments(_ stub: FFmpegStub, out: String? = nil, frames: String? = nil) -> [String] {
        ["--scenario", "explosion-flash", "--out", (out ?? stub.out) + "/x.mp4", "--width", "160", "--height", "90"]
            + (frames.map { ["--frames", $0] } ?? [])
    }

    private func executeFrameExport(_ stub: FFmpegStub, arguments: [String]) throws {
        let command = try XCTUnwrap(ScenarioCommand.parse(arguments))
        try preservingSignalDispositions {
            try withWatchdog {
                try command.execute(ffmpegPath: stub.ffmpeg)
            }
        }
    }

    private func frameBytes(_ stream: [UInt8], index: Int) -> [UInt8] {
        let size = 160 * 90 * 4
        return Array(stream[index * size ..< (index + 1) * size])
    }

    func testFramesWriteChosenFramesBesideTheMP4() throws {
        let stub = try makeStub(.copyInputThenSucceed)
        defer { try? FileManager.default.removeItem(atPath: stub.root) }
        let unrelated = stub.out + "/x.frame-07.png"
        try "keep".write(toFile: unrelated, atomically: true, encoding: .utf8)
        try executeFrameExport(stub, arguments: frameExportArguments(stub, frames: "0,3,5"))

        XCTAssertEqual(Set(stub.outContents()),
                       ["x.mp4", "x.frame-00.png", "x.frame-03.png", "x.frame-05.png", "x.frame-07.png"])
        XCTAssertEqual(try String(contentsOfFile: unrelated, encoding: .utf8), "keep")

        let stream = [UInt8](try Data(contentsOf: URL(fileURLWithPath: stub.out + "/x.mp4")))
        var reference: [[UInt8]] = []
        let scenario = try XCTUnwrap(SandboxCatalog.scenario(id: "explosion-flash"))
        _ = try ScenarioRender.render(scenario, width: 160, height: 90) { reference.append($0) }
        XCTAssertEqual(stream.count, 11 * 160 * 90 * 4)
        for index in [0, 3, 5] {
            let file = try Data(contentsOf: URL(fileURLWithPath: stub.out + String(format: "/x.frame-%02d.png", index)))
            XCTAssertEqual(Array(file[16 ..< 20]), [0, 0, 0, 160], "frame \(index) width")
            XCTAssertEqual(Array(file[20 ..< 24]), [0, 0, 0, 90], "frame \(index) height")
            XCTAssertEqual(file, PNGWriter.pngData(frameBytes(stream, index: index), width: 160, height: 90),
                           "frame \(index) is the stream's frame")
            XCTAssertEqual(file, PNGWriter.pngData(reference[index], width: 160, height: 90),
                           "frame \(index) is the rendered frame")
        }
    }

    func testFrameIndexPastTheEndFailsAfterRenderAndKeepsTheMP4() throws {
        for (list, named) in [("0,11", 11), ("12,50", 12), ("3,50", 50)] {
            let stub = try makeStub(.copyInputThenSucceed)
            defer { try? FileManager.default.removeItem(atPath: stub.root) }
            let command = try XCTUnwrap(ScenarioCommand.parse(frameExportArguments(stub, frames: list)))
            try preservingSignalDispositions {
                try withWatchdog {
                    XCTAssertThrowsError(try command.execute(ffmpegPath: stub.ffmpeg), list) { error in
                        XCTAssertEqual(error as? ScenarioCommandError,
                                       .frameIndexOutOfRange(index: named, frameCount: 11), list)
                        XCTAssertTrue(String(describing: error).contains("11 frames"), list)
                    }
                }
            }
            XCTAssertEqual(stub.outContents(), ["x.mp4"], list)
        }
    }

    /// The PNG write fails on a directory at the final path: the render stops,
    /// the encode is abandoned (no MP4, no partial), the error is not ffmpeg's,
    /// and the earlier PNG of the run is deleted.
    func testPNGWriteFailureAbortsTheRender() throws {
        let stub = try makeStub(.copyInputThenSucceed)
        defer { try? FileManager.default.removeItem(atPath: stub.root) }
        let blocker = stub.out + "/x.frame-03.png"
        try FileManager.default.createDirectory(atPath: blocker, withIntermediateDirectories: false)
        let command = try XCTUnwrap(ScenarioCommand.parse(frameExportArguments(stub, frames: "0,3")))
        try preservingSignalDispositions {
            try withWatchdog {
                XCTAssertThrowsError(try command.execute(ffmpegPath: stub.ffmpeg)) { error in
                    XCTAssertFalse(error is FFmpegFailure, "\(error)")
                }
            }
        }
        XCTAssertEqual(stub.outContents(), ["x.frame-03.png"])
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: blocker, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
        let pid = try XCTUnwrap(stub.recorded("pid").flatMap { pid_t($0) })
        assertProcessGone(pid)
    }

    func testFramesLeaveTheStreamBytesAndFileSetUnchanged() throws {
        let plain = try makeStub(.copyInputThenSucceed)
        let chosen = try makeStub(.copyInputThenSucceed)
        defer {
            try? FileManager.default.removeItem(atPath: plain.root)
            try? FileManager.default.removeItem(atPath: chosen.root)
        }
        try executeFrameExport(plain, arguments: frameExportArguments(plain))
        try executeFrameExport(chosen, arguments: frameExportArguments(chosen, frames: "0,5,10"))
        XCTAssertEqual(plain.outContents(), ["x.mp4"])
        XCTAssertEqual(Set(chosen.outContents()), ["x.mp4", "x.frame-00.png", "x.frame-05.png", "x.frame-10.png"])
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: plain.out + "/x.mp4")),
                       try Data(contentsOf: URL(fileURLWithPath: chosen.out + "/x.mp4")))
    }

    func testFrameCountMatchesTheRenderedCount() throws {
        for ticks in [1, 2, 3, 21] {
            let result = try ScenarioRender.render(SandboxFixture.scenario(durationTicks: ticks), width: 64, height: 64) { _ in }
            XCTAssertEqual(ScenarioRender.frameCount(durationTicks: ticks), result.frameCount, "\(ticks) ticks")
        }
        XCTAssertEqual(ScenarioRender.frameCount(durationTicks: 0), 0)
        XCTAssertThrowsError(try ScenarioRender.render(SandboxFixture.scenario(durationTicks: 0), width: 64, height: 64) { _ in })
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
            try withWatchdog(workRunsInChild: true) {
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

    // MARK: - Watchdog

    /// Gives `rule` `sample(time)` every 0.25 s from `first` through `last` and
    /// returns the verdicts other than `.waiting` by time.
    private func feed(_ rule: inout WatchdogStallRule, from first: Double, through last: Double,
                      _ sample: (Double) -> WatchdogSample) -> [Double: WatchdogVerdict] {
        var verdicts: [Double: WatchdogVerdict] = [:]
        for time in stride(from: first, through: last, by: 0.25) {
            let verdict = rule.observe(sample(time), at: time)
            if verdict != .waiting { verdicts[time] = verdict }
        }
        return verdicts
    }

    func testWatchdogStallRuleFiresOnlyWithoutProgress() {
        XCTAssertGreaterThanOrEqual(WatchdogStallRule.abandonSeconds, WatchdogStallRule.defaultStallSeconds)
        func rule(stallSeconds: Double = WatchdogStallRule.defaultStallSeconds) -> WatchdogStallRule {
            WatchdogStallRule(stallSeconds: stallSeconds, start: 0)
        }
        func processes(_ processCPU: [pid_t: UInt64]) -> WatchdogSample {
            WatchdogSample(processCPU: processCPU, runnableThreads: 0)
        }
        let blocked = processes([10: 5, 11: 5])

        var starved = rule()
        XCTAssertEqual(feed(&starved, from: 0, through: 100) { _ in
            WatchdogSample(processCPU: [10: 5], runnableThreads: 1)
        }, [:])
        XCTAssertEqual(starved.longestQuietSeconds, 0)

        var slow = rule()
        XCTAssertEqual(feed(&slow, from: 0, through: 100) { processes([10: UInt64($0 / 10)]) }, [:])
        XCTAssertEqual(slow.longestQuietSeconds, 9.75)

        var stuck = rule()
        XCTAssertEqual(feed(&stuck, from: 0, through: 100) { _ in blocked }, [60: .stalled])
        XCTAssertTrue(stuck.fired)
        XCTAssertEqual(stuck.longestQuietSeconds, 60)

        // Progress just before the limit: CPU time, an exit, a replaced pid.
        for changed in [processes([10: 6, 11: 5]), processes([10: 5]), processes([10: 5, 12: 5])] {
            var reset = rule()
            XCTAssertEqual(feed(&reset, from: 0, through: 59.5) { _ in blocked }, [:])
            XCTAssertEqual(reset.observe(changed, at: 59.75), .waiting)
            XCTAssertEqual(reset.longestQuietSeconds, 59.5)
            XCTAssertEqual(feed(&reset, from: 60, through: 130) { _ in changed }, [119.75: .stalled])
            XCTAssertEqual(reset.longestQuietSeconds, 60)
        }

        var abandoned = rule(stallSeconds: 5)
        XCTAssertEqual(feed(&abandoned, from: 0, through: 125) { _ in blocked }, [5: .stalled, 125: .abandon])
        XCTAssertEqual(abandoned.longestQuietSeconds, WatchdogStallRule.abandonSeconds)

        var freed = rule(stallSeconds: 5)
        XCTAssertEqual(feed(&freed, from: 0, through: 64.75) { _ in blocked }, [5: .stalled])
        XCTAssertEqual(freed.longestQuietSeconds, 59.75)
        XCTAssertEqual(feed(&freed, from: 65, through: 185) { _ in processes([10: 5]) }, [185: .abandon])
        XCTAssertEqual(freed.longestQuietSeconds, WatchdogStallRule.abandonSeconds)

        // One late sample is credited `maxQuietPerSample`, not the whole gap.
        var late = rule()
        XCTAssertEqual(late.observe(blocked, at: 0), .waiting)
        XCTAssertEqual(late.observe(blocked, at: 100), .waiting)
        XCTAssertEqual(late.longestQuietSeconds, 1.0)
        XCTAssertEqual(feed(&late, from: 100.25, through: 200) { _ in blocked }, [159: .stalled])
        XCTAssertEqual(late.longestQuietSeconds, 60)
    }

    func testWatchdogProbeListsOnlyNewDescendants() throws {
        func sleeper() throws -> Process {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sleep")
            process.arguments = ["30"]
            try process.run()
            return process
        }
        func stop(_ process: Process) {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
        }
        let earlier = try sleeper()
        defer { stop(earlier) }
        let probe = WatchdogProbe(watchCallingThread: false)
        defer { probe.close() }
        let later = try sleeper()
        defer { stop(later) }

        let listed = probe.descendants()
        XCTAssertEqual(listed, [later.processIdentifier])
        XCTAssertTrue(listed.allSatisfy { $0 > 1 && $0 != getpid() }, "\(listed)")
        XCTAssertNotNil(probe.sample().0.processCPU[later.processIdentifier])

        stop(earlier)
        stop(later)
        XCTAssertEqual(probe.descendants(), [])
    }

    /// The guard itself: a stub that neither reads nor exits blocks the first
    /// write, and the watchdog kills it and fails the test.
    func testWatchdogFailsARenderWhoseFFmpegNeitherReadsNorExits() throws {
        let stub = try makeStub(.neverReadsOrExits)
        defer { try? FileManager.default.removeItem(atPath: stub.root) }
        let command = try XCTUnwrap(ScenarioCommand.parse(renderArguments(stub)))
        let logsBefore = ffmpegLogs(pid: getpid())
        try preservingSignalDispositions {
            let probe = WatchdogProbe(watchCallingThread: false)
            defer { probe.close() }
            let expected = XCTExpectedFailure.Options()
            expected.isStrict = true
            expected.issueMatcher = { $0.compactDescription.contains("ScenarioCaptureTests watchdog: no progress") }
            let stallSeconds = 5.0
            let start = ProcessInfo.processInfo.systemUptime
            try XCTExpectFailure("the stub blocks the render", options: expected) {
                try withWatchdog(stallSeconds: stallSeconds) {
                    XCTAssertThrowsError(try command.execute(ffmpegPath: stub.ffmpeg)) { error in
                        XCTAssertEqual((error as? FFmpegFailure)?.status, SIGKILL, "\(error)")
                        // The watchdog cannot fire earlier, so an earlier end is
                        // someone else's kill, which the status does not show.
                        XCTAssertGreaterThanOrEqual(ProcessInfo.processInfo.systemUptime - start, stallSeconds,
                                                    "the stub ended before the watchdog could kill it: \(error)")
                    }
                }
            }
            XCTAssertNotNil(stub.recorded("partial"))
            let pid = try XCTUnwrap(stub.recorded("pid").flatMap { pid_t($0) })
            assertProcessGone(pid)
            XCTAssertEqual(stub.outContents(), [])
            XCTAssertEqual(ffmpegLogs(pid: getpid()).subtracting(logsBefore), [])
            XCTAssertEqual(probe.descendants(), [])
        }
    }
}
