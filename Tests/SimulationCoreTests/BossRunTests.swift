@testable import SimulationCore
import WorldTestSupport
import XCTest

/// The boss encounter inside a run: the door, the exit, summons, the reward,
/// real casts, and level transitions. `BossEncounterTests` covers its rules alone.
final class BossRunTests: XCTestCase {
    private static let worldWidth = 160
    private static let worldHeight = 128
    private static let arenas = [false, true].map {
        BossArena(originX: 28, originY: worldHeight / 16 - BossArena.wallThickness, mirrored: $0)
    }
    private let arena = arenas[0]

    // MARK: - Support

    /// An authored world with the arena, solid up to the door sill outside it,
    /// and the player on the main floor row with the body's left template column at `column`.
    private func makeRun(arena: BossArena? = nil, playerColumn column: Int = -12) throws -> CaveRun {
        let arena = arena ?? self.arena
        var cells: [CellPosition: Material] = [:]
        for y in 0..<Self.worldHeight {
            for x in 0..<Self.worldWidth {
                let position = CellPosition(x: x, y: y)
                let outside: Material = y < arena.originY + BossArena.mainFloorRow ? .solid : .empty
                cells[position] = arena.material(at: position) ?? outside
            }
        }
        var run = try CaveRun.authored(seed: 5, width: Self.worldWidth, height: Self.worldHeight, cells: cells,
                                       playerPosition: bodyOrigin(column, in: arena))
        try run.attachBoss(arena: arena)
        return run
    }

    /// A player body on the main floor row at a template column.
    private func bodyOrigin(_ column: Int, in arena: BossArena) -> CellPosition {
        arena.bodyOrigin(column: column, row: BossArena.mainFloorRow, bodyWidth: FixtureCharacter.width)
    }

    /// A run whose fight has begun, with the encounter then put into a chosen state.
    private func makeFight(health: Int = BossEncounter.maxHealth, stage: BossEncounter.Stage = .recover,
                           stageTicksRemaining: Int = 60, patternIndex: Int = 0,
                           playerColumn: Int = 45) throws -> CaveRun {
        var run = try makeRun(playerColumn: playerColumn)
        try run.advance(input: CharacterInput())
        XCTAssertEqual(run.boss?.status, .engaged)
        setBoss(of: &run, health: health, stage: stage, stageTicksRemaining: stageTicksRemaining,
                patternIndex: patternIndex)
        return run
    }

    private func setBoss(of run: inout CaveRun, health: Int, stage: BossEncounter.Stage = .recover,
                         stageTicksRemaining: Int = 60, patternIndex: Int = 0) {
        guard let boss = run.boss else { return XCTFail("the run has no boss") }
        run.boss = BossEncounter(arena: boss.arena, status: .engaged, health: health, position: boss.arena.bossHome,
                                 stage: stage, stageTicksRemaining: stageTicksRemaining, patternIndex: patternIndex,
                                 target: stage == .recover ? nil : run.character.position,
                                 hitFlashTicksRemaining: 0, addIds: boss.addIds,
                                 rewardPickupIds: boss.rewardPickupIds)
    }

    /// Lands the summon of a phase 2 boss on the next tick.
    private func summon(in run: inout CaveRun) throws {
        setBoss(of: &run, health: 160, stage: .windup(.summon), stageTicksRemaining: 1, patternIndex: 2)
        try run.advance(input: CharacterInput())
    }

    /// Hits the boss with a player shot between ticks and runs the encounter alone.
    private func defeatBoss(of run: inout CaveRun) throws {
        let boss = try XCTUnwrap(run.boss)
        run.testInjectDamage(projectilePaths: [(projectileId: 9_999, cells: [boss.position], damageType: .physical,
                                                damageBonus: boss.health, owner: .player)], explosions: [])
        run.advanceBoss()
        run.testInjectDamage(projectilePaths: [], explosions: [])
        XCTAssertEqual(run.boss?.status, .defeated)
    }

    private func bossCenter(_ run: CaveRun) throws -> CellPosition {
        let boss = try XCTUnwrap(run.boss)
        return CellPosition(x: boss.position.x + BossArena.bossBodyWidth / 2,
                            y: boss.position.y + BossArena.bossBodyHeight / 2)
    }

    private func doorMaterials(_ run: CaveRun, _ arena: BossArena) throws -> [Material] {
        let snapshot = run.simulation.snapshot
        return try arena.doorCells.map { try snapshot.material(at: $0) }
    }

    /// Every pack id names a creature that is there, every lock a living one.
    private func assertRelationsAreValid(_ run: CaveRun, line: UInt = #line) {
        let ids = Set(run.creatures.map(\.id))
        let livingIds = Set(run.creatures.filter(\.alive).map(\.id))
        for creature in run.creatures {
            XCTAssertTrue(creature.packId.map(ids.contains) ?? true, "pack of \(creature.id)", line: line)
            XCTAssertTrue(creature.lockedTargetId.map(livingIds.contains) ?? true, "lock of \(creature.id)", line: line)
        }
    }

    private func overlapsDoor(_ creature: Creature, _ arena: BossArena) -> Bool {
        let door = Set(arena.doorCells)
        return creature.bodyCells.contains(where: door.contains)
    }

    private func sandCells(in run: CaveRun) -> [CellPosition] {
        run.simulation.snapshot.fullChunks.flatMap { chunk in
            chunk.cells.enumerated().compactMap { index, material in
                material == .sand
                    ? CellPosition(x: chunk.position.x * 64 + index % 64, y: chunk.position.y * 64 + index / 64)
                    : nil
            }
        }
    }

    /// Sealing writes wall over debris in the doorway: both particles stay
    /// live, the one in an outer column leaves beside the wall exactly once and
    /// the one in the middle column, walled in on every side, keeps waiting.
    func testSealingTheDoorOverDebrisNeitherLosesNorDoublesIt() throws {
        var run = try makeRun(playerColumn: 45)
        run.testSetHealth(100)
        let door = arena.doorCells
        // The row halfway up: its left, middle and right door cells.
        let row = BossArena.doorHeight / 2 * BossArena.wallThickness
        let outer = door[row]
        let middle = door[row + 1]
        let flying = DebrisParticle(id: 1, material: .sand, position: .fromCells(x: outer.x, y: outer.y),
                                    velocity: FixedPoint(x: 0, y: 0), gravityFactor: debrisGravityFactor,
                                    lifetimeTicks: debrisLifetimeTicks)
        var waiting = DebrisParticle(id: 2, material: .sand, position: .fromCells(x: middle.x, y: middle.y),
                                     velocity: FixedPoint(x: 0, y: 0), gravityFactor: debrisGravityFactor,
                                     lifetimeTicks: 0)
        waiting.age = 40
        let thrown = DebrisState(particles: [flying, waiting], nextId: 3)
        run.mutateSimulation { $0.restoreDebris(thrown) }
        XCTAssertEqual(sandCells(in: run), [], "the fixture holds no sand of its own")

        run.advanceBoss()
        XCTAssertEqual(run.boss?.status, .engaged)
        XCTAssertEqual(try doorMaterials(run, arena), Array(repeating: .sanctuaryWall, count: door.count))
        XCTAssertEqual(run.simulation.debrisState, thrown, "sealing touches no particle")
        XCTAssertEqual(sandCells(in: run), [])

        for tick in 1...30 {
            run.testSetHealth(100)
            try run.advance(input: CharacterInput())
            let particles = run.simulation.debrisState.particles
            XCTAssertEqual(particles.map(\.id), [2], "tick \(tick)")
            XCTAssertEqual(particles.first?.position.cell(), middle, "tick \(tick)")
            XCTAssertEqual(particles.first?.lifetimeTicks, 0, "tick \(tick)")
            XCTAssertEqual(sandCells(in: run).count, 1, "tick \(tick)")
            XCTAssertFalse(sandCells(in: run).contains(where: door.contains), "tick \(tick)")
        }
        XCTAssertEqual(try doorMaterials(run, arena), Array(repeating: .sanctuaryWall, count: door.count))
    }

    // MARK: - Door

    private static let settleTicks = 40

    /// Walks in through the door, reversing the input `reverseOffset` ticks
    /// after the latch tick, and checks every tick from the latch on.
    private func checkDoorClose(arena: BossArena, reverseOffset: Int, saturatesQueue: Bool) throws {
        let label = "mirrored \(arena.mirrored) reverse \(reverseOffset) saturated \(saturatesQueue)"
        let inward = arena.mirrored ? -1 : 1
        var probe = try makeRun(arena: arena)
        var latchTick = 0
        while probe.boss?.status == .dormant, latchTick < 200 {
            try probe.advance(input: CharacterInput(horizontal: inward))
            latchTick += 1
        }
        XCTAssertEqual(probe.boss?.status, .engaged, label)

        var run = try makeRun(arena: arena)
        for tick in 1...(latchTick + Self.settleTicks) {
            if saturatesQueue, tick == latchTick {
                try saturateQueue(of: &run, arena: arena)
            }
            let reversed = tick >= latchTick + reverseOffset
            try run.advance(input: CharacterInput(horizontal: reversed ? -inward : inward))
            guard run.boss?.status == .engaged else {
                XCTAssertTrue(try doorMaterials(run, arena).allSatisfy { $0 == .empty }, "\(label) tick \(tick)")
                continue
            }
            XCTAssertGreaterThanOrEqual(tick, latchTick, label)
            XCTAssertEqual(try doorMaterials(run, arena), Array(repeating: .sanctuaryWall, count: 57),
                           "\(label) tick \(tick)")
            XCTAssertTrue(arena.containsBody(origin: run.character.position), "\(label) tick \(tick)")
            XCTAssertFalse(run.character.bodyCells.contains {
                run.simulation.materialForGameplay(at: $0).blocksCharacter
            }, "\(label) tick \(tick)")
        }
        if reverseOffset > 0 {
            XCTAssertEqual(run.boss?.status, .engaged, label)
        }
    }

    /// Fills the next two ticks after the coming one with more spell commands
    /// than a tick runs, and with commands that would open the door again.
    private func saturateQueue(of run: inout CaveRun, arena: BossArena) throws {
        let door = arena.doorCells
        let latchTick = run.simulation.currentTick + 1
        for tick in [latchTick + 1, latchTick + 2] {
            for index in 0..<(Simulation.maxSpellCommandsPerTick + 50) {
                try run.enqueueSpellCommand(SimulationCommand(tick: tick, position: door[index % door.count],
                                                              material: .empty))
            }
            try run.mutateSimulation { simulation in
                for position in door {
                    try simulation.enqueue(SimulationCommand(tick: tick, position: position, material: .solid))
                }
            }
        }
    }

    func testDoorClosesBehindAPlayerWhoTurnsAround() throws {
        for arena in Self.arenas {
            for reverseOffset in 0...3 {
                try checkDoorClose(arena: arena, reverseOffset: reverseOffset, saturatesQueue: false)
            }
        }
    }

    func testDoorClosesWithASaturatedCommandQueue() throws {
        for arena in Self.arenas {
            for reverseOffset in 0...3 {
                try checkDoorClose(arena: arena, reverseOffset: reverseOffset, saturatesQueue: true)
            }
        }
    }

    /// The tick on which a player walking in from the start is sealed in.
    private func latchTick() throws -> Int {
        var run = try makeRun()
        var tick = 0
        while tick < 200 {
            try run.advance(input: CharacterInput(horizontal: 1))
            if run.boss?.status == .engaged { break }
            tick += 1
        }
        XCTAssertLessThan(tick, 200, "the player never got inside")
        return tick
    }

    /// A run one tick before the latch, the player walking in. Built afresh each time, so callers
    /// do not rely on copy independence.
    private func makeRunBeforeLatch() throws -> CaveRun {
        let latch = try latchTick()
        var run = try makeRun()
        for _ in 0..<latch { try run.advance(input: CharacterInput(horizontal: 1)) }
        XCTAssertEqual(run.boss?.status, .dormant)
        XCTAssertEqual(try doorMaterials(run, arena), Array(repeating: .empty, count: 57))
        return run
    }

    func testACreatureBesideTheDoorNeverGetsIntoIt() throws {
        func makeRunWithScuttler(phase: Int) throws -> (run: CaveRun, id: UInt64) {
            var run = try makeRunBeforeLatch()
            let id = try XCTUnwrap(run.addCreature(
                kind: .scuttler, at: arena.bodyOrigin(column: -3, row: BossArena.mainFloorRow, bodyWidth: 3)))
            run.testMutateCreature(at: run.creatures.count - 1) {
                $0.state = .chase
                $0.phase = phase
                $0.movementPhase = phase
            }
            return (run, id)
        }

        var entersWithoutTheBoss = 0
        // Every point of a scuttler's 4-tick move cadence, one of which moves on the latch tick.
        for phase in 0..<4 {
            let controlStart = try makeRunWithScuttler(phase: phase)
            var control = controlStart.run
            control.boss = nil
            try control.advance(input: CharacterInput(horizontal: 1))
            if control.creatures.contains(where: { $0.id == controlStart.id && overlapsDoor($0, arena) }) {
                entersWithoutTheBoss += 1
            }

            let start = try makeRunWithScuttler(phase: phase)
            var run = start.run
            for tick in 0..<Self.settleTicks {
                try run.advance(input: CharacterInput(horizontal: 1))
                let creature = try XCTUnwrap(run.creatures.first { $0.id == start.id })
                XCTAssertFalse(overlapsDoor(creature, arena), "phase \(phase) tick \(tick)")
            }
            XCTAssertEqual(run.boss?.status, .engaged)
        }
        XCTAssertGreaterThan(entersWithoutTheBoss, 0, "the setup never moves into the door on the latch tick")
    }

    func testACreatureInTheDoorIsGoneWithoutLootOrCredit() throws {
        var run = try makeRunBeforeLatch()
        // Above the player's head, in the top of the door.
        let spot = arena.bodyOrigin(column: 0, row: BossArena.mainFloorRow + 9, bodyWidth: 3)
        let leader = try XCTUnwrap(run.addCreature(kind: .bounder, at: spot))
        XCTAssertTrue(run.makePackLeader(creatureId: leader))
        let farAway = arena.bodyOrigin(column: 60, row: BossArena.mainFloorRow, bodyWidth: 4)
        let follower = try XCTUnwrap(run.addCreature(kind: .crawler, at: farAway, packId: leader))
        run.testMutateCreature(at: run.creatures.count - 1) { $0.lockedTargetId = leader }

        try run.advance(input: CharacterInput(horizontal: 1))
        XCTAssertEqual(run.boss?.status, .engaged)
        XCTAssertEqual(run.creatures.map(\.id), [follower])
        XCTAssertNil(run.creatures[0].packId)
        XCTAssertNil(run.creatures[0].lockedTargetId)
        assertRelationsAreValid(run)
        XCTAssertEqual(run.runKills, 0)
        XCTAssertTrue(run.pickups.isEmpty)
        XCTAssertEqual(try doorMaterials(run, arena), Array(repeating: .sanctuaryWall, count: 57))
    }

    func testDiggingTheBottomBorderFails() throws {
        var run = try makeFight()
        let well = arena.bodyOrigin(column: 92, row: BossArena.wallThickness, bodyWidth: FixtureCharacter.width)
        run.character = FixtureCharacter(position: well)
        for depth in 1...BossArena.wallThickness {
            let border = CellPosition(x: well.x + 2, y: well.y - depth)
            XCTAssertFalse(run.dig(at: border))
            try run.testEnqueueMaterial(.empty, at: border)
        }
        try run.advance(input: CharacterInput())
        for depth in 1...BossArena.wallThickness {
            XCTAssertEqual(run.simulation.materialForGameplay(at: CellPosition(x: well.x + 2, y: well.y - depth)),
                           .sanctuaryWall)
        }
    }

    func testAttachBossNeedsTheArenaInsideTheWorldAndOnTheExitBand() throws {
        var run = try makeRun()
        for (originX, originY) in [(-1, 5), (Self.worldWidth - BossArena.width + 1, 5), (28, 4), (28, 6)] {
            XCTAssertThrowsError(try run.attachBoss(arena: BossArena(originX: originX, originY: originY,
                                                                     mirrored: false))) {
                XCTAssertEqual($0 as? SimulationError, .bossArenaPlacementFailed)
            }
        }
    }

    func testAttachBossMeasuresTheArenaFromAGeneratedWorldsExtents() throws {
        var run = try CaveRun(seed: DailyWorld.seed)
        let extents = run.world.extents
        XCTAssertLessThan(extents.minY, 0)
        let bandOriginY = extents.height / CaveRun.completionBandFraction - BossArena.wallThickness
        XCTAssertThrowsError(try run.attachBoss(arena: BossArena(originX: 28, originY: bandOriginY,
                                                                 mirrored: false))) {
            XCTAssertEqual($0 as? SimulationError, .bossArenaPlacementFailed)
        }
        try run.attachBoss(arena: BossArena(originX: extents.minX, originY: extents.minY + bandOriginY,
                                            mirrored: false))
        XCTAssertNotNil(run.boss)
    }

    // MARK: - Exit

    func testTheExitStaysShutUntilTheBossIsDefeated() throws {
        // A generated boss level, so that completing it leads on to the next one.
        var run = try makeLevel()
        XCTAssertTrue(run.placeCharacterInBossArena())
        try run.advance(input: CharacterInput())
        XCTAssertEqual(run.boss?.status, .engaged)
        let well = try XCTUnwrap(run.boss).arena.bodyOrigin(column: 92, row: BossArena.wallThickness,
                                                            bodyWidth: FixtureCharacter.width)
        run.character = FixtureCharacter(position: well)
        for _ in 0..<10 {
            try run.advance(input: CharacterInput())
            XCTAssertEqual(run.character.position, well)
            XCTAssertFalse(run.exitIsOpen)
            XCTAssertNil(run.exitBoundaryRow)
            XCTAssertFalse(run.requestLevelComplete())
            XCTAssertFalse(run.levelComplete)
        }

        try defeatBoss(of: &run)
        XCTAssertTrue(run.exitIsOpen)
        XCTAssertEqual(run.exitBoundaryRow, run.exitBandY)
        try run.advance(input: CharacterInput())
        XCTAssertTrue(run.levelComplete)

        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        let next = try XCTUnwrap(sanctuary.exitSanctuary())
        XCTAssertEqual(next.level, CaveRun.bossLevel + 1)
    }

    // MARK: - Summons

    func testSummonedCreaturesAppearUpToThreeAndLeaveNothing() throws {
        var run = try makeFight()
        for expected in [2, 3, 3] {
            try summon(in: &run)
            let addIds = try XCTUnwrap(run.boss?.addIds)
            XCTAssertEqual(addIds.count, expected)
            XCTAssertEqual(addIds, addIds.sorted())
            let adds = run.creatures.filter { addIds.contains($0.id) }
            XCTAssertEqual(adds.count, expected)
            XCTAssertTrue(adds.allSatisfy { $0.alive && $0.kind == .bounder })
        }

        let ordinary = try XCTUnwrap(run.addCreature(
            kind: .bounder, at: arena.bodyOrigin(column: 12, row: BossArena.mainFloorRow, bodyWidth: 3)))
        let addIds = try XCTUnwrap(run.boss?.addIds)
        for id in addIds + [ordinary] {
            run.killCreature(id: id)
        }
        run.advanceCreatures()
        XCTAssertEqual(run.runKills, 1, "only the ordinary creature counts")

        try run.advance(input: CharacterInput())
        XCTAssertEqual(run.boss?.addIds, [])
        XCTAssertFalse(run.creatures.contains { addIds.contains($0.id) })
        XCTAssertTrue(run.creatures.contains { $0.id == ordinary })
    }

    func testDefeatDismissesTheSummonedCreatures() throws {
        var run = try makeFight()
        try summon(in: &run)
        let addIds = try XCTUnwrap(run.boss?.addIds)
        XCTAssertEqual(addIds.count, 2)
        let hunter = try XCTUnwrap(run.addCreature(
            kind: .crawler, at: arena.bodyOrigin(column: 12, row: BossArena.mainFloorRow, bodyWidth: 4),
            packId: addIds[0]))
        run.testMutateCreature(at: run.creatures.count - 1) { $0.lockedTargetId = addIds[1] }

        try defeatBoss(of: &run)
        XCTAssertEqual(run.creatures.map(\.id), [hunter])
        XCTAssertNil(run.creatures[0].packId)
        XCTAssertNil(run.creatures[0].lockedTargetId)
        assertRelationsAreValid(run)
        XCTAssertEqual(run.runKills, 0)
        XCTAssertEqual(run.pickups.count, CaveRun.bossRewardDrops.count, "the reward and no loot")
    }

    // MARK: - Reward

    func testDefeatDropsTheRewardOnce() throws {
        var run = try makeFight()
        XCTAssertTrue(run.pickups.isEmpty)
        try defeatBoss(of: &run)
        XCTAssertEqual(run.pickups.map(\.drop), CaveRun.bossRewardDrops)
        XCTAssertEqual(run.pickups.map(\.id), run.boss?.rewardPickupIds)
        XCTAssertTrue(run.pickups.allSatisfy { $0.position == arena.rewardPosition })

        // Away from the reward nothing more drops; on it, everything is collected.
        run.character = FixtureCharacter(position: bodyOrigin(10, in: arena))
        for _ in 0..<60 { try run.advance(input: CharacterInput()) }
        XCTAssertEqual(run.pickups.count, CaveRun.bossRewardDrops.count)
        let gold = run.runGold
        run.character = FixtureCharacter(position: bodyOrigin(50, in: arena))
        try run.advance(input: CharacterInput())
        XCTAssertEqual(run.runGold, gold + 150)
        XCTAssertEqual(run.carriedParts, [WandPart(partType: .core, tier: 2, partId: "facet-core")])
        XCTAssertTrue(run.pickups.isEmpty)
        XCTAssertEqual(run.boss?.rewardPickupIds, [])
    }

    /// The level completes on the tick of the kill, so a reward dropped in the
    /// arena would stay behind.
    func testAKillFromTheExitBandGrantsTheRewardOnTheSameTick() throws {
        let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])
        var run = try makeFight(health: 1)
        run.character = FixtureCharacter(position: arena.bodyOrigin(column: 92, row: BossArena.wallThickness,
                                                                    bodyWidth: FixtureCharacter.width))
        let gold = run.runGold
        for tick in 0..<600 where !run.levelComplete {
            XCTAssertEqual(run.boss?.status, .engaged)
            XCTAssertEqual(run.runGold, gold)
            if tick.isMultiple(of: 20) { try run.castSpell(blueprint: blueprint, target: try bossCenter(run)) }
            run.testSetHealth(100)
            try run.advance(input: CharacterInput())
        }
        XCTAssertTrue(run.levelComplete)
        XCTAssertEqual(run.boss?.status, .defeated)
        XCTAssertEqual(run.runGold, gold + 150)
        XCTAssertEqual(run.carriedParts, [WandPart(partType: .core, tier: 2, partId: "facet-core")])
        XCTAssertTrue(run.pickups.isEmpty)
        XCTAssertEqual(run.boss?.rewardPickupIds, [])
    }

    func testTheRewardIsNeitherEvictedNorExpired() throws {
        var run = try makeFight(playerColumn: 10)
        let far = arena.bodyOrigin(column: 70, row: BossArena.mainFloorRow, bodyWidth: 1)
        for _ in 0..<CaveRun.maxLivePickups { run.testAppendPickup(.gold(amount: 1), at: far) }
        try defeatBoss(of: &run)
        let rewardIds = try XCTUnwrap(run.boss?.rewardPickupIds)
        XCTAssertEqual(rewardIds.count, CaveRun.bossRewardDrops.count)
        XCTAssertEqual(run.pickups.count, CaveRun.maxLivePickups)
        for _ in 0..<(2 * CaveRun.maxLivePickups) { run.testAppendPickup(.gold(amount: 1), at: far) }
        XCTAssertEqual(run.pickups.count, CaveRun.maxLivePickups)
        XCTAssertEqual(run.pickups.map(\.id).filter(rewardIds.contains), rewardIds)

        for _ in 0..<(PickupEntity.lifetimeTicks + 10) { try run.advance(input: CharacterInput()) }
        XCTAssertEqual(run.pickups.map(\.id), rewardIds, "ordinary pickups expire, the reward does not")
    }

    // MARK: - Hits

    func testEveryStartingSpellDefeatsTheBossWithRealCasts() throws {
        let castInterval = 20
        for spellId in WandFactory.startingSpellPool {
            let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById[spellId])
            var run = try makeFight()
            var ticks = 0
            while run.boss?.status == .engaged, ticks < 3600 {
                if ticks.isMultiple(of: castInterval) {
                    try run.castSpell(blueprint: blueprint, target: try bossCenter(run))
                }
                // The shots are under test, not the player's survival.
                run.testSetHealth(100)
                try run.advance(input: CharacterInput())
                ticks += 1
            }
            XCTAssertEqual(run.boss?.status, .defeated, "\(spellId) left \(run.boss?.health ?? -1)")
            writeEvidenceLine("boss-run \(spellId) one cast per \(castInterval) ticks: defeated after \(ticks) ticks")
        }
    }

    func testAShotFromTheFloorAndFromAJumpHitsTheBoss() throws {
        let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById["waterjet"])
        // Under the boss, and beside it with room for the whole jump.
        for (column, ticksInTheAir) in [(48, 0), (48, 3), (25, 0), (25, 12)] {
            var run = try makeFight(playerColumn: column)
            let floorRow = run.character.position.y
            for _ in 0..<ticksInTheAir {
                try run.advance(input: CharacterInput(jump: true))
            }
            XCTAssertEqual(run.character.position.y > floorRow, ticksInTheAir > 0, "column \(column)")
            try run.castSpell(blueprint: blueprint, target: try bossCenter(run))
            for _ in 0..<30 { try run.advance(input: CharacterInput()) }
            XCTAssertEqual(run.boss?.health, BossEncounter.maxHealth - BossEncounter.shotDamage,
                           "column \(column), \(ticksInTheAir) ticks into a jump")
        }
    }

    func testTerrainPaintedInTheArenaCanBeErasedAndTheBossHitAgain() throws {
        var run = try makeFight(playerColumn: 10)
        let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById["waterjet"])
        // A wall between the player and the boss, from the floor to the ceiling.
        let wall = (BossArena.mainFloorRow..<(BossArena.height - BossArena.wallThickness)).map {
            CellPosition(x: arena.originX + 30, y: arena.originY + $0)
        }
        func castAndWait() throws {
            try run.castSpell(blueprint: blueprint, target: try bossCenter(run))
            for _ in 0..<30 { try run.advance(input: CharacterInput()) }
        }
        for position in wall { try run.testEnqueueMaterial(.solid, at: position) }
        try run.advance(input: CharacterInput())
        try castAndWait()
        XCTAssertEqual(run.boss?.health, BossEncounter.maxHealth, "the wall stops the shot")

        for position in wall { try run.testEnqueueMaterial(.empty, at: position) }
        try run.advance(input: CharacterInput())
        XCTAssertTrue(wall.allSatisfy { run.simulation.materialForGameplay(at: $0) != .solid })
        try castAndWait()
        XCTAssertEqual(run.boss?.health, BossEncounter.maxHealth - BossEncounter.shotDamage)
    }

    func testABossDefeatedOnItsStrikeTickDoesNotStrike() throws {
        var run = try makeFight(health: 1, stage: .windup(.shardBurst), stageTicksRemaining: 1)
        run.testSetHealth(1)
        try defeatBoss(of: &run)
        XCTAssertEqual(run.outcome, .playing)
        XCTAssertEqual(run.pickups.count, CaveRun.bossRewardDrops.count)
    }

    func testAStrikeHurtsThePlayerAndEndsTheRun() throws {
        var run = try makeFight(health: 160, stage: .windup(.prismBeam), stageTicksRemaining: 1)
        run.testSetHealth(100)
        try run.advance(input: CharacterInput())
        XCTAssertEqual(run.healthThousandths, 84_000)

        run = try makeFight(health: 160, stage: .windup(.prismBeam), stageTicksRemaining: 1)
        run.testSetHealth(16)
        try run.advance(input: CharacterInput())
        XCTAssertNotEqual(run.outcome, .playing)
        XCTAssertFalse(run.exitIsOpen)
    }

    // MARK: - Indestructible walls

    func testBlastsAcidAndErasingLeaveTheClosedDoorAndPerimeter() throws {
        let bomb = try XCTUnwrap(RecipeRegistry.blueprintById["bomb"])
        let acid = try XCTUnwrap(RecipeRegistry.blueprintById["acid_spray"])
        for arena in Self.arenas {
            var run = try makeRun(arena: arena, playerColumn: 45)
            try run.advance(input: CharacterInput())
            XCTAssertEqual(run.boss?.status, .engaged)
            let outer = arena.outerRect
            let walls = arena.doorCells + (outer.minY...outer.maxY).flatMap { y in
                (outer.minX...outer.maxX).map { CellPosition(x: $0, y: y) }
            }.filter { arena.material(at: $0) == .sanctuaryWall }
            func cell(_ column: Int, _ row: Int) -> CellPosition {
                arena.bodyOrigin(column: column, row: row, bodyWidth: 1)
            }
            // The door from inside and outside, the back wall, the ceiling and the floor.
            let targets = [cell(1, 15), cell(3, 12), cell(-1, 16), cell(102, 20), cell(30, 54), cell(30, 1)]
            func solidOutside() -> Int {
                (0..<Self.worldHeight).reduce(0) { total, y in
                    total + (0..<Self.worldWidth).filter { x in
                        let position = CellPosition(x: x, y: y)
                        return !outer.contains(position) && run.simulation.materialForGameplay(at: position) == .solid
                    }.count
                }
            }
            func step(_ ticks: Int) throws {
                for _ in 0..<ticks {
                    run.testSetHealth(100)
                    try run.advance(input: CharacterInput())
                }
            }
            let solidBefore = solidOutside()
            for target in targets + [cell(-1, 6)] {
                XCTAssertTrue(try run.enqueuePaintedBlast(center: target, radius: BrushShape.maxRadius))
                try step(3)
            }
            XCTAssertLessThan(solidOutside(), solidBefore, "the blasts must be able to break ordinary rock")
            for target in targets {
                try run.castSpell(blueprint: bomb, target: target)
                try run.castSpell(blueprint: acid, target: target)
                try step(30)
            }
            var acidPainted = 0
            for target in targets {
                try run.enqueuePaintStroke(from: target, to: target, radius: 4, material: .acid)
                try step(1)
                acidPainted += (-5...5).reduce(0) { total, dy in
                    total + (-5...5).filter { dx in
                        run.simulation.materialForGameplay(
                            at: CellPosition(x: target.x + dx, y: target.y + dy)) == .acid
                    }.count
                }
                try step(60)
                try run.enqueuePaintStroke(from: target, to: target, radius: 4, material: .empty)
                try step(1)
            }
            XCTAssertGreaterThan(acidPainted, 0, "no acid ever reached the walls")
            for position in arena.doorCells {
                try run.testEnqueueMaterial(.empty, at: position)
            }
            try step(1)
            let changed = walls.filter { run.simulation.materialForGameplay(at: $0) != .sanctuaryWall }
            XCTAssertEqual(changed, [], "mirrored \(arena.mirrored)")
        }
    }

    // MARK: - Digest

    func testDigestCoversTheEncounter() throws {
        let run = try makeFight()
        var changed = run
        XCTAssertEqual(changed.sessionDigest, run.sessionDigest)
        setBoss(of: &changed, health: BossEncounter.maxHealth - 1)
        XCTAssertNotEqual(changed.sessionDigest, run.sessionDigest)
        changed = run
        changed.boss = nil
        XCTAssertNotEqual(changed.sessionDigest, run.sessionDigest)
    }

    // MARK: - Generated levels

    private func makeLevel(_ level: Int = CaveRun.bossLevel, seed: UInt64 = DailyWorld.seed, modifiers: RunModifiers = .none,
                           schedule: SimulationSchedule = .singleWorker) throws -> CaveRun {
        try CaveRun(seed: seed, level: level, modifiers: modifiers, schedule: schedule)
    }

    func testTheBossLevelHasAnOpenArenaWithoutCreatures() throws {
        for seed in DailyWorld.seeds {
            let run = try makeLevel(seed: seed)
            let boss = try XCTUnwrap(run.boss)
            XCTAssertEqual(boss, BossEncounter(arena: try XCTUnwrap(run.world.arena)))
            XCTAssertEqual(boss.status, .dormant)
            XCTAssertFalse(run.exitIsOpen)
            XCTAssertFalse(run.creatures.isEmpty)
            XCTAssertFalse(run.creatures.contains { creature in
                creature.bodyCells.contains(where: boss.arena.outerRect.contains)
            }, "seed \(seed)")
            XCTAssertTrue(try doorMaterials(run, boss.arena).allSatisfy { $0 == .empty }, "seed \(seed)")
        }
    }

    func testOtherLevelsAndPacifistRunsHaveNoBoss() throws {
        for run in [try makeLevel(7), try makeLevel(modifiers: .pacifist)] {
            XCTAssertNil(run.boss)
            XCTAssertNil(run.world.arena)
            XCTAssertTrue(run.exitIsOpen)
            XCTAssertEqual(run.exitBoundaryRow, run.exitBandY)
        }
    }

    func testHardcoreAndNoSanctuaryRunsStillHaveTheBoss() throws {
        for modifiers: RunModifiers in [.hardcore, .noSanctuary, [.hardcore, .noSanctuary]] {
            let run = try makeLevel(modifiers: modifiers)
            XCTAssertEqual(run.boss?.status, .dormant, "\(modifiers)")
            XCTAssertNotNil(run.world.arena, "\(modifiers)")
            XCTAssertFalse(run.exitIsOpen, "\(modifiers)")
        }
    }

    func testAPacifistRunReachesTheBossLevelThroughTheSanctuaryWithAnOpenExit() throws {
        var level = try makeLevel(CaveRun.bossLevel - 1, modifiers: .pacifist)
        XCTAssertTrue(level.requestLevelComplete())
        var sanctuary = try XCTUnwrap(level.nextLevel(unlockedSpellIds: []))
        let next = try XCTUnwrap(sanctuary.exitSanctuary())
        XCTAssertEqual(next.level, CaveRun.bossLevel)
        XCTAssertEqual(next.modifiers, .pacifist)
        XCTAssertNil(next.boss)
        XCTAssertTrue(next.exitIsOpen)
    }

    func testAPacifistRunWithoutSanctuaryReachesTheBossLevelWithAnOpenExit() throws {
        var level = try makeLevel(CaveRun.bossLevel - 1, modifiers: [.pacifist, .noSanctuary])
        XCTAssertTrue(level.requestLevelComplete())
        let next = try XCTUnwrap(level.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(next.level, CaveRun.bossLevel)
        XCTAssertEqual(next.modifiers, [.pacifist, .noSanctuary])
        XCTAssertNil(next.boss)
        XCTAssertTrue(next.exitIsOpen)
    }

    func testAFullRosterStillGetsSummonedCreatures() throws {
        var run = try makeLevel()
        XCTAssertTrue(run.placeCharacterInBossArena())
        try run.advance(input: CharacterInput())
        XCTAssertEqual(run.boss?.status, .engaged)
        XCTAssertEqual(run.maxAliveCreatures, 25)
        let ceiling = try XCTUnwrap(run.boss).arena.bodyOrigin(column: 40, row: 45, bodyWidth: 3)
        while run.creatures.filter(\.alive).count < run.maxAliveCreatures {
            XCTAssertNotNil(run.addCreature(kind: .bounder, at: ceiling))
        }
        try summon(in: &run)
        XCTAssertEqual(run.boss?.addIds.count, 2)
    }

    func testANewRunStartsAFreshEncounter() throws {
        var run = try makeLevel()
        let fresh = run.boss
        run.placeCharacterInBossArena()
        try run.advance(input: CharacterInput())
        setBoss(of: &run, health: 160, stage: .windup(.prismBeam), stageTicksRemaining: 1)
        run.testSetHealth(1)
        try run.advance(input: CharacterInput())
        XCTAssertNotEqual(run.outcome, .playing)
        XCTAssertNotEqual(run.boss, fresh)
        XCTAssertEqual(try makeLevel().boss, fresh)
    }

    func testFightIsTheSameForEveryWorkerCount() throws {
        let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])
        var expected: [UInt64] = []
        for workers in phasedReplayWorkerCounts {
            var run = try makeLevel(schedule: .phased(workers: workers))
            XCTAssertTrue(run.placeCharacterInBossArena())
            var digests: [UInt64] = []
            var mostAdds = 0
            for tick in 0..<600 {
                if tick == 1 {
                    // The summon comes next, before these hits reach phase 3 and restart the pattern.
                    setBoss(of: &run, health: 130, patternIndex: 2)
                }
                if tick > 0, tick.isMultiple(of: 16) {
                    try run.castSpell(blueprint: blueprint, target: try bossCenter(run))
                }
                run.testSetHealth(100)
                try run.advance(input: CharacterInput(horizontal: tick / 60 % 2 == 0 ? 1 : -1,
                                                      jump: tick.isMultiple(of: 45)))
                mostAdds = max(mostAdds, run.boss?.addIds.count ?? 0)
                digests.append(run.sessionDigest)
            }
            XCTAssertGreaterThan(mostAdds, 0, "workers \(workers)")
            XCTAssertEqual(run.boss?.status, .defeated, "workers \(workers) left \(run.boss?.health ?? -1)")
            if expected.isEmpty { expected = digests }
            XCTAssertNil(zip(expected, digests).enumerated().first { $0.element.0 != $0.element.1 }?.offset,
                         "workers \(workers) differ from \(phasedReplayWorkerCounts[0]) at this tick")
        }
    }

    // MARK: - Placement failure

    func testFailedPlacementThrows() throws {
        XCTAssertThrowsError(try CaveRun(seed: DailyWorld.seed, width: 1024, height: 512, level: CaveRun.bossLevel, biomeConfig: nil,
                                         modifiers: .none, progressCallback: nil, schedule: .singleWorker,
                                         forcesArenaPlacementFailure: true)) {
            XCTAssertEqual($0 as? SimulationError, .bossArenaPlacementFailed)
        }
    }

    func testFailedPlacementLeavesTheRunUnchangedOnBothTransitions() throws {
        // `nextLevel` goes straight to level 8 without sanctuaries.
        var direct = try makeLevel(7, modifiers: .noSanctuary)
        XCTAssertTrue(direct.requestLevelComplete())
        try checkFailedTransition(from: &direct) { $0.nextLevel(unlockedSpellIds: []) }

        var level = try makeLevel(7)
        XCTAssertTrue(level.requestLevelComplete())
        var sanctuary = try XCTUnwrap(level.nextLevel(unlockedSpellIds: []))
        try checkFailedTransition(from: &sanctuary) { $0.exitSanctuary() }
    }

    private func checkFailedTransition(from run: inout CaveRun, _ transition: (inout CaveRun) -> CaveRun?) throws {
        let digest = run.sessionDigest
        let levelComplete = run.levelComplete
        run.forcesArenaPlacementFailureForTesting = true
        XCTAssertNil(transition(&run))
        XCTAssertEqual(run.sessionDigest, digest)
        XCTAssertEqual(run.levelComplete, levelComplete)

        run.forcesArenaPlacementFailureForTesting = false
        let next = try XCTUnwrap(transition(&run))
        XCTAssertEqual(next.level, CaveRun.bossLevel)
        XCTAssertEqual(next.boss?.status, .dormant)
    }
}
