/// Persistence of creature relation state (pack id, provoked, locked target):
/// the optional creature-relations block of the run save (header flag bit 3).
import GamePresentation
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class CreatureRelationsSaveTests: XCTestCase {
    private let codec = SaveCodec()

    // MARK: - Helpers

    /// FNV-1a 64-bit over the bytes.
    private func fnv1a64(_ bytes: [UInt8]) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in bytes {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    private func saveState(of run: CaveRun) throws -> RunSaveState {
        let wandRuntimes = run.wands.indices.map { index in
            WandController(wand: run.wands[index], manaPool: ManaPool(),
                           seed: run.seed, wandIndex: index).saveRuntimeState()
        }
        return try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntimes))
    }

    private func walk(_ run: inout CaveRun, ticks: Int) throws {
        for tick in 0..<ticks {
            try run.advance(horizontal: (tick / 20) % 2 == 0 ? 1 : -1, jump: tick % 30 == 0)
        }
    }

    private func isAlive(_ creature: Creature) -> Bool {
        creature.state != .dead && creature.health > 0
    }

    /// The day's world after a short walk, with a crawler, a pack member, a broodmite
    /// and a skitter next to the character. The skitter is provoked, the
    /// member follows the crawler, and the crawler holds a lock on the
    /// broodmite. Returns the run and the four ids in that order.
    private func makeFightRun() throws -> (run: CaveRun, ids: [UInt64]) {
        var run = try CaveRun(seed: DailyWorld.seed, width: 512, height: 256, level: 1)
        try walk(&run, ticks: 120)
        let origin = run.character.position
        func add(_ kind: Creature.Kind, dx: Int, packId: UInt64? = nil) throws -> UInt64 {
            try XCTUnwrap(run.addCreature(kind: kind, at: CellPosition(x: origin.x + dx, y: origin.y),
                                          direction: -1, packId: packId))
        }
        let crawler = try add(.crawler, dx: 8)
        let member = try add(.crawler, dx: 11, packId: crawler)
        let broodmite = try add(.broodmite, dx: 14)
        let skitter = try add(.skitter, dx: 17)
        let crawlerIndex = try XCTUnwrap(run.creatures.firstIndex { $0.id == crawler })
        let skitterIndex = try XCTUnwrap(run.creatures.firstIndex { $0.id == skitter })
        run.testMutateCreature(at: crawlerIndex) { $0.lockedTargetId = broodmite }
        run.testMutateCreature(at: skitterIndex) { $0.provoked = true }
        return (run, [crawler, member, broodmite, skitter])
    }

    private func relationFields(_ creatures: [Creature]) -> [[UInt64?]] {
        creatures.map { [$0.packId, $0.provoked ? 1 : 0, $0.lockedTargetId] }
    }

    /// A state with several living creatures and no relation state, the base
    /// the hand-built blocks attach to, with the ids of three living ones.
    private func makePlainState() throws -> (state: RunSaveState, ids: [UInt64]) {
        var run = try CaveRun(seed: DailyWorld.seed, width: 512, height: 256, level: 1)
        try walk(&run, ticks: 120)
        let origin = run.character.position
        for (kind, dx) in [(Creature.Kind.crawler, 8), (.broodmite, 12), (.skitter, 16)] {
            XCTAssertNotNil(run.addCreature(kind: kind, at: CellPosition(x: origin.x + dx, y: origin.y)))
        }
        run.clearCreatureRelations()
        let state = try saveState(of: run)
        let ids = state.creatures.filter { $0.state != .dead && $0.health > 0 }.map(\.id)
        XCTAssertGreaterThanOrEqual(ids.count, 3)
        XCTAssertEqual(ids, ids.sorted())
        return (state, Array(ids.suffix(3)))
    }

    private func offeredWand() -> WandSaveState {
        WandSaveState(
            capacity: 3, activeSlotIndex: 0, castDelayTicks: 4, rechargeTimeTicks: 20, manaMax: 100,
            manaRegenPerTick: 1, spreadDegrees: 0,
            slots: [SpellSaveState(blueprintId: "firebolt", cooldownRemaining: 0, modifierApplied: false), nil, nil]
        )
    }

    /// A sanctuary block with an offer of every kind, so the relations block
    /// follows a typed offer list.
    private func sanctuaryBlock(for state: RunSaveState) -> SanctuarySaveState {
        SanctuarySaveState(
            level: state.level + 1,
            enteredAtTick: state.tick,
            generationSeed: state.seed,
            offers: [
                SanctuaryOfferSaveState(price: 25, payload: .spell(blueprintId: "firebolt")),
                SanctuaryOfferSaveState(price: 40, payload: .spell(blueprintId: "waterjet")),
                SanctuaryOfferSaveState(price: 90, payload: .spell(blueprintId: "ice_shard")),
                SanctuaryOfferSaveState(price: 70, payload: .wand(ordinal: 0, wand: offeredWand())),
                SanctuaryOfferSaveState(price: 40,
                                        payload: .flaskFill(ordinal: 0, fill: FlaskFill(material: .water, cells: 8))),
                SanctuaryOfferSaveState(price: 150, payload: .perk(.quickHands))
            ],
            perkChoice: SanctuaryPerkChoice(offers: [.fireImmunity, .maxHealth, .goldMagnet], taken: nil)
        )
    }

    private func flagsWord(_ bytes: [UInt8]) -> UInt16 {
        UInt16(bytes[6]) | (UInt16(bytes[7]) << 8)
    }

    private func rulesWord(_ bytes: [UInt8]) -> UInt16 {
        UInt16(bytes[8]) | (UInt16(bytes[9]) << 8)
    }

    private func setU16(_ value: UInt16, in bytes: inout [UInt8], at offset: Int) {
        bytes[offset] = UInt8(truncatingIfNeeded: value)
        bytes[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
    }

    private func le(_ value: UInt64, bytes count: Int) -> [UInt8] {
        (0..<count).map { UInt8(truncatingIfNeeded: value >> (8 * UInt64($0))) }
    }

    private func present(_ value: UInt64) -> [UInt8] {
        [1] + le(value, bytes: 8)
    }

    private func entry(_ id: UInt64, pack: [UInt8] = [0], provoked: UInt8 = 0, lock: [UInt8] = [0]) -> [UInt8] {
        le(id, bytes: 8) + pack + [provoked] + lock
    }

    private func block(count: Int, entries: [[UInt8]]) -> [UInt8] {
        le(UInt64(count), bytes: 4) + entries.flatMap { $0 }
    }

    private func block(_ entries: [[UInt8]]) -> [UInt8] {
        block(count: entries.count, entries: entries)
    }

    /// `base` with `block` appended to its content and the given header flags,
    /// sealed again.
    private func flagged(_ base: [UInt8], block: [UInt8],
                         flags: UInt16 = SaveCodec.creatureRelationsBlockFlag) -> [UInt8] {
        editingRunContent(base) { bytes in
            bytes += block
            setU16(flags, in: &bytes, at: 6)
        }
    }

    /// The header flags the encoder writes for a sanctuary save.
    private let sanctuaryFlags = SaveCodec.sanctuaryBlockFlag | SaveCodec.sanctuaryPerkChoiceFlag
        | SaveCodec.sanctuaryOfferListFlag

    private var allFlags: UInt16 { sanctuaryFlags | SaveCodec.creatureRelationsBlockFlag }

    private func assertInvalidField(_ bytes: [UInt8], _ field: SaveField, line: UInt = #line) {
        XCTAssertThrowsError(try codec.decodeRun(bytes), line: line) { error in
            XCTAssertEqual(error as? SaveError, .invalidGameplayField(field), line: line)
        }
    }

    private func assertDecodeThrowsSaveError(_ bytes: [UInt8], line: UInt = #line) {
        XCTAssertThrowsError(try codec.decodeRun(bytes), line: line) { error in
            XCTAssertTrue(error is SaveError, "unexpected error \(error)", line: line)
        }
    }

    // MARK: - Layout and round trip

    func testFlagValuesAndRulesVersion() {
        XCTAssertEqual(SaveCodec.creatureRelationsBlockFlag, 0x0008)
        XCTAssertEqual(SaveCodec.rulesVersion, 41)
    }

    func testBlockLayoutIsCountThenAscendingEntries() throws {
        let (plain, ids) = try makePlainState()
        let (a, b, c) = (ids[0], ids[1], ids[2])
        var creatures = plain.creatures
        let ai = try XCTUnwrap(creatures.firstIndex { $0.id == a })
        let ci = try XCTUnwrap(creatures.firstIndex { $0.id == c })
        creatures[ai].packId = b
        creatures[ai].provoked = true
        creatures[ai].lockedTargetId = c
        creatures[ci].provoked = true
        let encoded = try codec.encodeRun(withModifiedState(plain, creatures: creatures))
        let base = try codec.encodeRun(plain)
        let expected = flagged(base, block: block([
            entry(a, pack: present(b), provoked: 1, lock: present(c)),
            entry(c, provoked: 1)
        ]))
        XCTAssertEqual(encoded, expected)
    }

    func testRoundTripKeepsPackProvokedAndLock() throws {
        let (plain, ids) = try makePlainState()
        var creatures = plain.creatures
        let first = try XCTUnwrap(creatures.firstIndex { $0.id == ids[0] })
        let second = try XCTUnwrap(creatures.firstIndex { $0.id == ids[1] })
        let third = try XCTUnwrap(creatures.firstIndex { $0.id == ids[2] })
        creatures[first].packId = ids[1]
        creatures[second].lockedTargetId = ids[2]
        creatures[third].provoked = true
        creatures[third].packId = ids[0]
        creatures[third].lockedTargetId = ids[1]
        let state = withModifiedState(plain, creatures: creatures)
        let bytes = try codec.encodeRun(state)
        XCTAssertNotEqual(flagsWord(bytes) & SaveCodec.creatureRelationsBlockFlag, 0)
        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(decoded.creatures, creatures)
        XCTAssertEqual(try codec.encodeRun(decoded), bytes)
    }

    func testRoundTripWithSanctuaryBlock() throws {
        let (plain, ids) = try makePlainState()
        var creatures = plain.creatures
        let first = try XCTUnwrap(creatures.firstIndex { $0.id == ids[0] })
        creatures[first].packId = ids[2]
        creatures[first].provoked = true
        creatures[first].lockedTargetId = ids[1]
        let state = withModifiedState(plain, creatures: creatures, sanctuary: sanctuaryBlock(for: plain))
        let bytes = try codec.encodeRun(state)
        XCTAssertEqual(flagsWord(bytes), allFlags)
        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(decoded.creatures, creatures)
        XCTAssertEqual(decoded.sanctuary, state.sanctuary)
        XCTAssertEqual(try codec.encodeRun(decoded), bytes)
    }

    func testRunWithoutRelationStateWritesNoBlock() throws {
        let (plain, _) = try makePlainState()
        let bytes = try codec.encodeRun(plain)
        XCTAssertEqual(flagsWord(bytes), 0)
        let withSanctuary = try codec.encodeRun(withModifiedState(plain, sanctuary: sanctuaryBlock(for: plain)))
        XCTAssertEqual(flagsWord(withSanctuary), sanctuaryFlags)
    }

    func testEveryRelatedCreatureGetsAnEntryAndOnlyThose() throws {
        let (plain, ids) = try makePlainState()
        var creatures = plain.creatures
        for index in creatures.indices where ids.contains(creatures[index].id) {
            creatures[index].provoked = true
        }
        let ascending = try codec.encodeRun(withModifiedState(plain, creatures: creatures))
        let decoded = try codec.decodeRun(ascending)
        XCTAssertEqual(decoded.creatures.filter(\.provoked).map(\.id), ids)
    }

    // MARK: - Whole-run behaviour

    func testRestoreReproducesRelationFields() throws {
        let (run, _) = try makeFightRun()
        XCTAssertTrue(run.creatures.contains { $0.packId != nil })
        XCTAssertTrue(run.creatures.contains { $0.provoked })
        XCTAssertTrue(run.creatures.contains { $0.lockedTargetId != nil })
        let bytes = try codec.encodeRun(try saveState(of: run))
        XCTAssertNotEqual(flagsWord(bytes) & SaveCodec.creatureRelationsBlockFlag, 0)
        let restored = try CaveRun.restore(from: try codec.decodeRun(bytes))
        XCTAssertEqual(relationFields(restored.creatures), relationFields(run.creatures))
        XCTAssertEqual(restored.sessionDigest, run.sessionDigest)
    }

    /// A save holds no creature path: a restored creature searches again, so a
    /// chaser can take another way than the run it was saved from. Both runs
    /// start without paths here, which leaves everything a save does hold.
    func testMidFightSaveResumesIdenticallyForOneHundredTwentyTicks() throws {
        var (original, _) = try makeFightRun()
        for _ in 0..<20 {
            try original.advance(horizontal: 0, jump: false)
        }
        let bytes = try codec.encodeRun(try saveState(of: original))
        var restored = try CaveRun.restore(from: try codec.decodeRun(bytes))
        XCTAssertEqual(restored.sessionDigest, original.sessionDigest)
        original.resetCreaturePathing()
        for tick in 0..<120 {
            let horizontal = (tick / 15) % 2 == 0 ? 1 : -1
            try original.advance(horizontal: horizontal, jump: tick % 30 == 0)
            try restored.advance(horizontal: horizontal, jump: tick % 30 == 0)
            XCTAssertEqual(restored.sessionDigest, original.sessionDigest, "digest diverged at tick \(tick)")
        }
        XCTAssertEqual(relationFields(restored.creatures), relationFields(original.creatures))
        XCTAssertEqual(restored.creatures.map(\.id), original.creatures.map(\.id))
    }

    /// The slow tier saves and restores after every tick; the default tier after
    /// every twentieth.
    func testEveryTickOfAFightStaysSavable() throws {
        var (run, _) = try makeFightRun()
        let stride = isSlowTestTierEnabled() ? 1 : 20
        for tick in 0..<200 {
            try run.advance(horizontal: (tick / 25) % 2 == 0 ? 1 : -1, jump: tick % 30 == 0)
            guard tick % stride == stride - 1 else { continue }
            let bytes = try codec.encodeRun(try saveState(of: run))
            let restored = try CaveRun.restore(from: try codec.decodeRun(bytes))
            XCTAssertEqual(restored.sessionDigest, run.sessionDigest, "restore differs at tick \(tick)")
        }
    }

    func testRunWithoutRelationStateKeepsItsPreChangeBytes() throws {
        // The same fixture as SanctuarySaveFixtureTests: gold pickups, then a walk.
        // Both worlds keep their own seed: the hashes below belong to them.
        var fixture = try CaveRun(seed: 7, width: 512, height: 256, level: 1)
        let extents = fixture.world.extents
        fixture.testAppendPickup(.gold(amount: 11), at: fixture.character.position)
        fixture.testAppendPickup(.gold(amount: 13), at: CellPosition(x: extents.minX, y: extents.minY),
                                 remainingTicks: 900)
        try walk(&fixture, ticks: 120)
        var seed42 = try CaveRun(seed: 42, width: 512, height: 256, level: 1)
        try walk(&seed42, ticks: 120)
        fixture.clearCreatureRelations()
        seed42.clearCreatureRelations()
        // Pinned before the relations block existed, over the format 7 projection
        // of the bytes (no checksum) with the header's rulesVersion field zeroed: the only change of a run without
        // relation state is that field. Re-pinned for rulesVersion 31, where the
        // phased material pass moves both runs' cells; the fixture's byte count
        // and session digest equal those the phased pass gave before the
        // relations block (SanctuarySaveFixtureTests). Re-recorded for rulesVersion
        // 32 (lava spends heat boiling water): the fixture run moved to 902_658
        // bytes and hash 10_280_368_742_894_547_478; seed 42 did not move.
        // Re-recorded for digest version 22 (biome structure rooms in roster
        // worlds): the header's digest version and material digest moved, so
        // both hashes moved; neither byte count did. Re-recorded for save format
        // 9 and digest version 23 (saved debris): the header words and the
        // run-state digest moved, and the empty debris block adds 12 bytes.
        // Re-recorded for the wider level 1 roster (cowardmite, healmender):
        // both runs save more creatures, so both byte counts and hashes moved.
        // Re-recorded for save format 10 (saved material throws): the debris
        // block's throw count adds one byte, 0. Re-recorded after lava
        // containment changed the fixture's world: its hash was
        // 1_022_665_589_484_930_658; seed 42 did not move. Re-recorded for
        // rulesVersion 38 (caves with room for a 7 x 16 body): both runs'
        // worlds moved, so both byte counts and hashes moved.
        // Re-recorded for save format 11 and digest version 24 (temperature,
        // latent heat and turn count per cell instead of heat): each saved
        // cell adds 3 bytes, and ice no longer melts beside old slime, which
        // moves cells in both runs. Re-recorded for rulesVersion 40 (the witch's
        // body is 7 x 16 cells). Re-recorded for rulesVersion 41 (open
        // liquid basins): both runs' worlds moved.
        let pins: [(run: CaveRun, byteCount: Int, hash: UInt64)] = [
            (fixture, 922_752, 6_342_521_718_120_127_407),
            (seed42, 959_409, 9_198_046_282_486_094_864)
        ]
        for pin in pins {
            var bytes = formatSevenProjection(try codec.encodeRun(try saveState(of: pin.run)))
            XCTAssertEqual(bytes.count, pin.byteCount)
            XCTAssertEqual(flagsWord(bytes), 0)
            XCTAssertEqual(rulesWord(bytes), 41)
            bytes[8] = 0
            bytes[9] = 0
            XCTAssertEqual(fnv1a64(bytes), pin.hash)
        }
    }

    // MARK: - Decode refusals

    func testLoneRerollAndUnassignedFlagBitsStayRejected() throws {
        let (plain, _) = try makePlainState()
        var bytes = try codec.encodeRun(plain)
        // Bit 4 (the shop reroll) needs the sanctuary bits; bit 7 is assigned to nothing.
        for flags: UInt16 in [0x0010, 0x0010 | SaveCodec.creatureRelationsBlockFlag,
                              0x0080, 0x0080 | SaveCodec.creatureRelationsBlockFlag] {
            setU16(flags, in: &bytes, at: 6)
            XCTAssertThrowsError(try codec.decodeRun(bytes)) { error in
                XCTAssertEqual(error as? SaveError, .unsupportedFlags(flags))
            }
        }
    }

    func testRelationsBitDoesNotAllowOfferListBitWithoutSanctuaryBits() throws {
        let (plain, _) = try makePlainState()
        var bytes = try codec.encodeRun(plain)
        for flags: UInt16 in [0x0004, 0x0004 | SaveCodec.creatureRelationsBlockFlag] {
            setU16(flags, in: &bytes, at: 6)
            XCTAssertThrowsError(try codec.decodeRun(bytes)) { error in
                XCTAssertEqual(error as? SaveError, .unsupportedFlags(flags))
            }
        }
    }

    func testRejectsCountZero() throws {
        let (plain, _) = try makePlainState()
        assertInvalidField(flagged(try codec.encodeRun(plain), block: block([])), .creatureRelationCount)
    }

    func testRejectsCountAboveSavedCreatureCount() throws {
        let (plain, ids) = try makePlainState()
        let tooMany = plain.creatures.count + 1
        let bytes = flagged(try codec.encodeRun(plain),
                            block: block(count: tooMany, entries: [entry(ids[0], provoked: 1)]))
        XCTAssertThrowsError(try codec.decodeRun(bytes)) { error in
            XCTAssertEqual(error as? SaveError,
                           .oversizedCount(field: .creatureRelations, declared: tooMany, limit: plain.creatures.count))
        }
    }

    func testRejectsUnsortedAndDuplicateIds() throws {
        let (plain, ids) = try makePlainState()
        let base = try codec.encodeRun(plain)
        assertInvalidField(flagged(base, block: block([entry(ids[1], provoked: 1), entry(ids[0], provoked: 1)])),
                           .creatureRelationOrder)
        assertInvalidField(flagged(base, block: block([entry(ids[0], provoked: 1), entry(ids[0], provoked: 1)])),
                           .creatureRelationOrder)
    }

    func testRejectsUnknownCreatureId() throws {
        let (plain, _) = try makePlainState()
        let unknown = (plain.creatures.map(\.id).max() ?? 0) + 1_000
        assertInvalidField(flagged(try codec.encodeRun(plain), block: block([entry(unknown, provoked: 1)])),
                           .creatureRelationId)
    }

    func testRejectsBytesOutsideTheirDomain() throws {
        let (plain, ids) = try makePlainState()
        let base = try codec.encodeRun(plain)
        assertInvalidField(flagged(base, block: block([entry(ids[0], pack: [2])])), .creatureRelationFlag)
        assertInvalidField(flagged(base, block: block([entry(ids[0], provoked: 2)])), .creatureRelationFlag)
        assertInvalidField(flagged(base, block: block([entry(ids[0], provoked: 1, lock: [2])])),
                           .creatureRelationFlag)
    }

    func testRejectsAllDefaultEntry() throws {
        let (plain, ids) = try makePlainState()
        assertInvalidField(flagged(try codec.encodeRun(plain), block: block([entry(ids[0])])),
                           .creatureRelationEmpty)
    }

    func testRejectsPackIdThatIsNotASavedCreature() throws {
        let (plain, ids) = try makePlainState()
        let unknown = (plain.creatures.map(\.id).max() ?? 0) + 1_000
        assertInvalidField(flagged(try codec.encodeRun(plain), block: block([entry(ids[0], pack: present(unknown))])),
                           .creaturePackId)
    }

    func testRejectsLockThatIsNotASavedCreatureOrIsSelf() throws {
        let (plain, ids) = try makePlainState()
        let base = try codec.encodeRun(plain)
        let unknown = (plain.creatures.map(\.id).max() ?? 0) + 1_000
        assertInvalidField(flagged(base, block: block([entry(ids[0], lock: present(unknown))])),
                           .creatureLockedTargetId)
        assertInvalidField(flagged(base, block: block([entry(ids[0], lock: present(ids[0]))])),
                           .creatureLockedTargetId)
    }

    func testAcceptsPackIdOfADeadLeaderButNotALockOnADeadCreature() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 512, height: 256, level: 1)
        try walk(&run, ticks: 120)
        let origin = run.character.position
        let leader = try XCTUnwrap(run.addCreature(kind: .crawler, at: CellPosition(x: origin.x + 8, y: origin.y)))
        let member = try XCTUnwrap(run.addCreature(kind: .crawler, at: CellPosition(x: origin.x + 11, y: origin.y),
                                                   packId: leader))
        let leaderIndex = try XCTUnwrap(run.creatures.firstIndex { $0.id == leader })
        run.testMutateCreature(at: leaderIndex) {
            $0.health = 0
            $0.state = .dead
        }
        let state = try saveState(of: run)
        let base = try codec.encodeRun(withModifiedState(state, creatures: state.creatures.map {
            var cleared = $0
            cleared.packId = nil
            cleared.provoked = false
            cleared.lockedTargetId = nil
            return cleared
        }))
        let decoded = try codec.decodeRun(flagged(base, block: block([entry(member, pack: present(leader))])))
        XCTAssertEqual(decoded.creatures.first { $0.id == member }?.packId, leader)
        assertInvalidField(flagged(base, block: block([entry(member, lock: present(leader))])),
                           .creatureLockedTargetId)
    }

    func testEncodeRefusesRelationsThatDecodeWouldRefuse() throws {
        let (plain, ids) = try makePlainState()
        let unknown = (plain.creatures.map(\.id).max() ?? 0) + 1_000
        func encodeWith(_ mutate: (inout CreatureSaveState) -> Void) throws -> [UInt8] {
            var creatures = plain.creatures
            let index = try XCTUnwrap(creatures.firstIndex { $0.id == ids[0] })
            mutate(&creatures[index])
            return try codec.encodeRun(withModifiedState(plain, creatures: creatures))
        }
        XCTAssertThrowsError(try encodeWith { $0.packId = unknown }) { error in
            XCTAssertEqual(error as? SaveError, .invalidGameplayField(.creaturePackId))
        }
        XCTAssertThrowsError(try encodeWith { $0.lockedTargetId = unknown }) { error in
            XCTAssertEqual(error as? SaveError, .invalidGameplayField(.creatureLockedTargetId))
        }
        XCTAssertThrowsError(try encodeWith { $0.lockedTargetId = $0.id }) { error in
            XCTAssertEqual(error as? SaveError, .invalidGameplayField(.creatureLockedTargetId))
        }
    }

    // MARK: - Truncation and trailing bytes

    private func validBlockEntries(_ ids: [UInt64]) -> [[UInt8]] {
        [entry(ids[0], pack: present(ids[1]), provoked: 1, lock: present(ids[2])),
         entry(ids[1], provoked: 1),
         entry(ids[2], lock: present(ids[0]))]
    }

    func testEveryTruncationOfTheBlockIsRejected() throws {
        let (plain, ids) = try makePlainState()
        let blockBytes = block(validBlockEntries(ids))
        let base = try codec.encodeRun(plain)
        XCTAssertNoThrow(try codec.decodeRun(flagged(base, block: blockBytes)))
        for cut in 0..<blockBytes.count {
            assertDecodeThrowsSaveError(flagged(base, block: Array(blockBytes.prefix(cut))))
        }
    }

    func testEveryTruncationOfTheBlockAfterSanctuaryIsRejected() throws {
        let (plain, ids) = try makePlainState()
        let blockBytes = block(validBlockEntries(ids))
        let base = try codec.encodeRun(withModifiedState(plain, sanctuary: sanctuaryBlock(for: plain)))
        XCTAssertNoThrow(try codec.decodeRun(flagged(base, block: blockBytes, flags: allFlags)))
        for cut in 0..<blockBytes.count {
            assertDecodeThrowsSaveError(flagged(base, block: Array(blockBytes.prefix(cut)), flags: allFlags))
        }
    }

    func testTrailingByteIsRejectedWithAndWithoutSanctuary() throws {
        let (plain, ids) = try makePlainState()
        let blockBytes = block(validBlockEntries(ids))
        let plainBase = try codec.encodeRun(plain)
        let sanctuaryBase = try codec.encodeRun(withModifiedState(plain, sanctuary: sanctuaryBlock(for: plain)))
        for (base, flags) in [(plainBase, SaveCodec.creatureRelationsBlockFlag), (sanctuaryBase, allFlags)] {
            XCTAssertThrowsError(try codec.decodeRun(flagged(base, block: blockBytes + [0], flags: flags))) { error in
                guard case .payloadSizeMismatch = error as? SaveError else {
                    return XCTFail("unexpected error \(error)")
                }
            }
        }
    }

    func testTrailingByteAfterSanctuaryWithoutRelationsFlagIsStillRejected() throws {
        let (plain, _) = try makePlainState()
        let base = try codec.encodeRun(withModifiedState(plain, sanctuary: sanctuaryBlock(for: plain)))
        XCTAssertThrowsError(try codec.decodeRun(flagged(base, block: [0], flags: sanctuaryFlags))) { error in
            guard case .payloadSizeMismatch = error as? SaveError else {
                return XCTFail("unexpected error \(error)")
            }
        }
    }

    // MARK: - Streamed runs

    func testStreamedSaveFormatIsUnchangedAndDropsCreatureRelations() throws {
        XCTAssertEqual(StreamedRunCodec.formatVersion, 12)
        XCTAssertEqual(StreamedRunCodec.magic, [0x4E, 0x52, 0x53, 0x57])
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: StreamedRunTests.seed) { camera.residency(focus: $0) }
        let streamedCodec = StreamedRunCodec()
        let without = try streamedCodec.encode(run, wands: .streamedRunStart(seed: run.seed))
        let origin = run.character.position
        XCTAssertNotEqual(run.testAddCreature(kind: .crawler, position: CellPosition(x: origin.x + FixtureCharacter.width + 1, y: origin.y)), 0)
        XCTAssertFalse(run.creatures.isEmpty)
        let with = try streamedCodec.encode(run, wands: .streamedRunStart(seed: run.seed))
        XCTAssertEqual(with, without, "a streamed save carries no creature state, relations included")
        let decoded = try streamedCodec.decode(with).run
        XCTAssertTrue(decoded.creatures.isEmpty)
    }
}
