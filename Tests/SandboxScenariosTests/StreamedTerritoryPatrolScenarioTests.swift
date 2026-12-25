@testable import CaptureComparison
import GamePresentation
@testable import SandboxScenarios
@testable import SimulationCore
import XCTest

final class StreamedTerritoryPatrolScenarioTests: XCTestCase {
    private let scenario = SandboxScenario.streamedTerritoryPatrol
    /// The planned scuttler that patrols.
    private let memberId: UInt64 = 6
    /// The first completed tick on which it wanders, as measured.
    private let wanderTick = 120
    /// The first completed tick on which it is 8 columns closer to its
    /// waypoint than at `wanderTick`, as measured.
    private let walkTick = 152
    private let walkCells = 8
    /// Its horizontal distance to the waypoint on those ticks.
    private let wanderTargetDistance = 101
    private let walkTargetDistance = 93
    /// The direction it walks, as measured: toward a waypoint to its right.
    /// A creature turns around when it starts wandering, so without its
    /// territory it would walk left.
    private let walkDirection = 1
    /// The columns it covers from the tick before `wanderTick` through
    /// `walkTick`, as measured, with its territory and without it.
    private let patrolOffset = 9
    private let plainWanderOffset = -9
    /// Its Chebyshev distance from the character's center on those ticks.
    private let wanderGap = 148
    private let walkGap = 140

    /// The scuttler wanders from tick 120 and patrols for the rest of the time
    /// box: it never chases, stays more than 128 cells from the standing
    /// character, which is outside its territory, stays in the follow camera's
    /// view, and is 8 columns closer to its first waypoint by the last tick,
    /// which it has not yet reached.
    func testMemberPatrolsFarFromTheCharacter() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        XCTAssertEqual(scenario.runKind, .streamed)
        XCTAssertEqual(streamed.start, .gallery(band: 5))
        XCTAssertEqual(scenario.inputs, [])
        for tick in [wanderTick, walkTick] {
            XCTAssertTrue(scenario.durationRationale.contains("tick \(tick)"), "tick \(tick)")
        }
        XCTAssertEqual(scenario.durationTicks, walkTick)

        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        XCTAssertEqual(runner.run.creatures, [], "nothing patrols before the first tick")
        var startX = 0
        var beforeWander: Creature?
        while !runner.isFinished {
            try runner.step()
            let tick = runner.tick
            XCTAssertEqual(runner.run.vitals.outcome, .playing, "tick \(tick)")
            let member = try XCTUnwrap(runner.run.creatures.first { $0.id == memberId }, "tick \(tick)")
            let territory = try XCTUnwrap(runner.run.creaturePopulation.territory(of: memberId), "tick \(tick)")
            XCTAssertEqual(member.kind, .scuttler)
            XCTAssertTrue(member.alive, "tick \(tick)")
            XCTAssertTrue(member.state == .idle || member.state == .wander, "tick \(tick): \(member.state)")
            let player = runner.run.character.cameraCenter
            let gap = max(abs(member.center.x - player.x), abs(member.center.y - player.y))
            XCTAssertGreaterThanOrEqual(gap, Creature.patrolMinPlayerDistance + 1, "tick \(tick)")
            XCTAssertFalse(territory.cells.contains(player), "tick \(tick): the character is outside the territory")
            let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(
                center: player, longEdgeCells: streamed.cameraLongEdgeCells,
                width: ScenarioCommand.defaultWidth, height: ScenarioCommand.defaultHeight))
            XCTAssertTrue(viewport.visibleCellRange.x.contains(member.center.x), "tick \(tick)")
            XCTAssertTrue(viewport.visibleCellRange.y.contains(member.center.y), "tick \(tick)")

            XCTAssertEqual(member.state, tick < wanderTick ? .idle : .wander, "tick \(tick)")
            XCTAssertEqual(member.patrolStep, 0, "the first waypoint is not reached, tick \(tick)")
            let target = territory.waypoints[Creature.patrolWaypointIndex(
                id: memberId, step: member.patrolStep, count: territory.waypoints.count)]
            let targetDistance = abs(target.x - member.center.x)
            if tick >= wanderTick {
                XCTAssertEqual(member.direction, target.x > member.center.x ? 1 : -1,
                               "tick \(tick): it faces its waypoint")
                XCTAssertEqual(member.direction, walkDirection, "tick \(tick): the measured direction")
            }
            if tick == wanderTick {
                XCTAssertEqual(gap, wanderGap)
                XCTAssertEqual(targetDistance, wanderTargetDistance)
                startX = member.center.x
            }
            if tick > wanderTick {
                let drop = wanderTargetDistance - targetDistance
                XCTAssertEqual(abs(member.center.x - startX), drop, "tick \(tick): it walks toward the waypoint")
                if tick < walkTick {
                    XCTAssertLessThan(drop, walkCells, "tick \(tick)")
                }
            }
            if tick == wanderTick - 1 {
                beforeWander = member
            }
            if tick == walkTick {
                XCTAssertEqual(gap, walkGap)
                XCTAssertEqual(targetDistance, walkTargetDistance)
                XCTAssertEqual(wanderTargetDistance - targetDistance, walkCells)
            }
        }

        let start = try XCTUnwrap(beforeWander)
        let patroller = try XCTUnwrap(runner.run.creatures.first { $0.id == memberId })
        let run = runner.run
        var plain = start
        for _ in wanderTick...walkTick {
            _ = plain.advance(bounds: Simulation.coordinateBounds,
                              materialAt: { run.contactMaterial(at: $0) },
                              characterPosition: run.character.position, characterBody: [])
        }
        XCTAssertEqual(patroller.position.x - start.position.x, patrolOffset)
        XCTAssertEqual(plain.position.x - start.position.x, plainWanderOffset, "without its territory it walks left")
        XCTAssertEqual(plain.direction, -walkDirection)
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
