@testable import SimulationCore
import XCTest

/// A territory member that wanders farther than two chunks from the
/// character walks its territory's waypoints in array order from `id % count`;
/// closer, in any other state, or of a kind that does not follow paths, it
/// moves as it would without a territory.
final class StreamedTerritoryPatrolTests: XCTestCase {
    /// What a creature did on one patrolling tick (`patrolTick`).
    enum PatrolTick: Equatable {
        case still, advanced, closer
    }

    /// The patrol invariant of one tick a creature wanders before and after,
    /// starting farther than `Creature.patrolMinPlayerDistance` from the
    /// character: exactly one of standing still with the same step, taking
    /// the next waypoint, or closing on its target by exactly one column (on
    /// the same row, or one row off where `allowsHop`). Nil when none holds.
    static func patrolTick(before: Creature, after: Creature, territory: TerritoryComponent,
                           allowsHop: Bool = false) -> PatrolTick? {
        if after.position == before.position && after.patrolStep == before.patrolStep { return .still }
        if after.patrolStep == before.patrolStep + 1 { return .advanced }
        guard after.patrolStep == before.patrolStep else { return nil }
        let target = territory.waypoints[Creature.patrolWaypointIndex(id: before.id, step: before.patrolStep,
                                                                      count: territory.waypoints.count)]
        let rise = abs(after.position.y - before.position.y)
        guard rise == 0 || (allowsHop && rise == 1) else { return nil }
        return abs(target.x - after.center.x) == abs(target.x - before.center.x) - 1 ? .closer : nil
    }

    // MARK: - Fixtures

    private let bounds = -512...511
    /// The patrol distance: one more cell than `patrolMinPlayerDistance`.
    private let far = Creature.patrolMinPlayerDistance + 1

    /// Start index 1 % 4 = 1 for id 1: (80, 0), 22 columns left of a crawler
    /// at x 100 (center 102); then (120, 0).
    private let leftFirstWaypoints = [CellPosition(x: 150, y: 0), CellPosition(x: 80, y: 0),
                                      CellPosition(x: 120, y: 0), CellPosition(x: 60, y: 0)]
    /// Start index 1 % 4 = 1 for id 1: (90, 0), 12 columns left of a crawler
    /// at x 100; then (100, 0).
    private let interruptWaypoints = [CellPosition(x: 150, y: 0), CellPosition(x: 90, y: 0),
                                      CellPosition(x: 100, y: 0), CellPosition(x: 60, y: 0)]
    /// Four waypoints 12 columns apart; start index 7 % 4 = 3 for id 7.
    private let orderWaypoints = [CellPosition(x: 100, y: 0), CellPosition(x: 112, y: 0),
                                  CellPosition(x: 124, y: 0), CellPosition(x: 136, y: 0)]

    /// A floor at y -1 over `floor` (everywhere when nil) and solid columns
    /// `walls` over y 0...10.
    private struct Terrain {
        var floor: ClosedRange<Int>?
        var walls: [Int] = []

        func material(_ cell: CellPosition) -> Material {
            if cell.y == -1 {
                return (floor?.contains(cell.x) ?? true) ? .solid : .empty
            }
            return (0...10).contains(cell.y) && walls.contains(cell.x) ? .solid : .empty
        }
    }

    /// Cells x -64...127, y -64...127.
    private func territory(_ waypoints: [CellPosition]) -> TerritoryComponent {
        TerritoryComponent(center: ChunkPosition(x: 0, y: 0), waypoints: waypoints)
    }

    /// A creature wandering at (`x`, 0), facing right.
    private func wanderer(_ kind: Creature.Kind = .crawler, id: UInt64 = 1, x: Int = 100) -> Creature {
        var creature = Creature(id: id, kind: kind, position: CellPosition(x: x, y: 0))
        creature.state = .wander
        creature.stateTicks = 0
        return creature
    }

    /// The character position whose center lies `distance` cells straight
    /// above `creature`'s center: outside the territory from 128 up.
    private func character(above creature: Creature, distance: Int) -> CellPosition {
        CellPosition(x: creature.center.x - FixtureCharacter.width / 2,
                     y: creature.center.y + distance - FixtureCharacter.height / 2)
    }

    /// One tick with the character's center `distance` cells above the
    /// creature's center.
    private func step(_ creature: inout Creature, distance: Int, territory: TerritoryComponent?,
                      terrain: Terrain = Terrain()) {
        creature.advance(bounds: bounds, materialAt: terrain.material,
                         characterPosition: character(above: creature, distance: distance),
                         characterBody: [], territory: territory)
    }

    /// Steps until a tick on the creature's movement cadence.
    private func stepToMovementTick(_ creature: inout Creature, distance: Int, territory: TerritoryComponent?,
                                    terrain: Terrain = Terrain()) {
        repeat {
            step(&creature, distance: distance, territory: territory, terrain: terrain)
        } while !isMovementTick(creature)
    }

    private func isMovementTick(_ creature: Creature) -> Bool {
        creature.phase % creature.moveInterval == 0
    }

    private func target(of creature: Creature, in territory: TerritoryComponent) -> CellPosition {
        territory.waypoints[Creature.patrolWaypointIndex(id: creature.id, step: creature.patrolStep,
                                                         count: territory.waypoints.count)]
    }

    private func patrolTarget(_ creature: Creature, distance: Int, territory: TerritoryComponent?) -> CellPosition? {
        creature.patrolTarget(territory: territory, characterPosition: character(above: creature, distance: distance))
    }

    // MARK: - Constants

    func testPatrolDistanceIsTwoChunks() {
        XCTAssertEqual(Creature.patrolMinPlayerDistance, 2 * SimulationGrid.chunkSize)
        XCTAssertEqual(Creature.patrolMinPlayerDistance, 128)
        XCTAssertEqual(Creature.patrolWaypointIndex(id: 7, step: 0, count: 4), 3)
        XCTAssertEqual(Creature.patrolWaypointIndex(id: 7, step: 1, count: 4), 0)
        XCTAssertEqual(Creature.patrolWaypointIndex(id: 7, step: 9, count: 4), 0)
        XCTAssertEqual(Creature.patrolWaypointIndex(id: 5, step: 3, count: 1), 0)
    }

    // MARK: - Patrolling

    func testFarMemberWalksToItsFirstWaypointAndTakesTheNext() {
        let territory = territory(leftFirstWaypoints)
        var member = wanderer(id: 1)
        var twin = member
        XCTAssertEqual(patrolTarget(member, distance: far, territory: territory), leftFirstWaypoints[1])
        XCTAssertLessThanOrEqual(leftFirstWaypoints[1].x, member.center.x - 8)

        let startX = member.center.x
        stepToMovementTick(&member, distance: far, territory: territory)
        stepToMovementTick(&twin, distance: far, territory: nil)
        XCTAssertEqual(member.direction, -1)
        XCTAssertEqual(member.center.x, startX - 1)
        XCTAssertEqual(twin.direction, 1, "without a territory it keeps walking right")
        XCTAssertEqual(twin.center.x, startX + 1)

        for tick in 1...300 where abs(member.center.x - leftFirstWaypoints[1].x) > 1 {
            step(&member, distance: far, territory: territory)
            XCTAssertEqual(member.state, .wander, "tick \(tick)")
            XCTAssertEqual(member.patrolStep, 0, "tick \(tick)")
        }
        XCTAssertLessThanOrEqual(abs(member.center.x - leftFirstWaypoints[1].x), 1)

        stepToMovementTick(&member, distance: far, territory: territory)
        XCTAssertEqual(member.patrolStep, 1)
        XCTAssertEqual(patrolTarget(member, distance: far, territory: territory), leftFirstWaypoints[2])
        XCTAssertEqual(member.direction, 1)
    }

    func testWaypointsFollowArrayOrderFromIdAndWrap() {
        let territory = territory(orderWaypoints)
        var member = wanderer(.scuttler, id: 7, x: 117)
        var visited = [Creature.patrolWaypointIndex(id: 7, step: 0, count: orderWaypoints.count)]
        for tick in 1...4000 {
            let before = member
            step(&member, distance: far, territory: territory)
            if before.state == .wander, member.state == .wander {
                XCTAssertNotNil(Self.patrolTick(before: before, after: member, territory: territory), "tick \(tick)")
            }
            guard member.patrolStep != before.patrolStep else { continue }
            XCTAssertEqual(member.patrolStep, before.patrolStep + 1, "tick \(tick)")
            XCTAssertLessThanOrEqual(abs(before.center.x - target(of: before, in: territory).x), 1,
                                     "tick \(tick): every change is an arrival")
            visited.append(Creature.patrolWaypointIndex(id: 7, step: member.patrolStep, count: orderWaypoints.count))
        }
        XCTAssertGreaterThanOrEqual(visited.count, 5)
        XCTAssertEqual(Array(visited.prefix(5)), [3, 0, 1, 2, 3])
        XCTAssertEqual(visited, visited.indices.map { (3 + $0) % orderWaypoints.count })
    }

    func testAtMostOneAdvancePerMovementTick() {
        // Arrives at (59, 0) on its first movement tick, re-aims at (100, 0)
        // beyond the wall and is blocked in the same tick: one advance. The
        // next movement tick is a blocked step: the second.
        let terrain = Terrain(walls: [60])
        let waypoints = [CellPosition(x: 59, y: 0), CellPosition(x: 100, y: 0)]
        let wallTerritory = territory(waypoints)
        var member = wanderer(id: 2, x: 56)
        XCTAssertEqual(member.center.x, 58)
        var steps: [Int] = []
        for _ in 1...2 {
            stepToMovementTick(&member, distance: far, territory: wallTerritory, terrain: terrain)
            XCTAssertEqual(member.position.x, 56)
            steps.append(member.patrolStep)
        }
        XCTAssertEqual(steps, [1, 2])

        let orderTerritory = territory(orderWaypoints)
        var runner = wanderer(.scuttler, id: 7, x: 117)
        for tick in 1...4000 {
            let before = runner.patrolStep
            step(&runner, distance: far, territory: orderTerritory)
            let delta = runner.patrolStep - before
            XCTAssertLessThanOrEqual(delta, 1, "tick \(tick)")
            if !isMovementTick(runner) {
                XCTAssertEqual(delta, 0, "tick \(tick)")
            }
        }
    }

    // MARK: - The 128-cell boundary

    func testAtExactly128MatchesNoTerritoryAnd129Patrols() {
        let territory = territory(leftFirstWaypoints)
        var member = wanderer(id: 1)
        var twin = member
        XCTAssertLessThanOrEqual(target(of: member, in: territory).x, member.center.x - 8)
        for tick in 1...600 {
            step(&member, distance: Creature.patrolMinPlayerDistance, territory: territory)
            step(&twin, distance: Creature.patrolMinPlayerDistance, territory: nil)
            XCTAssertEqual(member, twin, "tick \(tick)")
            XCTAssertEqual(member.patrolStep, 0, "tick \(tick)")
            XCTAssertEqual(twin.patrolStep, 0, "tick \(tick)")
        }

        var farMember = wanderer(id: 1)
        var farTwin = farMember
        stepToMovementTick(&farMember, distance: far, territory: territory)
        stepToMovementTick(&farTwin, distance: far, territory: nil)
        XCTAssertEqual(farMember.direction, -1)
        XCTAssertEqual(farTwin.direction, 1)
        XCTAssertNotEqual(farMember, farTwin)
    }

    // MARK: - Interrupt and resume

    /// A member patrolling the interrupt waypoints until it has passed (90, 0)
    /// and stands 5 columns short of (100, 0).
    private func midPatrolMember(in territory: TerritoryComponent,
                                 file: StaticString = #filePath, line: UInt = #line) -> Creature {
        var member = wanderer(id: 1)
        for _ in 1...300 where !(member.patrolStep == 1 && target(of: member, in: territory).x - member.center.x == 5) {
            step(&member, distance: far, territory: territory)
        }
        XCTAssertEqual(member.patrolStep, 1, file: file, line: line)
        XCTAssertEqual(target(of: member, in: territory).x - member.center.x, 5, file: file, line: line)
        XCTAssertEqual(member.direction, 1, file: file, line: line)
        XCTAssertEqual(member.state, .wander, file: file, line: line)
        return member
    }

    func testPlayerWithin128StopsSteeringKeepsStep() {
        let territory = territory(interruptWaypoints)
        var member = midPatrolMember(in: territory)
        var twin = member
        for tick in 1...60 {
            step(&member, distance: Creature.patrolMinPlayerDistance, territory: territory)
            step(&twin, distance: Creature.patrolMinPlayerDistance, territory: nil)
            XCTAssertEqual(member, twin, "tick \(tick)")
            XCTAssertEqual(member.patrolStep, 1, "tick \(tick)")
            XCTAssertEqual(twin.patrolStep, 1, "tick \(tick)")
            XCTAssertNil(patrolTarget(member, distance: Creature.patrolMinPlayerDistance, territory: territory))
        }
        XCTAssertEqual(member.state, .wander)
        XCTAssertGreaterThan(member.center.x, interruptWaypoints[2].x + 1, "walked past its target without taking it")
    }

    func testBeyond128ResumesStoredTarget() {
        let territory = territory(interruptWaypoints)
        var member = midPatrolMember(in: territory)
        for _ in 1...60 {
            step(&member, distance: Creature.patrolMinPlayerDistance, territory: territory)
        }
        XCTAssertEqual(member.patrolStep, 1)
        XCTAssertEqual(member.direction, 1)
        XCTAssertGreaterThan(member.center.x, interruptWaypoints[2].x + 1)

        let passedX = member.center.x
        stepToMovementTick(&member, distance: far, territory: territory)
        XCTAssertEqual(member.patrolStep, 1)
        XCTAssertEqual(member.direction, -1, "turns back to the stored target")
        XCTAssertEqual(member.center.x, passedX - 1)

        for _ in 1...60 where member.patrolStep == 1 {
            step(&member, distance: far, territory: territory)
        }
        XCTAssertEqual(member.patrolStep, 2)
        XCTAssertEqual(member.state, .wander)
    }

    func testChaseGiveUpResumesStoredTarget() {
        // Step 2 targets index (1 + 2) % 4 = 3: (60, 0), left of the center 102.
        let territory = territory(interruptWaypoints)
        var member = wanderer(id: 1)
        member.state = .chase
        member.patrolStep = 2
        var twin = member
        for tick in 1...60 {
            let before = member
            step(&member, distance: 200, territory: territory)
            step(&twin, distance: 200, territory: nil)
            XCTAssertEqual(member.state, tick < 60 ? .chase : .wander, "tick \(tick)")
            XCTAssertEqual(member.patrolStep, 2, "tick \(tick)")
            if tick < 60 {
                XCTAssertEqual(member.position, before.position, "tick \(tick)")
                XCTAssertEqual(member.direction, 1, "tick \(tick)")
            }
        }
        XCTAssertTrue(isMovementTick(member))
        XCTAssertEqual(target(of: member, in: territory), interruptWaypoints[3])
        XCTAssertEqual(member.direction, -1)
        XCTAssertEqual(member.center.x, 101)
        XCTAssertEqual(twin.direction, 1)
        XCTAssertEqual(twin.center.x, 103)
    }

    func testMovementBlockedMemberNeitherSteersNorAdvances() {
        let territory = territory(leftFirstWaypoints)
        var member = wanderer(id: 1)
        member.statuses.apply(StatusEffect(status: .frozen, remainingTicks: 60, source: .materialIce, potency: 0))
        XCTAssertNotNil(patrolTarget(member, distance: 200, territory: territory))
        let start = member
        var frozenTicks = 0
        for _ in 1...60 {
            step(&member, distance: 200, territory: territory)
            guard member.statuses[.frozen] != nil else { break }
            frozenTicks += 1
            XCTAssertEqual(member.position, start.position, "frozen tick \(frozenTicks)")
            XCTAssertEqual(member.direction, start.direction, "frozen tick \(frozenTicks)")
            XCTAssertEqual(member.patrolStep, start.patrolStep, "frozen tick \(frozenTicks)")
        }
        XCTAssertGreaterThanOrEqual(frozenTicks, 50)
    }

    // MARK: - Blocked steps

    /// Walks the member toward the waypoint beyond an obstacle until a
    /// movement tick keeps it at `blockedX` and takes the next waypoint, then
    /// checks it walks left toward that one.
    private func assertBlockedSkip(terrain: Terrain, waypoints: [CellPosition], startX: Int, blockedX: Int,
                                   file: StaticString = #filePath, line: UInt = #line) {
        let territory = territory(waypoints)
        var member = wanderer(id: 1, x: startX)
        XCTAssertEqual(target(of: member, in: territory), waypoints[1], file: file, line: line)
        var blockedTick: Int?
        for tick in 1...200 where blockedTick == nil {
            let before = member
            step(&member, distance: far, territory: territory, terrain: terrain)
            XCTAssertTrue(member.alive, "tick \(tick)", file: file, line: line)
            guard member.patrolStep != before.patrolStep else { continue }
            blockedTick = tick
            XCTAssertTrue(isMovementTick(member), "tick \(tick)", file: file, line: line)
            XCTAssertEqual(member.position, before.position, "tick \(tick)", file: file, line: line)
            XCTAssertEqual(member.position.x, blockedX, "tick \(tick)", file: file, line: line)
            XCTAssertEqual(member.patrolStep, 1, "tick \(tick)", file: file, line: line)
        }
        XCTAssertNotNil(blockedTick, "never blocked", file: file, line: line)
        XCTAssertEqual(patrolTarget(member, distance: far, territory: territory), waypoints[0], file: file, line: line)

        stepToMovementTick(&member, distance: far, territory: territory, terrain: terrain)
        XCTAssertEqual(member.direction, -1, file: file, line: line)
        XCTAssertEqual(member.position.x, blockedX - 1, file: file, line: line)
        XCTAssertEqual(member.patrolStep, 1, file: file, line: line)
    }

    func testWallBlockedStepTakesNextWaypoint() {
        // Start index 1 % 2 = 1: (70, 0) beyond the wall at x 60, then (30, 0).
        assertBlockedSkip(terrain: Terrain(walls: [60]),
                          waypoints: [CellPosition(x: 30, y: 0), CellPosition(x: 70, y: 0)],
                          startX: 50, blockedX: 56)
    }

    func testLedgeBlockedStepTakesNextWaypoint() {
        // Start index 1 % 2 = 1: (100, 0) past the floor's end at x 70, then (20, 0).
        assertBlockedSkip(terrain: Terrain(floor: 0...70),
                          waypoints: [CellPosition(x: 20, y: 0), CellPosition(x: 100, y: 0)],
                          startX: 60, blockedX: 67)
    }

    func testAllUnreachableWaypointsPaceWithoutSticking() {
        // A pocket between walls at x 40 and 80, every waypoint outside it.
        let terrain = Terrain(walls: [40, 80])
        let waypoints = [CellPosition(x: 20, y: 0), CellPosition(x: 100, y: 0),
                         CellPosition(x: 10, y: 0), CellPosition(x: 120, y: 0)]
        let territory = territory(waypoints)
        var member = wanderer(id: 1, x: 55)
        var lowestX = member.position.x
        var highestX = member.position.x
        var blockedSkips = 0
        for tick in 1...3000 {
            let before = member
            let patrolling = patrolTarget(before, distance: far, territory: territory) != nil
            step(&member, distance: far, territory: territory, terrain: terrain)
            XCTAssertTrue(member.alive, "tick \(tick)")
            XCTAssertFalse(member.movementStepper.deathRule(at: member.position, bounds: bounds,
                                                             materialAt: terrain.material), "tick \(tick)")
            lowestX = min(lowestX, member.position.x)
            highestX = max(highestX, member.position.x)
            if patrolling, member.state == .wander, isMovementTick(member), member.position == before.position {
                XCTAssertEqual(member.patrolStep, before.patrolStep + 1, "tick \(tick): a blocked tick kept its target")
                blockedSkips += 1
            }
        }
        XCTAssertEqual(lowestX, 41)
        XCTAssertEqual(highestX + member.width - 1, 79)
        XCTAssertGreaterThan(blockedSkips, 1)
    }

    func testArrivalIgnoresHeight() {
        // Both waypoints sit in column 30: one in the floor's rock, one in the air.
        let waypoints = [CellPosition(x: 30, y: -1), CellPosition(x: 30, y: 40)]
        let territory = territory(waypoints)
        var member = wanderer(id: 2, x: 60)
        var reachedHeights: [Int] = []
        for tick in 1...300 where reachedHeights.count < 2 {
            let before = member
            step(&member, distance: far, territory: territory)
            guard member.patrolStep > before.patrolStep else { continue }
            let reached = target(of: before, in: territory)
            XCTAssertLessThanOrEqual(abs(before.center.x - reached.x), 1, "tick \(tick)")
            XCTAssertNotEqual(before.center.y, reached.y, "tick \(tick)")
            reachedHeights.append(reached.y)
        }
        XCTAssertEqual(reachedHeights, [-1, 40])
    }

    // MARK: - Exclusions

    func testExcludedKindsIgnoreWaypoints() {
        let territory = territory(leftFirstWaypoints)
        let excluded = Creature.Kind.allCases.filter { !Creature.followsPaths($0) }
        for kind: Creature.Kind in [.turretmoth, .bounder, .skitter, .emberwing, .smallWorm, .largeWorm] {
            XCTAssertTrue(excluded.contains(kind), "\(kind)")
        }
        for kind in Creature.Kind.allCases {
            var member = wanderer(kind)
            var twin = member
            var diverged = false
            for tick in 1...600 {
                step(&member, distance: 200, territory: territory)
                step(&twin, distance: 200, territory: nil)
                if Creature.followsPaths(kind) {
                    diverged = diverged || member != twin
                } else {
                    XCTAssertEqual(member, twin, "\(kind) tick \(tick)")
                    XCTAssertEqual(member.patrolStep, 0, "\(kind) tick \(tick)")
                    XCTAssertEqual(twin.patrolStep, 0, "\(kind) tick \(tick)")
                }
            }
            if Creature.followsPaths(kind) {
                XCTAssertTrue(diverged, "\(kind) follows paths and patrols")
            }
        }
    }

    func testNilOrEmptyTerritoryNeverPatrols() {
        let empty = territory([])
        for kind in Creature.Kind.allCases {
            var member = wanderer(kind)
            var twin = member
            for tick in 1...600 {
                XCTAssertNil(patrolTarget(member, distance: 200, territory: empty), "\(kind) tick \(tick)")
                XCTAssertNil(patrolTarget(twin, distance: 200, territory: nil), "\(kind) tick \(tick)")
                step(&member, distance: 200, territory: empty)
                step(&twin, distance: 200, territory: nil)
                XCTAssertEqual(member, twin, "\(kind) tick \(tick)")
                XCTAssertEqual(member.patrolStep, 0, "\(kind) tick \(tick)")
                XCTAssertEqual(twin.patrolStep, 0, "\(kind) tick \(tick)")
            }
        }
    }

    func testNonWanderStatesUnaffected() {
        let territory = territory(leftFirstWaypoints)
        for kind: Creature.Kind in [.crawler, .cowardmite] {
            for state in Creature.State.allCases where state != .wander && state != .dead {
                var member = wanderer(kind)
                member.state = state
                var twin = member
                var compared = 0
                for tick in 1...600 {
                    step(&member, distance: 200, territory: territory)
                    step(&twin, distance: 200, territory: nil)
                    if member.state == .wander || twin.state == .wander { break }
                    XCTAssertEqual(member, twin, "\(kind) \(state) tick \(tick)")
                    XCTAssertEqual(member.patrolStep, 0, "\(kind) \(state) tick \(tick)")
                    compared += 1
                }
                XCTAssertGreaterThan(compared, 0, "\(kind) \(state)")
            }
        }
    }

    func testMemberWithPlayerInsideTerritoryChasesNeverPatrols() {
        // Cells x -192...-1: the character's center at x -5 is inside, 173
        // columns from the member's center.
        let territory = TerritoryComponent(center: ChunkPosition(x: -2, y: 0),
                                           waypoints: [CellPosition(x: -150, y: 0), CellPosition(x: -100, y: 0)])
        var member = wanderer(id: 1, x: -180)
        let characterCenter = CellPosition(x: -5, y: member.center.y)
        let characterPosition = CellPosition(x: characterCenter.x - FixtureCharacter.width / 2,
                                             y: characterCenter.y - FixtureCharacter.height / 2)
        XCTAssertTrue(territory.cells.contains(characterCenter))
        XCTAssertGreaterThan(characterCenter.x - member.center.x, Creature.patrolMinPlayerDistance)
        for tick in 1...300 {
            member.advance(bounds: bounds, materialAt: Terrain().material, characterPosition: characterPosition,
                           characterBody: [], territory: territory)
            XCTAssertTrue(member.state == .chase || member.state == .attack, "tick \(tick): \(member.state)")
            XCTAssertEqual(member.patrolStep, 0, "tick \(tick)")
            XCTAssertNil(member.patrolTarget(territory: territory, characterPosition: characterPosition), "tick \(tick)")
        }
    }

    // MARK: - Determinism and digests

    func testScriptedPatrolIsDeterministic() {
        // Start index 3 % 2 = 1: (80, 0) beyond the wall at x 70 (a blocked
        // step), then (40, 0) (an arrival); the character comes to 128 cells
        // over ticks 201...260 and leaves again.
        let terrain = Terrain(walls: [70])
        let waypoints = [CellPosition(x: 40, y: 0), CellPosition(x: 80, y: 0)]
        let territory = territory(waypoints)
        var first = wanderer(id: 3, x: 50)
        var second = first
        var arrivals = 0
        var blockedSkips = 0
        var interruptTicks = 0
        var resumes = 0
        var interrupted = false
        for tick in 1...600 {
            let distance = (201...260).contains(tick) ? Creature.patrolMinPlayerDistance : far
            let before = first
            let patrolling = patrolTarget(before, distance: distance, territory: territory) != nil
            step(&first, distance: distance, territory: territory, terrain: terrain)
            step(&second, distance: distance, territory: territory, terrain: terrain)
            XCTAssertEqual(first, second, "tick \(tick)")
            XCTAssertEqual(first.patrolStep, second.patrolStep, "tick \(tick)")
            if distance < far, before.state == .wander, first.state == .wander {
                XCTAssertEqual(first.patrolStep, before.patrolStep, "tick \(tick)")
                interruptTicks += 1
                interrupted = true
            }
            if interrupted, patrolling, isMovementTick(first) {
                resumes += 1
                interrupted = false
            }
            if first.patrolStep > before.patrolStep {
                if abs(before.center.x - target(of: before, in: territory).x) <= 1 {
                    arrivals += 1
                } else {
                    blockedSkips += 1
                }
            }
        }
        XCTAssertGreaterThanOrEqual(arrivals, 1)
        XCTAssertGreaterThanOrEqual(blockedSkips, 1)
        XCTAssertGreaterThanOrEqual(interruptTicks, 1)
        XCTAssertGreaterThanOrEqual(resumes, 1)
    }

    func testCaveRunCreatureFoldIgnoresPatrolStep() {
        let creature = wanderer(id: 1)
        var stepped = creature
        stepped.patrolStep = 5
        XCTAssertEqual(CreatureTick.appendCreatures(0, [creature]), CreatureTick.appendCreatures(0, [stepped]))
        XCTAssertEqual(creature, stepped, "the patrol step is not compared")
    }
}
