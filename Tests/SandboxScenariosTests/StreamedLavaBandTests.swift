@testable import CaptureComparison
@testable import SandboxScenarios
import GamePresentation
import SimulationCore
import XCTest

final class StreamedLavaBandTests: XCTestCase {
    private let scenario = SandboxScenario.streamedLavaBand
    /// The first completed tick at which a lava cell lies in the follow
    /// camera's view at the default video size, as measured.
    private let firstLavaTick = 23

    /// Whether a lava cell lies in the follow camera's view of `run` at
    /// `longEdge` cells on the long edge of a `width` x `height` frame.
    private func lavaInView(_ run: StreamedRun, longEdge: Int, width: Int = ScenarioCommand.defaultWidth,
                            height: Int = ScenarioCommand.defaultHeight) throws -> Bool {
        let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(
            center: run.character.cameraCenter, longEdgeCells: longEdge, width: width, height: height))
        let range = viewport.visibleCellRange
        for chunk in viewport.visibleChunks.positions {
            guard let cells = run.snapshot.chunk(at: chunk)?.cells, cells.contains(.lava) else { continue }
            let chunkX = chunk.x * Simulation.chunkWidth
            let chunkY = chunk.y * Simulation.chunkWidth
            for y in chunkY..<(chunkY + Simulation.chunkWidth) where range.y.contains(y) {
                for x in chunkX..<(chunkX + Simulation.chunkWidth) where range.x.contains(x) {
                    if try run.snapshot.material(at: CellPosition(x: x, y: y)) == .lava { return true }
                }
            }
        }
        return false
    }

    /// Lava enters the camera's view at the measured tick and stays in view
    /// to the end of the time box.
    func testLavaComesIntoViewAtTheMeasuredTickAndStays() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        XCTAssertEqual(scenario.runKind, .streamed)
        XCTAssertEqual(streamed.start, .gallery(band: 6))
        XCTAssertTrue(scenario.durationRationale.contains(String(firstLavaTick)))
        XCTAssertEqual(scenario.durationTicks, firstLavaTick + 30)

        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        while !runner.isFinished {
            try runner.step()
            let visible = try lavaInView(runner.run, longEdge: streamed.cameraLongEdgeCells)
            XCTAssertEqual(visible, runner.tick >= firstLavaTick, "tick \(runner.tick)")
        }
    }

    /// Seed 2 is the first seed whose widest camera, 509 cells, shows lava
    /// within 600 ticks of the walk east: seed 1's never does, seed 2's shows
    /// it from the first tick. The scenario's long edge is the smallest from
    /// 160 that shows lava, so 160 itself.
    func testSeedIsTheFirstWhoseWidestCameraShowsLava() throws {
        let widest = SandboxValidation.longEdgeRange.upperBound
        let streamed = try XCTUnwrap(scenario.streamed)
        let seedOne = SandboxScenario(
            id: "streamed-lava-band-seed-1", title: scenario.title, summary: scenario.summary,
            durationTicks: 600, durationRationale: scenario.durationRationale, seed: 1,
            start: streamed.start, cameraLongEdgeCells: widest, inputs: scenario.inputs)
        var seedOneRunner = try StreamedSandboxRunner(scenario: seedOne, residency: StreamedRunCamera())
        while !seedOneRunner.isFinished {
            try seedOneRunner.step()
            XCTAssertFalse(try lavaInView(seedOneRunner.run, longEdge: widest), "seed 1, tick \(seedOneRunner.tick)")
        }

        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        try runner.step()
        XCTAssertTrue(try lavaInView(runner.run, longEdge: widest))
        XCTAssertEqual(scenario.seed, 2)
        XCTAssertEqual(streamed.cameraLongEdgeCells, 160)
    }

    /// At every captured frame each chunk the follow camera shows is resident,
    /// at the default video size and two smaller ones.
    func testEveryCapturedFollowViewIsResident() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        let sizes = [(ScenarioCommand.defaultWidth, ScenarioCommand.defaultHeight), (160, 90), (320, 180)]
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
        XCTAssertEqual(first.fingerprint, second.fingerprint)
    }
}
