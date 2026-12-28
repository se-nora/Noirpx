@testable import CaptureComparison
import GamePresentation
@testable import SandboxScenarios
import SimulationCore
import XCTest

final class GuideCorridorDescentTests: XCTestCase {
    private let scenario = SandboxScenario.guideCorridorDescent
    /// The first completed tick at which the depth (-1 - y) of the
    /// character's bottom row is at least 600, as measured.
    private let depth600Tick = 186
    /// Chunk installs after the start, up to and including `depth600Tick`.
    private let installsByDepth600 = 102

    private func depth(_ runner: StreamedSandboxRunner) -> Int {
        -1 - runner.run.character.position.y
    }

    func testDescentReachesDepth600AtTheMeasuredTick() throws {
        XCTAssertEqual(scenario.runKind, .streamed)
        XCTAssertTrue(scenario.durationRationale.contains(String(depth600Tick)))
        XCTAssertTrue(scenario.durationRationale.contains(String(installsByDepth600)))
        XCTAssertTrue((0...120).contains(scenario.durationTicks - depth600Tick))

        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var reached: Int?
        var previousDepth = depth(runner)
        while !runner.isFinished {
            try runner.step()
            if runner.tick == 11 {
                XCTAssertLessThan(runner.run.character.position.y, -73, "below the spawn-room floor by tick 11")
            }
            if runner.tick > 11 {
                XCTAssertGreaterThanOrEqual(depth(runner), previousDepth, "tick \(runner.tick): the fall never rises")
            }
            previousDepth = depth(runner)
            if reached == nil && depth(runner) >= 600 {
                reached = runner.tick
                XCTAssertEqual(runner.installsAfterStart, installsByDepth600)
            }
        }
        XCTAssertEqual(reached, depth600Tick)
    }

    /// The start installs every chunk near the spawn pad; the fall must load
    /// more below it (the focus is clamped at y = -254 near the top).
    func testChunksInstallAfterTickZero() throws {
        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        while !runner.isFinished && runner.installsAfterStart == 0 {
            try runner.step()
        }
        XCTAssertGreaterThan(runner.installsAfterStart, 0)
        XCTAssertGreaterThan(runner.tick, 0)
    }

    /// At every captured frame each chunk the follow camera shows is resident,
    /// at the default video size and two smaller ones.
    func testEveryCapturedFollowViewIsResident() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        let sizes = [(800, 450), (160, 90), (320, 180)]
        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var frames = 0
        while !runner.isFinished {
            try runner.step()
            guard runner.tick % ScenarioRender.ticksPerFrame == 0 || runner.isFinished else { continue }
            frames += 1
            let resident = runner.run.residentChunks
            for (width, height) in sizes {
                let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(
                    center: runner.run.character.cameraCenter, longEdgeCells: streamed.cameraLongEdgeCells,
                    width: width, height: height))
                let missing = viewport.visibleChunks.positions.filter { !resident.contains($0) }
                XCTAssertEqual(missing, [], "tick \(runner.tick), \(width)x\(height)")
            }
        }
        XCTAssertEqual(frames, (scenario.durationTicks + 1) / 2)
    }

    func testTwoFreshRunnersEndEqual() throws {
        var first = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var second = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        while !first.isFinished {
            try first.step()
            try second.step()
            XCTAssertEqual(first.run.snapshot.digest, second.run.snapshot.digest, "tick \(first.tick)")
        }
        XCTAssertTrue(second.isFinished)
        XCTAssertEqual(first.run.character, second.run.character)
        XCTAssertEqual(first.installsAfterStart, second.installsAfterStart)
        XCTAssertEqual(first.fingerprint, second.fingerprint)
    }

    /// The readout's top inset is derived from the band `captionList` draws.
    func testCaptionBandHeightMatchesCaptionList() throws {
        for (width, height) in [(800, 450), (320, 180), (160, 90), (100, 10)] {
            let list = ScenarioRender.captionList(title: scenario.title, width: width, height: height)
            guard case .fillRect(let band, _) = try XCTUnwrap(list.items.first) else {
                return XCTFail("\(width)x\(height): the caption starts with its band")
            }
            XCTAssertEqual(ScenarioRender.captionBandHeight(title: scenario.title, width: width, height: height),
                           band.height, "\(width)x\(height)")
        }
    }

    /// Every captured frame is the lit follow view, the witch, the caption, and the app's
    /// `HudBar` readout for that frame's character; the readout's value rises
    /// with the fall and reaches depth 600 inside the time box.
    func testStreamedCaptureCompositesDepthReadout() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        let width = ScenarioCommand.defaultWidth
        let height = ScenarioCommand.defaultHeight
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: width, destinationHeight: height))
        let band = ScenarioRender.captionBandHeight(title: scenario.title, width: width, height: height)
        let topInset = (band + canvas.pixelScale - 1) / canvas.pixelScale
        var mirror = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var frames = 0
        var depths: [Int] = []
        var lastHUD: DisplayList?
        _ = try ScenarioRender.render(scenario, width: width, height: height) { frame in
            let target = min((frames + 1) * ScenarioRender.ticksPerFrame, scenario.durationTicks)
            while mirror.tick < target { try mirror.step() }
            let run = mirror.run
            let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(
                center: run.character.cameraCenter, longEdgeCells: streamed.cameraLongEdgeCells,
                width: width, height: height))
            var scene = ScenarioRender.streamedLitCells(run: run, viewport: viewport, frame: UInt64(frames),
                                                        ambient: ScenarioRender.ambientLevel)
            _ = ScenarioRender.fillUnloadedChunks(&scene.cells, viewport: viewport, residentChunks: run.residentChunks)
            var expected = upscaleNearest(scene.cells, fromWidth: viewport.columns, fromHeight: viewport.rows,
                                          toWidth: width, toHeight: height)
            scene.witch.composite(onto: &expected, width: width, height: height, lightMap: scene.lightMap,
                                  ambient: ScenarioRender.ambientLevel)
            DisplayListRaster.composite(onto: &expected,
                                        ScenarioRender.captionList(title: scenario.title, width: width, height: height))
            lastHUD = HeadlessHUD.composite(
                state: ScenarioRender.readoutState(run: run, canvas: canvas, topInset: topInset),
                canvas: canvas, ui: ScenarioRender.readoutUI(canvas: canvas),
                onto: &expected, width: width, height: height)
            XCTAssertEqual(frame, expected, "frame \(frames), tick \(mirror.tick)")
            depths.append(StreamedWorldMap.depth(forWorldY: run.character.position.y))
            frames += 1
        }
        XCTAssertEqual(frames, (scenario.durationTicks + 1) / 2)
        let lastDepth = try XCTUnwrap(depths.last)
        XCTAssertGreaterThanOrEqual(lastDepth, 600)
        let readouts = try XCTUnwrap(lastHUD).items.compactMap { item -> DisplayRect? in
            guard case .text(let rect, let runs, _) = item, runs.map(\.text) == ["Depth \(lastDepth)"] else { return nil }
            return rect
        }
        XCTAssertEqual(readouts.count, 1, "the last frame's HUD draws Depth \(lastDepth) once")
        if let rect = readouts.first {
            XCTAssertGreaterThanOrEqual(rect.y, topInset, "below the caption band")
            XCTAssertLessThanOrEqual(rect.x + rect.width, canvas.width)
            XCTAssertLessThanOrEqual(rect.y + rect.height, canvas.height)
        }
        XCTAssertEqual(depths, depths.sorted(), "the readout never falls back")
        XCTAssertGreaterThanOrEqual(Set(depths).count, 5)
    }
}
