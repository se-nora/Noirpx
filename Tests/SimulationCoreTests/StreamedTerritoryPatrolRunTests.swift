import XCTest
@testable import SimulationCore

/// Patrols in a streamed run's real terrain: members far from the character
/// walk their territory's waypoints, deterministically and folded into the
/// population digest; unassigned creatures never patrol.
final class StreamedTerritoryPatrolRunTests: XCTestCase {
    private let seed = StreamedRunTests.seed

    // MARK: - Fixtures

    /// Focus of the scripted world tests: the center of chunk (143, -80),
    /// deep below the spawn room.
    private let baseFocus = CellPosition(x: 143 * 64 + 32, y: -80 * 64 + 32)
    /// A character far from every chunk the scripted world tests simulate:
    /// every member stays farther than `Creature.patrolMinPlayerDistance`.
    private let farCharacter = FixtureCharacter(position: CellPosition(x: 64, y: -200))

    /// Ticks of the scripted run, and the tick from which the character
    /// stands `interruptDistance` columns beside the member for
    /// `interruptTicks` ticks.
    private let scriptTicks = 900
    private let interruptStartTick = 200
    private let interruptTicks = 60
    private let interruptDistance = 110
    /// Ticks of the lifecycle run, and the ticks from which the character
    /// stands in the member's territory for `lifecycleInsideTicks` ticks.
    private let lifecycleTicks = 450
    private let lifecycleInsideStartTick = 200
    private let lifecycleInsideTicks = 30
    /// The tick the member gives up: it chases through the last inside tick
    /// and `Creature.chaseTicksBeforeGivingUp - 1` ticks after it.
    private var lifecycleGiveUpTick: Int {
        lifecycleInsideStartTick + lifecycleInsideTicks - 1 + Creature.chaseTicksBeforeGivingUp
    }

    /// The home focuses searched for a patrol candidate: up to 50 chunk
    /// columns to either side of `baseFocus`, then the same columns 10 chunk
    /// rows lower and higher.
    private var homeFocuses: [CellPosition] {
        [0, -10, 10, -20, 20].flatMap { rows in
            [0, 10, 20, -10, -20, 30, -30, 40, -40, 50, -50].map { columns in
                CellPosition(x: baseFocus.x + columns * SimulationGrid.chunkSize,
                             y: baseFocus.y + rows * SimulationGrid.chunkSize)
            }
        }
    }

    /// A world loaded around `focus` and a population that has populated it.
    private func makeWorld(population: inout StreamedCreatures, focus: CellPosition) throws -> StreamedWorld {
        var world = try StreamedWorld(seed: seed)
        _ = try world.recenter(on: focus)
        _ = population.advance(world: &world, character: farCharacter, stepCreatures: false)
        return world
    }

    private func step(_ world: inout StreamedWorld, _ population: inout StreamedCreatures,
                      character: FixtureCharacter) throws {
        _ = try world.advance(focus: try XCTUnwrap(world.focus))
        _ = population.advance(world: &world, character: character, stepCreatures: true)
    }

    private func listed(_ id: UInt64, in population: StreamedCreatures) throws -> Creature {
        try XCTUnwrap(population.creatures.first { $0.id == id }, "creature \(id) is not listed")
    }

    /// Whether `creature` is a live member of a territory with waypoints, of
    /// a kind that follows paths and whose attack does not remove it.
    private func patrols(_ creature: Creature, in population: StreamedCreatures) -> Bool {
        guard let territory = population.territory(of: creature.id) else { return false }
        return creature.alive && Creature.followsPaths(creature.kind) && !territory.waypoints.isEmpty
            && species(for: creature.kind).attackMode != .suicideBlast
    }

    /// Whether `creature` stands with room to walk four columns to either side.
    /// The world also puts members on ledges they cannot walk off.
    private func hasRoomToWalk(_ creature: Creature, in world: StreamedWorld) -> Bool {
        let stepper = MovementStepperFactory.stepper(for: species(for: creature.kind))
        return (-4...4).allSatisfy {
            stepper.canStand(at: CellPosition(x: creature.position.x + $0, y: creature.position.y),
                             bounds: 0...StreamedWorld.worldCells.maxX, materialAt: world.simulation.materialForGameplay)
        }
    }

    /// Whether `member` lives and stays in the simulated chunks for the whole
    /// lifecycle run when nobody comes near. Lava can reach a member, and a
    /// patrol can lead it out of the simulated chunks.
    private func staysAlive(_ member: Creature, in population: StreamedCreatures, of world: StreamedWorld) throws -> Bool {
        var population = population
        var world = world
        for _ in 0..<lifecycleTicks {
            try step(&world, &population, character: farCharacter)
            guard population.creatures.contains(where: { $0.id == member.id && $0.alive }) else { return false }
        }
        return true
    }

    /// The first home focus whose population lists a member that patrols, has
    /// room to walk and stays alive.
    private func worldWithPatrolCandidate() throws
        -> (world: StreamedWorld, population: StreamedCreatures, member: Creature, home: CellPosition) {
        for home in homeFocuses {
            var population = StreamedCreatures()
            let world = try makeWorld(population: &population, focus: home)
            if let member = try population.creatures.first(where: {
                try patrols($0, in: population) && hasRoomToWalk($0, in: world)
                    && staysAlive($0, in: population, of: world)
            }) {
                return (world, population, member, home)
            }
        }
        return try XCTUnwrap(nil, "no home focus has a patrol candidate")
    }

    private func target(of creature: Creature, in territory: TerritoryComponent) -> CellPosition {
        territory.waypoints[Creature.patrolWaypointIndex(id: creature.id, step: creature.patrolStep,
                                                         count: territory.waypoints.count)]
    }

    // MARK: - Patrolling

    func testFarMemberPatrolsRealTerrainUnassignedTwinDoesNot() throws {
        var (world, population, member, _) = try worldWithPatrolCandidate()
        let territory = try XCTUnwrap(population.territory(of: member.id))
        let twin = population.testAdd(kind: member.kind,
                                      position: CellPosition(x: member.position.x, y: member.position.y + 40),
                                      character: farCharacter)
        XCTAssertNotEqual(twin, 0)
        population.testMove(id: twin, to: member.position)
        XCTAssertNil(population.territory(of: twin))

        for _ in 0...Creature.idleTicksBeforeWander {
            try step(&world, &population, character: farCharacter)
        }
        XCTAssertEqual(try listed(member.id, in: population).state, .wander)

        var closerTicks = 0
        var twinTicks = 0
        for tick in 1...200 {
            let before = try listed(member.id, in: population)
            try step(&world, &population, character: farCharacter)
            let after = try listed(member.id, in: population)
            // The twin wanders its own way, which can end in lava or outside
            // the simulated chunks.
            if let twin = population.creatures.first(where: { $0.id == twin }) {
                XCTAssertEqual(twin.patrolStep, 0, "tick \(tick)")
                twinTicks += 1
            }
            guard before.state == .wander, after.state == .wander, after.alive else { continue }
            let kind = StreamedTerritoryPatrolTests.patrolTick(before: before, after: after, territory: territory)
            XCTAssertNotNil(kind, "tick \(tick): \(before.position) -> \(after.position), step \(after.patrolStep)")
            if kind == .closer {
                closerTicks += 1
            }
        }
        XCTAssertGreaterThan(closerTicks, 0)
        XCTAssertGreaterThan(twinTicks, 0)
    }

    func testOverCapCreatureDoesNotPatrol() throws {
        let generator = TerritoryGenerator(generator: StreamedWorldGenerator(seed: seed))
        let home = ChunkPosition(cell: baseFocus)
        let region = ChunkRegion(x: home.x - 4 ... home.x + 4, y: home.y - 4 ... home.y + 4)
        let territory = try XCTUnwrap(region.positions.lazy.compactMap { generator.territory(containing: $0) }
            .first { !$0.waypoints.isEmpty })
        let spawns = (0..<5).map { index in
            StreamedCreatureSpawn(kind: .crawler,
                                  cell: CellPosition(x: territory.center.x * SimulationGrid.chunkSize + 2 + 10 * index,
                                                     y: territory.center.y * SimulationGrid.chunkSize + 32))
        }
        var population = StreamedCreatures()
        population.populate(territory.center, plan: spawns, territory: territory, held: [], character: farCharacter)
        XCTAssertEqual(population.creatures.count, 5)
        let row = try XCTUnwrap(population.creatures.first).position.y
        let character = CellPosition(x: territory.cells.minX, y: territory.cells.maxY + 2 * SimulationGrid.chunkSize)

        for (index, creature) in population.creatures.enumerated() {
            let memberTerritory = population.territory(of: creature.id)
            XCTAssertEqual(memberTerritory != nil, index < 4, "index \(index)")
            var stepped = creature
            stepped.state = .wander
            let target = stepped.patrolTarget(territory: memberTerritory, aim: CreatureAim(characterPosition: character))
            XCTAssertEqual(target != nil, index < 4, "index \(index)")
            // Facing away from its waypoint, only a patrolling creature turns.
            if let target { stepped.direction = target.x > stepped.center.x ? -1 : 1 }
            var twin = stepped
            for tick in 1...600 {
                stepped.advance(bounds: StreamedWorld.worldCells.minX...StreamedWorld.worldCells.maxX,
                                materialAt: { $0.y == row - 1 ? .solid : .empty },
                                characterPosition: character, characterBody: .empty, territory: memberTerritory)
                twin.advance(bounds: StreamedWorld.worldCells.minX...StreamedWorld.worldCells.maxX,
                             materialAt: { $0.y == row - 1 ? .solid : .empty },
                             characterPosition: character, characterBody: .empty, territory: nil)
                guard index == 4 else { continue }
                XCTAssertEqual(stepped, twin, "tick \(tick)")
                XCTAssertEqual(stepped.patrolStep, 0, "tick \(tick)")
            }
            if index < 4 {
                XCTAssertNotEqual(stepped, twin, "index \(index) patrols")
            }
        }
    }

    // MARK: - Determinism and digests

    /// A scripted run, where the character stays far except for the
    /// interrupt: the population digest and the member after every tick, and
    /// the patrol steps that rose, split into arrivals and blocked skips.
    private struct ScriptedRun {
        var digests: [UInt64] = []
        var members: [Creature] = []
        var arrivals = 0
        var blockedSkips = 0
    }

    private func scriptedRun(home: CellPosition, memberId: UInt64) throws -> ScriptedRun {
        var population = StreamedCreatures()
        var world = try makeWorld(population: &population, focus: home)
        var run = ScriptedRun()
        var interruptCharacter = farCharacter
        for tick in 1...scriptTicks {
            let before = population.creatures
            let member = try listed(memberId, in: population)
            if tick == interruptStartTick {
                let territory = try XCTUnwrap(population.territory(of: memberId))
                let cells = territory.cells
                let side = member.center.x - cells.minX < cells.maxX - member.center.x ? -1 : 1
                interruptCharacter = FixtureCharacter(position: CellPosition(
                    x: member.center.x + side * interruptDistance - FixtureCharacter.width / 2,
                    y: member.center.y - FixtureCharacter.height / 2))
            }
            let interrupted = (interruptStartTick..<interruptStartTick + interruptTicks).contains(tick)
            try step(&world, &population, character: interrupted ? interruptCharacter : farCharacter)
            run.digests.append(population.appendCreatureDigest(0))
            run.members.append(try listed(memberId, in: population))
            for previous in before {
                guard let territory = population.territory(of: previous.id), !territory.waypoints.isEmpty,
                      let current = population.creatures.first(where: { $0.id == previous.id }),
                      current.patrolStep > previous.patrolStep else { continue }
                XCTAssertEqual(current.patrolStep, previous.patrolStep + 1, "tick \(tick) creature \(previous.id)")
                if abs(previous.center.x - target(of: previous, in: territory).x) <= 1 {
                    run.arrivals += 1
                } else {
                    run.blockedSkips += 1
                }
            }
        }
        return run
    }

    func testScriptedPatrolRunIsDeterministic() throws {
        let (_, population, member, home) = try worldWithPatrolCandidate()
        let territory = try XCTUnwrap(population.territory(of: member.id))

        let first = try scriptedRun(home: home, memberId: member.id)
        let second = try scriptedRun(home: home, memberId: member.id)
        XCTAssertEqual(first.digests, second.digests)
        XCTAssertEqual(first.arrivals, second.arrivals)
        XCTAssertEqual(first.blockedSkips, second.blockedSkips)
        XCTAssertGreaterThan(first.arrivals + first.blockedSkips, 0)

        // Unchanged through the interrupt, then steered again.
        let interruptStart = first.members[interruptStartTick - 2]
        XCTAssertEqual(interruptStart.state, .wander)
        XCTAssertNotNil(interruptStart.patrolTarget(territory: territory, aim: CreatureAim(characterPosition: farCharacter.position)))
        for tick in interruptStartTick..<interruptStartTick + interruptTicks {
            let stepped = first.members[tick - 1]
            XCTAssertEqual(stepped.state, .wander, "tick \(tick)")
            XCTAssertEqual(stepped.patrolStep, interruptStart.patrolStep, "tick \(tick)")
        }
        let resumeTick = try XCTUnwrap((interruptStartTick + interruptTicks...scriptTicks).first { tick in
            let before = first.members[tick - 2]
            let after = first.members[tick - 1]
            return after.phase % after.moveInterval == 0 && after.state == .wander
                && (after.patrolStep != before.patrolStep
                    || abs(target(of: before, in: territory).x - after.center.x)
                        < abs(target(of: before, in: territory).x - before.center.x))
        })
        XCTAssertGreaterThanOrEqual(resumeTick, interruptStartTick + interruptTicks)
    }

    // MARK: - Lifecycle

    /// A run where the character stays far, stands in the member's territory
    /// for `lifecycleInsideTicks` ticks and leaves again: the population
    /// digest and the member after every tick, the ticks any listed creature
    /// held a path goal or path, and the character that stood inside.
    private struct LifecycleRun {
        var digests: [UInt64] = []
        var members: [Creature] = []
        var pathStateTicks: [Int] = []
        var insideCharacter: FixtureCharacter?
    }

    private func lifecycleRun(home: CellPosition, memberId: UInt64) throws -> LifecycleRun {
        var population = StreamedCreatures()
        var world = try makeWorld(population: &population, focus: home)
        var run = LifecycleRun()
        for tick in 1...lifecycleTicks {
            if tick == lifecycleInsideStartTick {
                let member = try listed(memberId, in: population)
                let territory = try XCTUnwrap(population.territory(of: memberId))
                XCTAssertTrue(territory.cells.contains(member.center))
                run.insideCharacter = StreamedTerritoryAssignmentTests.insideCharacter(for: member, in: territory)
            }
            let inside = (lifecycleInsideStartTick..<lifecycleInsideStartTick + lifecycleInsideTicks).contains(tick)
            let character = try inside ? XCTUnwrap(run.insideCharacter) : farCharacter
            try step(&world, &population, character: character)
            run.digests.append(population.appendCreatureDigest(0))
            run.members.append(try listed(memberId, in: population))
            if population.creatures.contains(where: { $0.pathGoal != nil || $0.currentPath != nil }) {
                run.pathStateTicks.append(tick)
            }
        }
        return run
    }

    func testTerritoryMemberPatrolsChasesInsideAndResumesPatrol() throws {
        let (_, population, member, home) = try worldWithPatrolCandidate()
        let territory = try XCTUnwrap(population.territory(of: member.id))

        let first = try lifecycleRun(home: home, memberId: member.id)
        let second = try lifecycleRun(home: home, memberId: member.id)
        XCTAssertEqual(first.digests, second.digests)
        XCTAssertNotNil(first.insideCharacter)
        let giveUpTick = lifecycleGiveUpTick
        XCTAssertLessThan(lifecycleTicks, giveUpTick + Creature.wanderTicksBeforeIdle)

        // Far: wanders after the idle ticks, then walks toward its waypoint.
        let wanderTick = try XCTUnwrap((1...lifecycleTicks).first { first.members[$0 - 1].state == .wander })
        XCTAssertEqual(wanderTick, Creature.idleTicksBeforeWander)
        let farCenterX = farCharacter.position.x + FixtureCharacter.width / 2
        let farCenterY = farCharacter.position.y + FixtureCharacter.height / 2
        var closerTicks = 0
        for tick in 1..<lifecycleInsideStartTick {
            let after = first.members[tick - 1]
            let distance = max(abs(after.center.x - farCenterX), abs(after.center.y - farCenterY))
            XCTAssertGreaterThan(distance, 2 * Creature.patrolMinPlayerDistance, "tick \(tick)")
            guard tick > 1, first.members[tick - 2].state == .wander, after.state == .wander else { continue }
            let kind = StreamedTerritoryPatrolTests.patrolTick(before: first.members[tick - 2], after: after,
                                                               territory: territory)
            XCTAssertNotNil(kind, "tick \(tick)")
            if kind == .closer {
                closerTicks += 1
            }
        }
        XCTAssertGreaterThan(closerTicks, 0)

        // Inside: chases, and its patrol state stays as it was.
        let beforeChase = first.members[lifecycleInsideStartTick - 2]
        XCTAssertEqual(beforeChase.state, .wander)
        for tick in lifecycleInsideStartTick..<lifecycleInsideStartTick + lifecycleInsideTicks {
            let stepped = first.members[tick - 1]
            XCTAssertEqual(stepped.state, .chase, "tick \(tick)")
            XCTAssertEqual(stepped.patrolStep, beforeChase.patrolStep, "tick \(tick)")
            XCTAssertNil(stepped.patrolTarget(territory: territory, aim: CreatureAim(characterPosition: farCharacter.position)),
                         "tick \(tick)")
        }

        // Gives up after the chase ticks, then patrols the same waypoint again.
        for tick in lifecycleInsideStartTick + lifecycleInsideTicks..<giveUpTick {
            XCTAssertEqual(first.members[tick - 1].state, .chase, "tick \(tick)")
            XCTAssertEqual(first.members[tick - 1].patrolStep, beforeChase.patrolStep, "tick \(tick)")
        }
        XCTAssertEqual(first.members[giveUpTick - 1].state, .wander)
        let resumeTick = try XCTUnwrap((giveUpTick...lifecycleTicks).first { tick in
            let after = first.members[tick - 1]
            let kind = StreamedTerritoryPatrolTests.patrolTick(before: first.members[tick - 2], after: after,
                                                               territory: territory)
            return after.state == .wander && after.phase % after.moveInterval == 0
                && (kind == .closer || kind == .advanced)
        })
        XCTAssertGreaterThanOrEqual(resumeTick, giveUpTick)
        for tick in lifecycleInsideStartTick..<resumeTick {
            XCTAssertEqual(first.members[tick - 1].patrolStep, beforeChase.patrolStep, "tick \(tick)")
        }
        // The first steering tick walks toward that waypoint or skips it at a
        // ledge or wall.
        let resumedStep = first.members[resumeTick - 1].patrolStep
        XCTAssertTrue((beforeChase.patrolStep...beforeChase.patrolStep + 1).contains(resumedStep))
        XCTAssertGreaterThanOrEqual(first.members[lifecycleTicks - 1].patrolStep, resumedStep)
    }

    func testStreamedTerritoryBehaviorUsesNoPathing() throws {
        let (_, _, member, home) = try worldWithPatrolCandidate()
        XCTAssertTrue(Creature.followsPaths(member.kind))
        let run = try lifecycleRun(home: home, memberId: member.id)
        var chasing = run.members[lifecycleInsideStartTick - 1]
        XCTAssertEqual(chasing.state, .chase)
        XCTAssertEqual(run.pathStateTicks, [])

        // A pathing run would hand the same chasing creature a search.
        XCTAssertNil(chasing.pathGoal)
        XCTAssertNotNil(chasing.requestPath(to: farCharacter.position, worldTick: 1))
        XCTAssertNotNil(chasing.pathGoal)
    }

    func testDigestFoldsMembersPatrolStepOnly() throws {
        var (_, population, member, _) = try worldWithPatrolCandidate()
        let twin = population.testAdd(kind: member.kind,
                                      position: CellPosition(x: member.position.x, y: member.position.y + 40),
                                      character: farCharacter)
        XCTAssertNotEqual(twin, 0)
        XCTAssertNil(population.territory(of: twin))
        let digest = population.appendCreatureDigest(0)

        population.testSetPatrolStep(id: member.id, to: 1)
        XCTAssertNotEqual(population.appendCreatureDigest(0), digest)
        population.testSetPatrolStep(id: member.id, to: 0)
        XCTAssertEqual(population.appendCreatureDigest(0), digest)

        population.testSetPatrolStep(id: twin, to: 1)
        XCTAssertEqual(population.appendCreatureDigest(0), digest, "an unassigned creature's step is not folded")
    }
}
