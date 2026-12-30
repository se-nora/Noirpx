/// Persistence of the boss encounter: the optional boss block of a run save
/// (header flag bit 5).
import GamePresentation
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class BossSaveTests: XCTestCase {
    private let codec = SaveCodec()

    // MARK: - Runs

    private func saveState(of run: CaveRun) throws -> RunSaveState {
        let wandRuntimes = run.wands.indices.map { index in
            WandController(wand: run.wands[index], manaPool: ManaPool(),
                           seed: run.seed, wandIndex: index).saveRuntimeState()
        }
        return try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntimes))
    }

    /// Saves to bytes and restores.
    private func reload(_ run: CaveRun) throws -> CaveRun {
        try CaveRun.restore(from: codec.decodeRun(codec.encodeRun(saveState(of: run))))
    }

    private func makeLevel(_ level: Int = CaveRun.bossLevel) throws -> CaveRun {
        try CaveRun(seed: DailyWorld.seed, level: level)
    }

    private func arena(of run: CaveRun) throws -> BossArena {
        try XCTUnwrap(run.boss).arena
    }

    private func standOnMainFloor(_ run: inout CaveRun, column: Int) throws {
        let origin = try arena(of: run).bodyOrigin(column: column, row: BossArena.mainFloorRow,
                                                   bodyWidth: FixtureCharacter.width)
        run.character = FixtureCharacter(position: origin)
    }

    /// A tick the player survives.
    private func step(_ run: inout CaveRun) throws {
        run.testSetHealth(100)
        try run.advance(input: CharacterInput())
    }

    private func setBoss(of run: inout CaveRun, health: Int, stage: BossEncounter.Stage, stageTicksRemaining: Int,
                         patternIndex: Int) throws {
        let boss = try XCTUnwrap(run.boss)
        run.boss = BossEncounter(arena: boss.arena, status: .engaged, health: health, position: boss.position,
                                 stage: stage, stageTicksRemaining: stageTicksRemaining, patternIndex: patternIndex,
                                 target: stage == .recover ? nil : run.character.position,
                                 hitFlashTicksRemaining: 0, addIds: boss.addIds, rewardPickupIds: [])
    }

    /// Hits the boss with a player shot between ticks and runs the encounter alone.
    private func hitBoss(of run: inout CaveRun, damageBonus: Int) throws {
        let boss = try XCTUnwrap(run.boss)
        run.testInjectDamage(projectilePaths: [(projectileId: 9_999, cells: [boss.position], damageType: .physical,
                                                damageBonus: damageBonus, owner: .player)], explosions: [])
        run.advanceBoss()
        run.testInjectDamage(projectilePaths: [], explosions: [])
    }

    private func defeatBoss(of run: inout CaveRun) throws {
        try hitBoss(of: &run, damageBonus: BossEncounter.maxHealth)
        XCTAssertEqual(run.boss?.status, .defeated)
    }

    /// A phase 2 fight on the boss level with two adds, the beam winding up and
    /// the boss flashing from a hit.
    private func makeMidWindup() throws -> CaveRun {
        var run = try makeLevel()
        XCTAssertTrue(run.placeCharacterInBossArena())
        try step(&run)
        try setBoss(of: &run, health: 160, stage: .windup(.summon), stageTicksRemaining: 1, patternIndex: 2)
        try step(&run)
        for _ in 0..<60 where run.boss?.stage != .windup(.prismBeam) { try step(&run) }
        try hitBoss(of: &run, damageBonus: 0)
        let boss = try XCTUnwrap(run.boss)
        XCTAssertEqual(boss.stage, .windup(.prismBeam))
        XCTAssertEqual(boss.addIds.count, 2)
        XCTAssertNotNil(boss.target)
        XCTAssertGreaterThan(boss.hitFlashTicksRemaining, 0)
        return run
    }

    /// The boss dead, the player away from its reward.
    private func makeDefeated() throws -> CaveRun {
        var run = try makeMidWindup()
        try defeatBoss(of: &run)
        try step(&run)
        XCTAssertEqual(run.boss?.rewardPickupIds.count, CaveRun.bossRewardDrops.count)
        return run
    }

    private func assertRestoresTwiceAlike(_ run: CaveRun, ticks: Int, line: UInt = #line) throws {
        var original = run
        var first = try reload(run)
        var second = try reload(run)
        XCTAssertEqual(first.boss, run.boss, line: line)
        XCTAssertEqual(first.sessionDigest, run.sessionDigest, line: line)
        for tick in 0..<ticks {
            try step(&original)
            try step(&first)
            try step(&second)
            XCTAssertEqual(first.sessionDigest, second.sessionDigest, "tick \(tick)", line: line)
            XCTAssertEqual(first.boss, original.boss, "tick \(tick)", line: line)
        }
    }

    // MARK: - Block bytes

    private func le(_ value: Int, bytes count: Int) -> [UInt8] {
        (0..<count).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
    }

    private func cell(_ position: CellPosition) -> [UInt8] {
        le(position.x, bytes: 4) + le(position.y, bytes: 4)
    }

    /// The documented block layout, written without the encoder's validation.
    private func block(_ boss: BossSaveState) -> [UInt8] {
        let stage: [UInt8]
        switch boss.stage {
        case .recover: stage = [0]
        case .windup(let kind): stage = [1, kind.rawValue]
        case .strike(let kind): stage = [2, kind.rawValue]
        }
        var bytes = le(boss.arena.originX, bytes: 4) + le(boss.arena.originY, bytes: 4)
        bytes += [boss.arena.mirrored ? 1 : 0, boss.status.rawValue] + le(boss.health, bytes: 2)
        bytes += cell(boss.position) + stage + le(boss.stageTicksRemaining, bytes: 1) + le(boss.patternIndex, bytes: 1)
        bytes += boss.target.map { [1] + cell($0) } ?? [0]
        bytes += le(boss.hitFlashTicksRemaining, bytes: 1)
        for ids in [boss.addIds, boss.rewardPickupIds] {
            bytes += le(ids.count, bytes: 1) + ids.flatMap { le(Int($0), bytes: 8) }
        }
        return bytes
    }

    private func flagsWord(_ bytes: [UInt8]) -> UInt16 {
        UInt16(bytes[6]) | (UInt16(bytes[7]) << 8)
    }

    /// `base` with `block` appended to its content and `flags` in the header,
    /// sealed again.
    private func flagged(_ base: [UInt8], block: [UInt8], flags: UInt16) -> [UInt8] {
        editingRunContent(base) { bytes in
            bytes += block
            bytes.replaceSubrange(6..<8, with: le(Int(flags), bytes: 2))
        }
    }

    /// The save without its boss block, and the flags a boss block needs on top.
    private func base(of state: RunSaveState) throws -> (bytes: [UInt8], flags: UInt16) {
        let bytes = try codec.encodeRun(withModifiedState(state, clearBoss: true))
        XCTAssertEqual(flagsWord(bytes) & SaveCodec.bossEncounterBlockFlag, 0)
        return (bytes, flagsWord(bytes) | SaveCodec.bossEncounterBlockFlag)
    }

    /// `state` with no creature relations, or with the first creature provoked.
    private func state(_ state: RunSaveState, withRelations: Bool) throws -> RunSaveState {
        var creatures = state.creatures
        for index in creatures.indices {
            creatures[index].packId = nil
            creatures[index].provoked = withRelations && index == 0
            creatures[index].lockedTargetId = nil
        }
        XCTAssertFalse(creatures.isEmpty)
        return withModifiedState(state, creatures: creatures)
    }

    private func assertThrows(_ expected: SaveError, line: UInt = #line, _ body: () throws -> Void) {
        XCTAssertThrowsError(try body(), line: line) { XCTAssertEqual($0 as? SaveError, expected, line: line) }
    }

    // MARK: - D2: save and load

    func testWandPartsBlockFollowsTheBossBlock() throws {
        let fight = try saveState(of: makeMidWindup())
        let carried = WandPart(partType: .grip, tier: 1, partId: "grip").saveState
        let state = withModifiedState(fight, carriedParts: [carried])
        let bossOnly = try codec.encodeRun(fight)
        let bytes = try codec.encodeRun(state)

        XCTAssertEqual(flagsWord(bytes), flagsWord(bossOnly) | SaveCodec.wandPartsBlockFlag)
        let bossBlock = block(try XCTUnwrap(fight.boss))
        let beforeParts = runContent(bytes).dropLast(bytes.count - bossOnly.count)
        XCTAssertEqual(Array(beforeParts.suffix(bossBlock.count)), bossBlock)
        XCTAssertEqual(try codec.decodeRun(bytes), state)
    }

    func testMidFightSaveRestoresTheBossTwiceAlike() throws {
        try assertRestoresTwiceAlike(try makeMidWindup(), ticks: 180)
    }

    func testDormantSaveRestoresTheBoss() throws {
        var run = try makeLevel()
        for _ in 0..<5 { try step(&run) }
        XCTAssertEqual(run.boss?.status, .dormant)
        try assertRestoresTwiceAlike(run, ticks: 5)
    }

    func testDefeatedSaveKeepsTheUncollectedRewardAndDropsItOnce() throws {
        let defeated = try makeDefeated()
        try assertRestoresTwiceAlike(defeated, ticks: 60)

        var run = try reload(defeated)
        XCTAssertTrue(run.exitIsOpen)
        // The level's creatures may leave loot of their own.
        func rewards(_ run: CaveRun) -> [LootDrop] {
            run.pickups.map(\.drop).filter { CaveRun.bossRewardDrops.contains($0) }
        }
        XCTAssertEqual(rewards(run), CaveRun.bossRewardDrops)
        for _ in 0..<60 { try step(&run) }
        XCTAssertEqual(rewards(run), CaveRun.bossRewardDrops, "a restored defeat drops nothing more")

        let gold = run.runGold
        try standOnMainFloor(&run, column: 50)
        try step(&run)
        XCTAssertEqual(run.runGold, gold + 150)
        XCTAssertEqual(run.carriedParts, [WandPart(partType: .core, tier: 2, partId: "facet-core")])
        XCTAssertEqual(run.boss?.rewardPickupIds, [])

        var collected = try reload(run)
        for _ in 0..<30 { try step(&collected) }
        XCTAssertEqual(collected.runGold, gold + 150)
        XCTAssertEqual(rewards(collected), [])
        XCTAssertEqual(collected.boss?.status, .defeated)
    }

    func testSavesAfterDismissedCreaturesRestore() throws {
        var run = try makeLevel()
        XCTAssertTrue(run.placeCharacterInBossArena())
        let arena = try arena(of: run)
        let doorway = arena.bodyOrigin(column: 0, row: BossArena.mainFloorRow, bodyWidth: 3)
        let leader = try XCTUnwrap(run.addCreature(kind: .bounder, at: doorway))
        XCTAssertTrue(run.makePackLeader(creatureId: leader))
        let inside = arena.bodyOrigin(column: 60, row: BossArena.mainFloorRow, bodyWidth: 4)
        let follower = try XCTUnwrap(run.addCreature(kind: .crawler, at: inside, packId: leader))
        try step(&run)
        XCTAssertEqual(run.boss?.status, .engaged)
        XCTAssertFalse(run.creatures.contains { $0.id == leader })
        XCTAssertEqual(try reload(run).sessionDigest, run.sessionDigest)

        try setBoss(of: &run, health: 160, stage: .windup(.summon), stageTicksRemaining: 1, patternIndex: 2)
        try step(&run)
        let add = try XCTUnwrap(run.boss?.addIds.first)
        let followerIndex = try XCTUnwrap(run.creatures.firstIndex { $0.id == follower })
        run.testMutateCreature(at: followerIndex) { $0.lockedTargetId = add }
        XCTAssertEqual(try reload(run).sessionDigest, run.sessionDigest)

        try defeatBoss(of: &run)
        XCTAssertFalse(run.creatures.contains { $0.id == add })
        XCTAssertEqual(try reload(run).sessionDigest, run.sessionDigest)
    }

    // MARK: - D3: saves without a boss

    func testABossLevelSavedWithoutTheBlockLoadsWithoutABoss() throws {
        var run = try makeLevel()
        try step(&run)
        let bytes = try codec.encodeRun(withModifiedState(saveState(of: run), clearBoss: true))
        XCTAssertEqual(flagsWord(bytes) & SaveCodec.bossEncounterBlockFlag, 0)
        var restored = try CaveRun.restore(from: codec.decodeRun(bytes))
        XCTAssertNil(restored.boss)
        XCTAssertNil(restored.world.arena)
        XCTAssertTrue(restored.exitIsOpen)
        XCTAssertEqual(restored.exitBoundaryRow, restored.exitBandY)
        for _ in 0..<5 { try step(&restored) }
        XCTAssertNil(restored.boss)
    }

    func testOtherLevelsStayUnflagged() throws {
        var run = try makeLevel(7)
        try step(&run)
        let state = try saveState(of: run)
        XCTAssertNil(state.boss)
        XCTAssertEqual(flagsWord(try codec.encodeRun(state)) & SaveCodec.bossEncounterBlockFlag, 0)
    }

    // MARK: - Layout

    func testTheBlockEndsThePayloadWithAndWithoutRelations() throws {
        XCTAssertEqual(SaveCodec.bossEncounterBlockFlag, 0x0020)
        for run in [try makeMidWindup(), try makeDefeated()] {
            let saved = try saveState(of: run)
            for withRelations in [false, true] {
                let state = try self.state(saved, withRelations: withRelations)
                let boss = try XCTUnwrap(state.boss)
                let (base, flags) = try self.base(of: state)
                XCTAssertEqual(flags & SaveCodec.creatureRelationsBlockFlag != 0, withRelations)
                let bytes = try codec.encodeRun(state)
                XCTAssertEqual(bytes, flagged(base, block: block(boss), flags: flags))
                XCTAssertEqual(try codec.decodeRun(bytes), state)

                assertThrows(.payloadSizeMismatch(declaredBytes: bytes.count + 1, actualBytes: bytes.count)) {
                    _ = try codec.decodeRun(flagged(base, block: block(boss) + [0], flags: flags))
                }
            }
        }
    }

    func testATruncatedBlockIsRejected() throws {
        let state = try saveState(of: makeMidWindup())
        let (base, flags) = try self.base(of: state)
        let whole = block(try XCTUnwrap(state.boss))
        for count in whole.indices {
            XCTAssertThrowsError(try codec.decodeRun(flagged(base, block: Array(whole.prefix(count)), flags: flags)),
                                 "\(count) bytes") {
                guard case .truncatedInput = $0 as? SaveError else { return XCTFail("\(count) bytes: \($0)") }
            }
        }
    }

    // MARK: - Refusals

    /// `boss` with some values replaced.
    private func changed(_ boss: BossSaveState, arena: BossArena? = nil, status: BossEncounter.Status? = nil,
                         health: Int? = nil, position: CellPosition? = nil, stage: BossEncounter.Stage? = nil,
                         ticks: Int? = nil, patternIndex: Int? = nil, target: CellPosition?? = .none,
                         flash: Int? = nil, addIds: [UInt64]? = nil, rewardIds: [UInt64]? = nil) -> BossSaveState {
        BossSaveState(arena: arena ?? boss.arena, status: status ?? boss.status, health: health ?? boss.health,
                      position: position ?? boss.position, stage: stage ?? boss.stage,
                      stageTicksRemaining: ticks ?? boss.stageTicksRemaining,
                      patternIndex: patternIndex ?? boss.patternIndex, target: target ?? boss.target,
                      hitFlashTicksRemaining: flash ?? boss.hitFlashTicksRemaining,
                      addIds: addIds ?? boss.addIds, rewardPickupIds: rewardIds ?? boss.rewardPickupIds)
    }

    /// Encode, decode and restore all refuse every boss in `cases` for its field.
    private func assertRefused(_ state: RunSaveState, _ cases: [(boss: BossSaveState, field: SaveField)]) throws {
        let (base, flags) = try self.base(of: state)
        XCTAssertNoThrow(try CaveRun.restore(from: state))
        for (index, (boss, field)) in cases.enumerated() {
            let corrupt = withModifiedState(state, boss: boss)
            let error = SaveError.invalidGameplayField(field)
            XCTAssertThrowsError(try codec.encodeRun(corrupt), "encode case \(index)") {
                XCTAssertEqual($0 as? SaveError, error, "encode case \(index)")
            }
            XCTAssertThrowsError(try CaveRun.restore(from: corrupt), "restore case \(index)") {
                XCTAssertEqual($0 as? SaveError, error, "restore case \(index)")
            }
            XCTAssertThrowsError(try codec.decodeRun(flagged(base, block: block(boss), flags: flags)),
                                 "decode case \(index)") {
                XCTAssertEqual($0 as? SaveError, error, "decode case \(index)")
            }
        }
    }

    private func moved(_ arena: BossArena, x: Int = 0, y: Int = 0) -> BossArena {
        BossArena(originX: arena.originX + x, originY: arena.originY + y, mirrored: arena.mirrored)
    }

    private func moved(_ cell: CellPosition, x: Int = 0, y: Int = 0) -> CellPosition {
        CellPosition(x: cell.x + x, y: cell.y + y)
    }

    func testEveryCorruptFieldOfAFightIsRefused() throws {
        let state = try saveState(of: makeMidWindup())
        let boss = try XCTUnwrap(state.boss)
        let adds = boss.addIds
        let missing = state.nextCreatureId
        let strangers = state.creatures.map(\.id).filter { !adds.contains($0) }.sorted()
        let interior = boss.arena.interiorRect
        try assertRefused(state, [
            (changed(boss, arena: moved(boss.arena, y: 1)), .bossArena),
            (changed(boss, arena: moved(boss.arena, x: -state.worldWidth)), .bossArena),
            (changed(boss, health: 0), .bossHealth),
            (changed(boss, health: BossEncounter.maxHealth + 1), .bossHealth),
            (changed(boss, status: .dormant), .bossHealth),
            (changed(boss, status: .defeated), .bossHealth),
            (changed(boss, position: moved(boss.position, y: 1)), .bossPosition),
            (changed(boss, position: CellPosition(x: interior.minX - 1, y: boss.position.y)), .bossPosition),
            (changed(boss, position: CellPosition(x: interior.maxX - BossArena.bossBodyWidth + 2, y: boss.position.y)),
             .bossPosition),
            (changed(boss, patternIndex: 3), .bossPatternIndex),
            (changed(boss, stage: .windup(.shardBurst)), .bossStage),
            (changed(boss, stage: .strike(.floorEruption), ticks: 1), .bossStage),
            (changed(boss, stage: .strike(.summon), ticks: 1, patternIndex: 2), .bossStage),
            (changed(boss, ticks: 0), .bossStageTicks),
            (changed(boss, ticks: BossEncounter.AttackKind.prismBeam.windupTicks + 1), .bossStageTicks),
            (changed(boss, stage: .strike(.prismBeam), ticks: BossEncounter.AttackKind.prismBeam.strikeTicks + 1),
             .bossStageTicks),
            (changed(boss, stage: .recover, ticks: 61, target: .some(nil)), .bossStageTicks),
            (changed(boss, target: .some(nil)), .bossTarget),
            (changed(boss, stage: .recover), .bossTarget),
            (changed(boss, target: CellPosition(x: state.worldExtentsMaxX + 1, y: 0)), .bossTarget),
            (changed(boss, flash: Creature.hitFlashDurationTicks + 1), .bossHitFlash),
            (changed(boss, addIds: adds.reversed()), .bossAddIds),
            (changed(boss, addIds: [adds[0], adds[0]]), .bossAddIds),
            (changed(boss, addIds: [adds[0], missing]), .bossAddIds),
            (changed(boss, rewardIds: [1]), .bossRewardIds)
        ])

        // Too many ids: a decoder stops at the count.
        let crowd = changed(boss, addIds: Array((strangers + adds).sorted().prefix(4)))
        assertThrows(.invalidGameplayField(.bossAddIds)) {
            _ = try codec.encodeRun(withModifiedState(state, boss: crowd))
        }
        let (base, flags) = try self.base(of: state)
        assertThrows(.oversizedCount(field: .bossAdds, declared: 4, limit: 3)) {
            _ = try codec.decodeRun(flagged(base, block: block(crowd), flags: flags))
        }
    }

    func testEveryCorruptFieldOfADefeatedBossIsRefused() throws {
        let state = try saveState(of: makeDefeated())
        let boss = try XCTUnwrap(state.boss)
        let rewards = boss.rewardPickupIds
        let creature = try XCTUnwrap(state.creatures.first).id
        try assertRefused(state, [
            (changed(boss, health: 1), .bossHealth),
            (changed(boss, patternIndex: 1), .bossPatternIndex),
            (changed(boss, stage: .windup(.floorEruption), ticks: 1, target: boss.position), .bossStage),
            (changed(boss, ticks: 1), .bossStageTicks),
            (changed(boss, target: boss.position), .bossTarget),
            (changed(boss, flash: 1), .bossHitFlash),
            (changed(boss, addIds: [creature]), .bossAddIds),
            (changed(boss, rewardIds: rewards.reversed()), .bossRewardIds),
            (changed(boss, rewardIds: [state.nextPickupId]), .bossRewardIds)
        ])
        let (base, flags) = try self.base(of: state)
        let crowd = changed(boss, rewardIds: [1, 2, 3])
        assertThrows(.oversizedCount(field: .bossRewards, declared: 3, limit: 2)) {
            _ = try codec.decodeRun(flagged(base, block: block(crowd), flags: flags))
        }
    }

    func testADormantBossMustBeUntouched() throws {
        var run = try makeLevel()
        try step(&run)
        let state = try saveState(of: run)
        let boss = try XCTUnwrap(state.boss)
        try assertRefused(state, [
            (changed(boss, health: BossEncounter.maxHealth - 1), .bossHealth),
            (changed(boss, position: moved(boss.position, x: 1)), .bossPosition),
            (changed(boss, ticks: 59), .bossStageTicks),
            (changed(boss, flash: 1), .bossHitFlash)
        ])
    }

    func testUnknownCodesAreRefused() throws {
        let state = try saveState(of: makeMidWindup())
        let (base, flags) = try self.base(of: state)
        let good = block(try XCTUnwrap(state.boss))
        // Offsets in the block of a boss winding up.
        for (offset, value, field) in [(8, 2, SaveField.bossArena), (9, 3, .bossStatus), (20, 3, .bossStage),
                                       (21, 4, .bossStage), (24, 2, .bossTarget)] {
            var bytes = good
            bytes[offset] = UInt8(value)
            XCTAssertThrowsError(try codec.decodeRun(flagged(base, block: bytes, flags: flags)), "offset \(offset)") {
                XCTAssertEqual($0 as? SaveError, .invalidGameplayField(field), "offset \(offset)")
            }
        }
    }

    func testABossNeedsABossLevel() throws {
        let boss = try XCTUnwrap(makeLevel().boss)
        var run = try makeLevel(7)
        try step(&run)
        try assertRefused(saveState(of: run), [(BossSaveState(boss), .bossArena)])

        let state = try saveState(of: makeMidWindup())
        assertThrows(.invalidGameplayField(.bossArena)) {
            _ = try codec.encodeRun(withModifiedState(state, modifiers: .pacifist))
        }
    }

    func testABossInTheSanctuaryIsRefused() throws {
        let state = try saveState(of: makeMidWindup())
        let both = withModifiedState(state, sanctuary: SanctuarySaveState(
            level: state.level + 1, enteredAtTick: state.tick, generationSeed: state.seed,
            offers: [SanctuaryOfferSaveState(price: 25, payload: .spell(blueprintId: "firebolt"))],
            perkChoice: SanctuaryPerkChoice(offers: [.fireImmunity, .maxHealth, .goldMagnet], taken: nil)))
        assertThrows(.invalidGameplayField(.bossSanctuary)) { _ = try codec.encodeRun(both) }
        assertThrows(.invalidGameplayField(.bossSanctuary)) { _ = try CaveRun.restore(from: both) }

        let sanctuaryFlags = SaveCodec.sanctuaryBlockFlag | SaveCodec.sanctuaryPerkChoiceFlag
            | SaveCodec.sanctuaryOfferListFlag
        let bytes = try codec.encodeRun(withModifiedState(both, clearBoss: true))
        for relations in [0, SaveCodec.creatureRelationsBlockFlag] {
            let flags = sanctuaryFlags | SaveCodec.bossEncounterBlockFlag | relations
            assertThrows(.unsupportedFlags(flags)) {
                _ = try codec.decodeRun(flagged(bytes, block: [], flags: flags))
            }
        }
    }

    func testAFightWithAnOpenDoorCellIsRefused() throws {
        for (sealedCells, isValid) in [(57, true), (56, false)] {
            var run = try makeLevel()
            try step(&run)
            run.simulation.sealCells(Array(try arena(of: run).doorCells.prefix(sealedCells)), with: .sanctuaryWall)
            try setBoss(of: &run, health: 200, stage: .recover, stageTicksRemaining: 30, patternIndex: 0)
            let state = try codec.decodeRun(codec.encodeRun(saveState(of: run)))
            if isValid {
                XCTAssertEqual(try CaveRun.restore(from: state).boss, run.boss)
            } else {
                assertThrows(.invalidGameplayField(.bossDoor)) { _ = try CaveRun.restore(from: state) }
            }
        }
    }
}
