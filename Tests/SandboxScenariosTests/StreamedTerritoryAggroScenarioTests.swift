@testable import CaptureComparison
import GamePresentation
@testable import SandboxScenarios
@testable import SimulationCore
import XCTest

final class StreamedTerritoryAggroScenarioTests: XCTestCase {
    private let scenario = SandboxScenario.streamedTerritoryAggro
    /// The planned scuttler that joined a territory holding the character.
    private let memberId: UInt64 = 6
    /// The completed tick on which it starts chasing, and its Chebyshev
    /// distance from the character's center then, as measured.
    private let chaseTick = 1
    private let chaseGap = 55
    /// The first completed tick on which it is 20 cells closer, as measured.
    private let closedTick = 80
    private let closing = 20

    /// The scuttler chases from beyond its detection radius because the
    /// character stands inside its territory, runs 20 cells toward the
    /// character within the time box, and stays in the follow camera's view.
    func testMemberChasesTheCharacterFromBeyondDetection() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        XCTAssertEqual(scenario.runKind, .streamed)
        XCTAssertEqual(streamed.start, .gallery(band: 5))
        XCTAssertEqual(scenario.inputs, [])
        for tick in [chaseTick, closedTick] {
            XCTAssertTrue(scenario.durationRationale.contains("tick \(tick)"), "tick \(tick)")
        }
        XCTAssertEqual(scenario.durationTicks, closedTick)

        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        XCTAssertEqual(runner.run.creatures, [], "nothing chases before the first tick")
        var startX = 0
        while !runner.isFinished {
            try runner.step()
            let tick = runner.tick
            XCTAssertEqual(runner.run.vitals.outcome, .playing, "tick \(tick)")
            let member = try XCTUnwrap(runner.run.creatures.first { $0.id == memberId }, "tick \(tick)")
            XCTAssertEqual(member.kind, .scuttler)
            XCTAssertTrue(member.alive, "tick \(tick)")
            XCTAssertTrue(member.state == .chase || member.state == .attack, "tick \(tick)")
            let player = runner.run.character.cameraCenter
            let gap = max(abs(member.center.x - player.x), abs(member.center.y - player.y))
            if tick == chaseTick {
                let territory = try XCTUnwrap(runner.run.creaturePopulation.territory(of: memberId))
                XCTAssertEqual(member.state, .chase)
                XCTAssertTrue(territory.cells.contains(player))
                XCTAssertTrue(territory.cells.contains(member.center))
                XCTAssertEqual(gap, chaseGap)
                XCTAssertGreaterThan(gap, member.detectionRadius)
                XCTAssertGreaterThan(member.center.x, player.x)
                startX = member.center.x
            }
            if tick < closedTick {
                XCTAssertGreaterThan(gap, chaseGap - closing, "tick \(tick)")
            } else {
                XCTAssertLessThanOrEqual(gap, chaseGap - closing)
                XCTAssertGreaterThanOrEqual(startX - member.center.x, closing, "the scuttler runs to the character")
            }
            let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(
                center: player, longEdgeCells: streamed.cameraLongEdgeCells,
                width: ScenarioCommand.defaultWidth, height: ScenarioCommand.defaultHeight))
            XCTAssertTrue(viewport.visibleCellRange.x.contains(member.center.x), "tick \(tick)")
            XCTAssertTrue(viewport.visibleCellRange.y.contains(member.center.y), "tick \(tick)")
        }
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
            XCTAssertEqual(first.run.stateDigest, second.run.stateDigest, "tick \(first.tick)")
        }
        XCTAssertTrue(second.isFinished)
        XCTAssertEqual(first.run.character, second.run.character)
        XCTAssertEqual(first.run.vitals, second.run.vitals)
        XCTAssertEqual(first.run.creatures, second.run.creatures)
        XCTAssertEqual(first.fingerprint, second.fingerprint)
    }
}
