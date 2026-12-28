import XCTest
@testable import SimulationCore

/// Ground creatures following waypoint paths: the request rules and the
/// follower, over a dictionary of cells.
final class CreaturePathfindingTests: XCTestCase {
    private typealias Cells = [CellPosition: Material]

    private let bounds = 0...127

    private func cell(_ x: Int, _ y: Int) -> CellPosition {
        CellPosition(x: x, y: y)
    }

    private func fill(_ cells: inout Cells, x: ClosedRange<Int>, y: ClosedRange<Int>,
                      _ material: Material = .solid) {
        for column in x {
            for row in y { cells[cell(column, row)] = material }
        }
    }

    /// A floor whose surface a creature stands on at y = 16.
    private func flatFloor() -> Cells {
        var cells = Cells()
        fill(&cells, x: 0...127, y: 0...15)
        return cells
    }

    /// `flatFloor` with a one-cell step up at x = 64.
    private func steppedFloor() -> Cells {
        var cells = flatFloor()
        fill(&cells, x: 64...123, y: 16...16)
        return cells
    }

    private func chaser(_ kind: Creature.Kind = .crawler, at position: CellPosition) -> Creature {
        var creature = Creature(id: 1, kind: kind, position: position)
        creature.state = .chase
        return creature
    }

    private func result(_ status: PathResult.Status, _ path: [CellPosition]? = nil,
                        id: UInt64 = 1) -> PathResult {
        PathResult(requesterId: id, status: status, path: path, totalCost: 0, expandedNodes: 0)
    }

    /// Requests `goal` at `tick` and delivers `path` as the answer.
    private func give(_ creature: inout Creature, path: [CellPosition], goal: CellPosition,
                      tick: UInt64 = 1) {
        _ = creature.requestPath(to: goal, worldTick: tick)
        creature.receivePath(result(.found, path))
    }

    private func follow(_ creature: inout Creature, _ cells: Cells) -> [CellPosition] {
        var visited: [CellPosition] = []
        while visited.count < 200,
              let next = creature.advanceAlongPath(bounds: bounds, materialAt: { cells[$0] ?? .empty }) {
            creature.position = next
            visited.append(next)
        }
        return visited
    }

    private func advance(_ creature: inout Creature, _ cells: Cells, player: CellPosition) {
        creature.phase = creature.moveInterval - 1
        creature.advance(bounds: bounds, materialAt: { cells[$0] ?? .empty },
                         characterPosition: player, characterBody: [])
    }

    func testWaypointPathIsSessionOnly() {
        func requireSendable<T: Sendable & Equatable>(_: T.Type) {}
        requireSendable(WaypointPath.self)
        requireSendable(PathGoal.self)

        let plain = chaser(at: cell(50, 16))
        var following = plain
        give(&following, path: [cell(52, 20), cell(84, 20)], goal: cell(80, 16))

        XCTAssertNotNil(following.currentPath)
        XCTAssertNotNil(following.pathGoal)
        XCTAssertEqual(following, plain)
        XCTAssertEqual(CreatureTick.appendCreatures(0, [following]),
                       CreatureTick.appendCreatures(0, [plain]))
    }

    func testPathStateIsNotInSessionDigest() throws {
        let plain = try tunnelRun()
        var following = plain
        following.testMutateCreature(at: 0) {
            $0.state = .chase
            give(&$0, path: [cell(60, 20), cell(84, 20)], goal: cell(87, 24))
            $0.state = plain.creatures[0].state
        }
        XCTAssertNotNil(following.creatures[0].currentPath)
        XCTAssertEqual(following.sessionDigest, plain.sessionDigest)
    }

    func testRequestAndReceiveRules() {
        let goal = cell(80, 16)
        var creature = chaser(at: cell(50, 16))
        XCTAssertEqual(creature.requestPath(to: goal, worldTick: 5),
                       PathRequest(requesterId: 1, start: cell(50, 16), goal: goal,
                                   costLimit: 24_000, movementMode: .ground))

        let followers: Set<Creature.Kind> = [
            .crawler, .basher, .scuttler, .chargeshade, .cowardmite, .suicidegrub, .broodmaw, .broodmite,
            .splitling, .summoner, .minion,
        ]
        for kind in Creature.Kind.allCases {
            XCTAssertEqual(Creature.followsPaths(kind), followers.contains(kind), "\(kind)")
        }
        for kind in [Creature.Kind.bounder, .turretmoth, .smallWorm] {
            var other = chaser(kind, at: cell(50, 16))
            XCTAssertNil(other.requestPath(to: goal, worldTick: 5), "\(kind)")
            XCTAssertNil(other.pathGoal, "\(kind)")
        }

        let first = [cell(52, 20), cell(68, 20), cell(84, 20)]
        creature.receivePath(result(.found, first))
        XCTAssertEqual(creature.currentPath,
                       WaypointPath(waypoints: first, goal: goal, lastPathRequestTick: 5))
        XCTAssertEqual(creature.currentPath?.currentIndex, 1)

        creature.currentPath?.currentIndex = 2
        _ = creature.requestPath(to: goal, worldTick: 13)
        creature.receivePath(result(.found, first))
        XCTAssertEqual(creature.currentPath?.currentIndex, 2, "an equal path keeps its index")

        creature.receivePath(result(.searching, [cell(52, 20)]))
        XCTAssertEqual(creature.currentPath?.waypoints, first, "a partial path is never adopted")
        XCTAssertEqual(creature.pathGoal?.searching, true)

        creature.receivePath(result(.unreachable))
        XCTAssertNil(creature.currentPath)
        XCTAssertEqual(creature.pathGoal?.searching, false)

        creature.receivePath(result(.found, [cell(52, 20)]))
        XCTAssertEqual(creature.currentPath?.waypoints, [cell(52, 20)])
        XCTAssertEqual(creature.currentPath?.currentIndex, 0, "a path within the goal tile")

        creature.receivePath(result(.found, [cell(52, 20), cell(60, 36), cell(84, 20)]))
        XCTAssertNil(creature.currentPath, "a waypoint 16 rows up is out of a walker's reach")

        for state in [Creature.State.idle, .wander, .fleeing] {
            var other = chaser(at: cell(50, 16))
            give(&other, path: first, goal: goal)
            other.state = state
            XCTAssertNil(other.requestPath(to: goal, worldTick: 9), "\(state)")
            XCTAssertNil(other.currentPath, "\(state)")
            XCTAssertNil(other.pathGoal, "\(state)")
        }
    }

    func testFollowerPatrolsBetweenTwoWaypoints() {
        let cells = steppedFloor()
        let low = cell(52, 16)
        let high = cell(80, 17)
        var creature = chaser(at: cell(50, 16))

        give(&creature, path: [cell(52, 20), cell(84, 20)], goal: high)
        let there = (51...60).map { cell($0, 16) } + [cell(64, 17)] + (65...78).map { cell($0, 17) }
        XCTAssertEqual(follow(&creature, cells), there)
        XCTAssertNil(creature.currentPath)
        XCTAssertEqual(creature.pathGoal?.stalled, false)

        give(&creature, path: [cell(84, 20), cell(52, 20)], goal: low, tick: 100)
        let back = (64...77).reversed().map { cell($0, 17) } + [cell(60, 16)]
            + (53...59).reversed().map { cell($0, 16) }
        XCTAssertEqual(follow(&creature, cells), back)
        XCTAssertNil(creature.currentPath)
        XCTAssertEqual(creature.pathGoal?.stalled, false)

        var hopper = chaser(at: cell(60, 16))
        give(&hopper, path: [cell(60, 20), cell(84, 20)], goal: high)
        advance(&hopper, cells, player: cell(90, 17))
        XCTAssertEqual(hopper.position, cell(64, 17), "a chasing creature moves along its path")
        XCTAssertEqual(hopper.velocity, SIMD2<Int32>(4, 1))
    }

    func testFollowerRejectsHazardAndBlockedCells() {
        // Each lava cell spoils one hop: the landing body going up, the landing
        // body going down, and a cell only crossed on the way down.
        let cases: [(start: CellPosition, goal: CellPosition, lava: CellPosition)] = [
            (cell(60, 16), cell(80, 17), cell(67, 19)),
            (cell(64, 17), cell(52, 16), cell(61, 16)),
            (cell(64, 17), cell(52, 16), cell(63, 19)),
        ]
        for (start, goal, lava) in cases {
            var cells = steppedFloor()
            let path = [cell(start.x + 2, 20), cell(goal.x + 2, 20)]

            var clear = chaser(at: start)
            give(&clear, path: path, goal: goal)
            XCTAssertNotNil(clear.advanceAlongPath(bounds: bounds, materialAt: { cells[$0] ?? .empty }),
                            "without lava at \(lava) the hop is taken")

            cells[lava] = .lava
            var creature = chaser(at: start)
            give(&creature, path: path, goal: goal)
            XCTAssertNil(creature.advanceAlongPath(bounds: bounds, materialAt: { cells[$0] ?? .empty }),
                         "lava at \(lava)")
            XCTAssertNil(creature.currentPath, "lava at \(lava)")
            XCTAssertEqual(creature.pathGoal?.stalled, true, "lava at \(lava)")
        }

        // Without a path the horizontal stepper takes over and stops at the riser.
        var cells = steppedFloor()
        cells[cell(67, 19)] = .lava
        var creature = chaser(at: cell(60, 16))
        give(&creature, path: [cell(62, 20), cell(82, 20)], goal: cell(80, 17))
        advance(&creature, cells, player: cell(90, 17))
        XCTAssertEqual(creature.position, cell(60, 16))
        XCTAssertNil(creature.currentPath)
        XCTAssertEqual(creature.pathGoal?.stalled, true)
    }

    func testFollowerDropsPathWhenNewWallAppearsAhead() {
        var cells = flatFloor()
        let goal = cell(80, 16)
        var creature = chaser(at: cell(50, 16))
        give(&creature, path: [cell(52, 20), cell(84, 20)], goal: goal)
        XCTAssertEqual(creature.advanceAlongPath(bounds: bounds, materialAt: { cells[$0] ?? .empty }),
                       cell(51, 16))
        creature.position = cell(51, 16)

        fill(&cells, x: 55...55, y: 16...18)
        XCTAssertNil(creature.advanceAlongPath(bounds: bounds, materialAt: { cells[$0] ?? .empty }))
        XCTAssertEqual(creature.position, cell(51, 16))
        XCTAssertNil(creature.currentPath)
        XCTAssertEqual(creature.pathGoal?.stalled, true)

        XCTAssertNil(creature.requestPath(to: goal, worldTick: 20))
        XCTAssertEqual(creature.pathGoal?.stalled, false)
        XCTAssertEqual(creature.pathGoal?.pausedUntilTick, 36)
        XCTAssertNil(creature.requestPath(to: goal, worldTick: 35))
        XCTAssertNotNil(creature.requestPath(to: goal, worldTick: 36))
    }

    func testPauseDropsRunningSearch() {
        var cells = flatFloor()
        let goal = cell(80, 16)
        let moved = cell(70, 16)
        var creature = chaser(at: cell(50, 16))
        give(&creature, path: [cell(52, 20), cell(84, 20)], goal: goal)
        _ = creature.requestPath(to: goal, worldTick: 9)
        creature.receivePath(result(.searching))
        XCTAssertEqual(creature.pathGoal?.searching, true)
        XCTAssertEqual(creature.advanceAlongPath(bounds: bounds, materialAt: { cells[$0] ?? .empty }),
                       cell(51, 16))
        creature.position = cell(51, 16)

        fill(&cells, x: 55...55, y: 16...18)
        XCTAssertNil(creature.advanceAlongPath(bounds: bounds, materialAt: { cells[$0] ?? .empty }))
        XCTAssertEqual(creature.pathGoal?.stalled, true)
        XCTAssertNil(creature.requestPath(to: goal, worldTick: 20))
        XCTAssertEqual(creature.pathGoal?.searching, false, "the pause drops the running search")
        XCTAssertEqual(creature.requestPath(to: moved, worldTick: 36)?.goal, moved,
                       "the first request after the pause takes a new goal")
    }

    func testGoalHeldWhileSearching() {
        let cells = flatFloor()
        var pathfinder = Pathfinder(origin: cell(0, 0), cellWidth: 128, cellHeight: 64,
                                    maxSearchNodesPerTick: 1)
        let held = cell(100, 16)
        let moved = cell(60, 16)
        var creature = chaser(at: cell(10, 16))
        var tick: UInt64 = 0
        var status = PathResult.Status.searching
        while status == .searching, tick < 200 {
            tick += 1
            guard let request = creature.requestPath(to: tick == 1 ? held : moved, worldTick: tick) else {
                return XCTFail("a chasing crawler requests every tick")
            }
            XCTAssertEqual(request.goal, held, "tick \(tick)")
            let answer = pathfinder.step(tick: tick, requests: [request], materialAt: { cells[$0] ?? .empty })[0]
            status = answer.status
            creature.receivePath(answer)
        }
        XCTAssertGreaterThan(tick, UInt64(WaypointPath.replanEveryTicks), "the search outlasts a replan window")
        XCTAssertEqual(status, .found)
        XCTAssertEqual(creature.currentPath?.goal, held)

        XCTAssertEqual(creature.requestPath(to: moved, worldTick: tick + 1)?.goal, moved)
        XCTAssertEqual(creature.pathGoal?.lastPathRequestTick, tick + 1)
    }

    func testNegativeRegionRoundsOutwardToWholeTiles() throws {
        // Rounded toward zero, the grid would start at (-8, -16) and leave the
        // creature outside it.
        let region = CellRect(minX: -13, minY: -21, maxX: 29, maxY: -3)
        var pathing = CreaturePathing(region: region)
        var cells = Cells()
        fill(&cells, x: -13...29, y: -21...(-21))
        let target = cell(20, -20)
        var creatures = [chaser(at: cell(-12, -20))]
        var tick: UInt64 = 0
        while creatures[0].currentPath == nil, tick < 20 {
            tick += 1
            pathing.step(tick: tick, creatures: &creatures, target: target, materialAt: { cells[$0] ?? .empty })
        }
        let path = try XCTUnwrap(creatures[0].currentPath, "\(creatures[0])")
        XCTAssertEqual(path.goal, target)
        XCTAssertEqual(path.waypoints, [-12, -4, 4, 12, 20].map { cell($0, -20) })
    }

    // MARK: - Run wiring

    /// A border ring, two raised surfaces with stairs down into a flooded
    /// tunnel, and a wall to the ceiling over it: the only way across.
    private func tunnelCells() -> Cells {
        var cells = Cells()
        fill(&cells, x: 0...127, y: 0...0, .sanctuaryWall)
        fill(&cells, x: 0...127, y: 55...55, .sanctuaryWall)
        fill(&cells, x: 0...0, y: 0...55, .sanctuaryWall)
        fill(&cells, x: 127...127, y: 0...55, .sanctuaryWall)
        fill(&cells, x: 1...126, y: 1...19)
        fill(&cells, x: 1...50, y: 20...23)
        fill(&cells, x: 51...53, y: 20...22)
        fill(&cells, x: 54...56, y: 20...21)
        fill(&cells, x: 57...59, y: 20...20)
        fill(&cells, x: 76...78, y: 20...20)
        fill(&cells, x: 79...81, y: 20...21)
        fill(&cells, x: 82...84, y: 20...22)
        fill(&cells, x: 85...126, y: 20...23)
        fill(&cells, x: 64...71, y: 24...54)
        fill(&cells, x: 60...75, y: 20...20, .water)
        return cells
    }

    /// An authored run with one creature.
    private func authoredRun(height: Int, cells: Cells, player: CellPosition,
                             creature kind: Creature.Kind = .scuttler,
                             at position: CellPosition) throws -> CaveRun {
        var run = try CaveRun.authored(seed: 7, width: 128, height: height, cells: cells,
                                       playerPosition: player)
        XCTAssertNotNil(run.addCreature(kind: kind, at: position))
        return run
    }

    private func tunnelRun() throws -> CaveRun {
        try authoredRun(height: 56, cells: tunnelCells(), player: cell(85, 24), at: cell(57, 21))
    }

    /// Advances until the creature attacks, at most `ticks` times. Returns the
    /// positions it went through and the tick of the attack.
    private func chaseUntilAttack(_ run: inout CaveRun, ticks: Int) throws
        -> (positions: [CellPosition], attackTick: Int?) {
        var positions = [run.creatures[0].position]
        for tick in 1...ticks {
            try run.advance(horizontal: 0, jump: false)
            let creature = run.creatures[0]
            if creature.position != positions.last { positions.append(creature.position) }
            if creature.state == .attack { return (positions, tick) }
        }
        return (positions, nil)
    }

    func testChaseCrossesUnderWallThroughFloodedTunnel() throws {
        var run = try tunnelRun()
        let chase = try chaseUntilAttack(&run, ticks: 120)
        let expected = [cell(57, 21), cell(60, 20)] + (61...73).map { cell($0, 20) }
            + [cell(76, 21), cell(79, 22), cell(82, 23), cell(85, 24)]
        XCTAssertEqual(chase.positions, expected)
        XCTAssertNotNil(chase.attackTick, "no attack within 120 ticks")

        var unguided = try tunnelRun()
        unguided.creaturePathing = nil
        for tick in 1...300 {
            try unguided.advance(horizontal: 0, jump: false)
            XCTAssertEqual(unguided.creatures[0].position.x, 57, "tick \(tick)")
            XCTAssertNotEqual(unguided.creatures[0].state, .attack, "tick \(tick)")
        }
    }

    /// Steps one chasing crawler's pathing each tick, with the target
    /// `target(tick)`, and returns the ticks at which its goal was taken.
    private func goalTicks(through ticks: ClosedRange<UInt64>,
                           target: (UInt64) -> CellPosition) -> [UInt64] {
        let cells = flatFloor()
        var pathing = CreaturePathing(region: CellRect(minX: 0, minY: 0, maxX: 127, maxY: 63))
        var creatures = [chaser(at: cell(10, 16))]
        var taken: [UInt64] = []
        for tick in ticks {
            pathing.step(tick: tick, creatures: &creatures, target: target(tick),
                         materialAt: { cells[$0] ?? .empty })
            if let goalTick = creatures[0].pathGoal?.lastPathRequestTick, goalTick != taken.last {
                taken.append(goalTick)
            }
        }
        XCTAssertNotNil(creatures[0].currentPath)
        return taken
    }

    func testReplansEveryEightTicks() {
        let taken = goalTicks(through: 1...24) { cell(80 + Int($0 % 2), 16) }
        XCTAssertEqual(taken, [1, 9, 17])
    }

    func testReplansEarlyBeyondSixteenCells() {
        XCTAssertEqual(goalTicks(through: 1...4) { cell($0 == 1 ? 60 : 76, 16) }, [1],
                       "sixteen cells wait for the replan window")
        XCTAssertEqual(goalTicks(through: 1...4) { cell($0 == 1 ? 60 : 77, 16) }, [1, 2])
    }

    func testLongSearchDoesNotStarveOthers() {
        // Requester 1 wants a sealed tile next to it, so its search runs to the
        // cost limit; it is first in line on equal waiting ticks.
        var cells = Cells()
        fill(&cells, x: 272...295, y: 248...271)
        fill(&cells, x: 280...287, y: 256...263, .empty)
        var requests = [PathRequest(requesterId: 1, start: cell(243, 259), goal: cell(283, 259),
                                    costLimit: WaypointPath.searchCostLimit, movementMode: .ground)]
        for index in 0..<10 {
            let start = cell(20 + 48 * index, 40)
            requests.append(PathRequest(requesterId: UInt64(index + 2), start: start,
                                        goal: cell(start.x + 32, 40),
                                        costLimit: WaypointPath.searchCostLimit, movementMode: .ground))
        }
        var pathfinder = Pathfinder(origin: cell(0, 0), cellWidth: 512, cellHeight: 512)
        var foundTick: [UInt64: UInt64] = [:]
        var longStatus = PathResult.Status.searching
        for tick in UInt64(1)...16 {
            let results = pathfinder.step(tick: tick, requests: requests,
                                          materialAt: { cells[$0] ?? .empty })
            if tick == 1 {
                XCTAssertEqual(pathfinder.expandedNodesLastStep, pathfinder.maxSearchNodesPerTick)
                XCTAssertEqual(results.filter { $0.status == .searching }.count, 11)
            }
            for result in results where result.requesterId > 1 && result.status == .found {
                if foundTick[result.requesterId] == nil { foundTick[result.requesterId] = tick }
            }
            if longStatus == .searching { longStatus = results[0].status }
        }
        XCTAssertEqual(longStatus, .unreachable)
        XCTAssertEqual(foundTick.count, 10)
        XCTAssertLessThanOrEqual(foundTick.values.max() ?? .max, 1 + 8)
    }

    /// The `testDeterministicReplayGoldenDigest` script with pathing off ends on
    /// the digest it had before path following.
    func testPathingOffReproducesPreChangeGolden() throws {
        var run = try CaveRun(seed: 12345, width: 256, height: 128)
        run.creaturePathing = nil
        run.character = FixtureCharacter(position: CellPosition(x: run.world.spawn.x + 200,
                                                                y: run.world.spawn.y - 200))
        var digests: [UInt64] = []
        for _ in 0..<50 {
            digests.append(run.sessionDigest)
            try run.advance(horizontal: 1, jump: false)
        }
        XCTAssertEqual(digests.last, 0xa3425633f58d0bb8)
    }

    /// Advances `run` and a copy of it without pathing side by side, comparing
    /// them after every tick.
    private func assertMatchesPathingOff(_ run: inout CaveRun, ticks: Int,
                                         eachTick: (CaveRun) -> Void = { _ in },
                                         file: StaticString = #filePath, line: UInt = #line) throws {
        var off = run
        off.creaturePathing = nil
        for tick in 1...ticks {
            try run.advance(horizontal: 0, jump: false)
            try off.advance(horizontal: 0, jump: false)
            eachTick(run)
            guard run.creatures == off.creatures, run.sessionDigest == off.sessionDigest else {
                return XCTFail("diverged at tick \(tick): \(run.creatures.map(\.position)) with pathing, "
                               + "\(off.creatures.map(\.position)) without", file: file, line: line)
            }
        }
    }

    func testFlatChaseMatchesPathingOff() throws {
        var run = try authoredRun(height: 48, cells: flatFloor(), player: cell(80, 16), at: cell(56, 16))
        var followed = false
        var attacked = false
        try assertMatchesPathingOff(&run, ticks: 100) {
            followed = followed || $0.creatures[0].currentPath != nil
            attacked = attacked || $0.creatures[0].state == .attack
        }
        XCTAssertTrue(followed)
        XCTAssertTrue(attacked)
    }

    func testUnreachableTargetUsesHorizontalStepper() throws {
        var cells = flatFloor()
        fill(&cells, x: 64...79, y: 16...39)
        fill(&cells, x: 96...111, y: 16...39)
        fill(&cells, x: 64...111, y: 32...47)
        var run = try authoredRun(height: 64, cells: cells, player: cell(82, 16), at: cell(52, 16))
        var refused = false
        try assertMatchesPathingOff(&run, ticks: 100) {
            let creature = $0.creatures[0]
            XCTAssertNil(creature.currentPath)
            refused = refused || creature.pathGoal?.searching == false
        }
        XCTAssertTrue(refused, "the creature never asked for the sealed target")
        XCTAssertEqual(run.creatures[0].position, cell(61, 16))
    }

    func testNonChaseStatesIgnorePaths() throws {
        var run = try authoredRun(height: 48, cells: flatFloor(), player: cell(110, 16), at: cell(20, 16))
        XCTAssertNotNil(run.addCreature(kind: .crawler, at: cell(36, 16)))
        let start = run.creatures.map(\.position)
        var moved = false
        try assertMatchesPathingOff(&run, ticks: 120) {
            for creature in $0.creatures {
                XCTAssertTrue(creature.state == .idle || creature.state == .wander, "\(creature.state)")
                XCTAssertNil(creature.currentPath)
                XCTAssertNil(creature.pathGoal)
            }
            moved = moved || $0.creatures.map(\.position) != start
        }
        XCTAssertTrue(moved, "nothing wandered")
    }

    func testPlayerAboveDoesNotCausePacing() throws {
        for (pillarHeight, worldHeight) in [(8, 48), (30, 64)] {
            var cells = flatFloor()
            fill(&cells, x: 70...77, y: 16...(15 + pillarHeight))
            var run = try authoredRun(height: worldHeight, cells: cells,
                                      player: cell(71, 16 + pillarHeight), at: cell(56, 16))
            var lastX = 56
            var chased = false
            try assertMatchesPathingOff(&run, ticks: 200) {
                let creature = $0.creatures[0]
                XCTAssertGreaterThanOrEqual(creature.position.x, lastX, "pillar \(pillarHeight)")
                lastX = creature.position.x
                chased = chased || creature.state == .chase
            }
            XCTAssertTrue(chased, "pillar \(pillarHeight)")
            XCTAssertEqual(run.creatures[0].position, cell(67, 16), "pillar \(pillarHeight)")
        }
    }

    func testPathingNeverWritesTerrain() throws {
        var run = try tunnelRun()
        try run.advance(horizontal: 0, jump: false)
        var creatures = run.creatures
        creatures[0].state = .chase
        var pathing = CreaturePathing(region: CellRect(minX: 0, minY: 0, maxX: 127, maxY: 55))
        let materialAt = { CaveCreatureCells().material(at: $0, in: run.simulation) }
        let before = run.simulation.snapshot.digest
        let start = creatures[0].position
        for tick in UInt64(1)...50 {
            pathing.step(tick: tick, creatures: &creatures, target: cell(87, 24), materialAt: materialAt)
            if let next = creatures[0].advanceAlongPath(bounds: 0...127, materialAt: materialAt) {
                creatures[0].position = next
            }
        }
        XCTAssertNotEqual(creatures[0].position, start)
        XCTAssertEqual(run.simulation.snapshot.digest, before)
    }

    func testSameSeedRunsMatch() throws {
        var first = try tunnelRun()
        var second = try tunnelRun()
        for tick in 1...150 {
            try first.advance(horizontal: 0, jump: false)
            try second.advance(horizontal: 0, jump: false)
            XCTAssertEqual(first.sessionDigest, second.sessionDigest, "tick \(tick)")
        }
    }

    // MARK: - Resume

    /// A generated, so restorable, run with the tunnel layout painted into its
    /// corner, ticked until its scuttler holds a path inside the tunnel.
    private func runHoldingPath() throws -> CaveRun {
        let base = try CaveRun(seed: 7, width: 256, height: 128)
        var run = CaveRun(seed: base.seed, size: base.size, world: base.world,
                          character: FixtureCharacter(position: cell(85, 24)), outcome: .playing,
                          simulation: base.simulation, fallLimit: base.fallLimit, wands: base.wands,
                          biomeName: base.biomeName)
        let layout = tunnelCells()
        // A row a tick, under the per-tick command cap, from the top so nothing
        // falls into a painted row; the water goes in once its bed is there.
        for y in (0...55).reversed() {
            for x in 0...127 {
                let material = layout[cell(x, y)] ?? .empty
                // Saves reject sanctuary walls outside a sanctuary.
                let painted: Material = material == .sanctuaryWall ? .solid : material == .water ? .empty : material
                try run.testEnqueueMaterial(painted, at: cell(x, y))
            }
            try run.advance(horizontal: 0, jump: false)
        }
        for (position, material) in layout where material == .water {
            try run.testEnqueueMaterial(material, at: position)
        }
        try run.advance(horizontal: 0, jump: false)
        XCTAssertNotNil(run.addCreature(kind: .scuttler, at: cell(57, 21)))
        for _ in 0..<60 {
            try run.advance(horizontal: 0, jump: false)
            let creature = run.creatures[0]
            if creature.position.x >= 62, creature.currentPath != nil { return run }
        }
        XCTFail("the scuttler never held a path in the tunnel: \(run.creatures)")
        return run
    }

    private func restored(_ run: CaveRun) throws -> CaveRun {
        let runtimes = run.wands.indices.map {
            WandController(wand: run.wands[$0], manaPool: ManaPool(), seed: run.seed, wandIndex: $0)
                .saveRuntimeState()
        }
        let state = try XCTUnwrap(run.makeSaveState(wandRuntime: runtimes))
        let codec = SaveCodec()
        return try CaveRun.restore(from: try codec.decodeRun(try codec.encodeRun(state)))
    }

    func testColdPathfinderResumeIsDeterministic() throws {
        var control = try runHoldingPath()
        XCTAssertNotNil(control.creatures[0].currentPath)
        var first = try restored(control)
        var second = try restored(control)
        XCTAssertNil(first.creatures[0].currentPath)
        XCTAssertNil(first.creatures[0].pathGoal)
        control.resetCreaturePathing()

        let saved = first.creatures[0].position
        for tick in 1...100 {
            try control.advance(horizontal: 0, jump: false)
            try first.advance(horizontal: 0, jump: false)
            try second.advance(horizontal: 0, jump: false)
            XCTAssertEqual(first.sessionDigest, second.sessionDigest, "tick \(tick)")
            XCTAssertEqual(first.sessionDigest, control.sessionDigest, "tick \(tick)")
        }
        XCTAssertNotEqual(first.creatures[0].position, saved, "the restored creature never moved")
    }

    /// Asserts the first creature holds a path within 4 ticks, well before the
    /// tick count passes the old search's last tick, and moves within 16.
    private func assertGetsAndFollowsPath(_ run: inout CaveRun, creaturePass: Bool = false,
                                          file: StaticString = #filePath, line: UInt = #line) throws {
        let start = run.creatures[0].position
        var pathTick: Int?
        for tick in 1...16 {
            try run.advance(horizontal: 0, jump: false)
            if creaturePass { run.advanceCreatures() }
            if pathTick == nil, run.creatures[0].currentPath != nil { pathTick = tick }
            if pathTick != nil, run.creatures[0].position != start { break }
        }
        XCTAssertLessThanOrEqual(pathTick ?? .max, 4, "\(run.creatures[0])", file: file, line: line)
        XCTAssertNotEqual(run.creatures[0].position, start, "the creature never moved", file: file, line: line)
    }

    func testPathingRestartsInSanctuaryWorld() throws {
        var run = try tunnelRun()
        for _ in 0..<40 { try run.advance(horizontal: 0, jump: false) }
        XCTAssertGreaterThanOrEqual(run.creaturePathing?.lastSteppedTick ?? 0, 40)
        run.enterSanctuary(unlockedSpellIds: [])
        let player = run.character.position
        let x = player.x - 12
        let floor = try XCTUnwrap((0..<player.y + 4).reversed().first {
            run.simulation.materialForGameplay(at: cell(x, $0)) != .empty
        })
        XCTAssertNotNil(run.addCreature(kind: .crawler, at: cell(x, floor + 1)))
        run.testMutateCreature(at: 0) { $0.state = .chase }
        // A sanctuary skips the creature pass: run it over the restarted ticks.
        try assertGetsAndFollowsPath(&run, creaturePass: true)
    }

    @available(*, deprecated)
    func testPathingRestartsAfterLegacyLoad() throws {
        var run = try runHoldingPath()
        let bytes = try run.encodedCaveRun()
        let saved = run.creatures[0]
        for _ in 0..<30 { try run.advance(horizontal: 0, jump: false) }
        run.character = try run.loadCaveRun(from: bytes)
        XCTAssertNil(run.creatures[0].currentPath)
        // Back where the save left it, with no path: only a new search gives one.
        run.testMutateCreature(at: 0) {
            $0.position = saved.position
            $0.state = .chase
            $0.currentPath = nil
            $0.pathGoal = nil
        }
        try assertGetsAndFollowsPath(&run)
    }
}
