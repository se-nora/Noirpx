@testable import CaptureComparison
@testable import SandboxScenarios
import GamePresentation
import SimulationCore
import XCTest

final class StreamedLavaBandTests: XCTestCase {
    private let scenario = SandboxScenario.streamedLavaBand
    /// The first completed tick at which a lava cell lies in the follow
    /// camera's view at the default video size, as measured.
    private let firstLavaTick = 142
    /// The completed tick on which the character of each lower seed's run is
    /// first hurt and what hurts it, as measured.
    private let lowerSeedInjuries: [(seed: UInt64, tick: Int, cause: PlayerVitals.DamageCause)] = [
        (seed: 1, tick: 40, cause: .fallDamage),
        (seed: 2, tick: 47, cause: .creatureProjectile),
    ]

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

    /// Seed 3 is the first seed whose widest camera, 509 cells, shows lava on
    /// the walk east and whose character stays unhurt through the time box:
    /// seeds 1 and 2 show it from the first tick, but a fall hurts seed 1's
    /// character at tick 40 and a generated spitling's shot hurts seed 2's at
    /// tick 47. Seed 3's camera shows lava at every tick.
    func testSeedIsTheFirstWhoseWidestCameraShowsLavaUnhurt() throws {
        let widest = SandboxValidation.longEdgeRange.upperBound
        let streamed = try XCTUnwrap(scenario.streamed)
        func widestVariant(seed: UInt64) -> SandboxScenario {
            SandboxScenario(
                id: "streamed-lava-band-seed-\(seed)", title: scenario.title, summary: scenario.summary,
                durationTicks: scenario.durationTicks, durationRationale: scenario.durationRationale, seed: seed,
                start: streamed.start, cameraLongEdgeCells: widest, inputs: scenario.inputs)
        }
        for injury in lowerSeedInjuries {
            var runner = try StreamedSandboxRunner(scenario: widestVariant(seed: injury.seed),
                                                   residency: StreamedRunCamera())
            try runner.step()
            XCTAssertTrue(try lavaInView(runner.run, longEdge: widest),
                          "seed \(injury.seed) shows lava from the first tick")
            var hurtTick: Int?
            while !runner.isFinished, hurtTick == nil {
                try runner.step()
                if runner.run.vitals.healthThousandths < PlayerVitals.baseMaxHealth * 1000 {
                    hurtTick = runner.tick
                }
            }
            XCTAssertEqual(hurtTick, injury.tick, "seed \(injury.seed)")
            XCTAssertEqual(runner.run.vitals.lastDamageCause, injury.cause, "seed \(injury.seed)")
        }

        var runner = try StreamedSandboxRunner(scenario: widestVariant(seed: 3), residency: StreamedRunCamera())
        while !runner.isFinished {
            try runner.step()
            XCTAssertTrue(try lavaInView(runner.run, longEdge: widest), "seed 3, tick \(runner.tick)")
            XCTAssertEqual(runner.run.vitals.healthThousandths, PlayerVitals.baseMaxHealth * 1000,
                           "seed 3, tick \(runner.tick)")
        }
        XCTAssertEqual(scenario.seed, 3)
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
