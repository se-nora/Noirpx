import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// The wand section of a streamed run save: what it holds, what it leaves to
/// a restore, that it stays out of the run's state, and one distinct error
/// for every malformed wand on either side of the codec.
final class StreamedRunWandSaveTests: XCTestCase {
    private static let seed: UInt64 = DailyWorld.seed
    private static let start = StreamedRun.Start.corridor(depth: 2_000)
    private typealias Encoded = (bytes: [UInt8], offsets: [StreamedRunSaveSection: Int])

    private let codec = StreamedRunCodec()

    // Byte offsets inside the wand section of `layoutWand()`.
    private static let capacityOffset = 0
    private static let activeSlotOffset = 1
    private static let castDelayOffset = 2
    private static let slotCountOffset = 16
    private static let fireboltIdLengthOffset = 18
    private static let fireboltIdOffset = 20
    private static let fireboltCooldownOffset = 28
    private static let fireboltReservedOffset = 30
    private static let fireboltModifierOffset = 31
    private static let emptySlotFlagOffset = 32
    private static let manaCurrentOffset = 48
    private static let layoutSectionByteCount = 49

    // MARK: Round trip

    func testWandRoundTripResolvesBlueprintsFromRegistry() throws {
        let run = try freshRun()
        let startWand = WandController.streamedRunStart(seed: run.seed)
        var edited = startWand
        edited.setSpell(try spell("gunpowder_blast"), at: 0)
        edited.clearSlot(1)
        edited.setSpell(try spell("lava_lob"), at: 2)
        edited.cycleActiveSlot(1)
        XCTAssertTrue(edited.manaPool.spend(edited.manaPool.current / 2 + 1))
        edited.wand.slots[0]?.cooldownRemaining = 33
        edited.wand.slots[0]?.modifierApplied = true
        edited.wand.slots[2]?.cooldownRemaining = 60
        XCTAssertNotEqual(WandSaveState(fromWand: edited.wand), WandSaveState(fromWand: startWand.wand))
        XCTAssertNotEqual(edited.manaPool.current, startWand.manaPool.current)

        let bytes = try codec.encode(run, wands: edited)
        let decoded = try codec.decode(bytes)

        XCTAssertEqual(WandSaveState(fromWand: decoded.wand.wand), WandSaveState(fromWand: edited.wand))
        XCTAssertEqual(decoded.wand.manaPool, edited.manaPool)
        XCTAssertEqual(decoded.wand.wand.activeSlotIndex, edited.wand.activeSlotIndex)
        XCTAssertNil(decoded.wand.wand.slots[1])
        for (index, slot) in decoded.wand.wand.slots.enumerated() {
            guard let slot else { continue }
            XCTAssertEqual(slot.blueprint, RecipeRegistry.blueprintById[slot.blueprint.id], "slot \(index)")
        }
        XCTAssertEqual(decoded.wand.wand, edited.wand)
        XCTAssertEqual(try codec.encode(decoded.run, wands: decoded.wand), bytes)
    }

    func testWandCastStateIsNotSaved() throws {
        let run = try freshRun()
        var casting = try layoutWand()
        casting.wand.slots[0]?.cooldownRemaining = 0
        XCTAssertEqual(casting.tryStartCast(), .started)
        _ = casting.tick()
        casting.modifierQueue = [try blueprint("double_cast")]
        casting.pendingAimOffsets = [CellPosition(x: 1, y: -1)]
        casting.nextSlotIndex = 2
        XCTAssertFalse(casting.isIdle)
        XCTAssertFalse(casting.castEvents.isEmpty)

        let bytes = try codec.encode(run, wands: casting)
        let restored = try codec.decode(bytes).wand

        XCTAssertEqual(restored.castState, .idle)
        XCTAssertEqual(restored.nextSlotIndex, 0)
        XCTAssertTrue(restored.modifierQueue.isEmpty)
        XCTAssertTrue(restored.pendingAimOffsets.isEmpty)
        XCTAssertTrue(restored.castEvents.isEmpty)
        XCTAssertEqual(restored.perkValues, WandPerkValues.none)
        XCTAssertEqual(restored.rng, WandController.streamedRunStart(seed: run.seed).rng)
        XCTAssertEqual(restored.wand, casting.wand)
        XCTAssertEqual(restored.manaPool, casting.manaPool)

        var idle = casting
        idle.castState = .idle
        idle.nextSlotIndex = 0
        idle.modifierQueue = []
        idle.pendingAimOffsets = []
        idle.castEvents = []
        idle.rng = SplitMix64(seed: 1)
        XCTAssertEqual(try codec.encode(run, wands: idle), bytes, "unsaved state leaves no trace in the bytes")
    }

    func testWandDoesNotEnterRunState() throws {
        let run = try freshRun()
        let first = try layoutWand()
        var second = first
        second.wand.slots[0] = try spell("waterjet")
        second.wand.slots[2] = try spell("firebolt")
        second.wand.slots[2]?.cooldownRemaining = 29
        second.wand.activeSlotIndex = 0
        XCTAssertTrue(second.manaPool.spend(90))

        let firstEncoded = try codec.encodeWithSectionOffsets(run, wands: first)
        let secondEncoded = try codec.encodeWithSectionOffsets(run, wands: second)
        XCTAssertEqual(firstEncoded.offsets, secondEncoded.offsets)
        XCTAssertNotEqual(firstEncoded.bytes, secondEncoded.bytes)
        let wandRange = try wandSectionRange(firstEncoded)
        for index in firstEncoded.bytes.indices where !wandRange.contains(index) {
            XCTAssertEqual(firstEncoded.bytes[index], secondEncoded.bytes[index], "byte \(index) outside the wand")
        }

        let firstRun = try codec.decode(firstEncoded.bytes).run
        let secondRun = try codec.decode(secondEncoded.bytes).run
        XCTAssertEqual(firstRun.snapshot.digest, secondRun.snapshot.digest)
        XCTAssertEqual(firstRun.snapshot.digest, run.snapshot.digest)
        XCTAssertEqual(firstRun.world.simulation.currentRandomState, secondRun.world.simulation.currentRandomState)
        XCTAssertEqual(firstRun.world.simulation.currentRandomState, run.world.simulation.currentRandomState)
    }

    func testResumeWithEditedWandMatchesUninterruptedRun() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: Self.start) { camera.residency(focus: $0) }
        var wand = try layoutWand()
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            XCTAssertTrue(wand.tick().isEmpty)
        }
        wand.setSpell(try spell("ice_shard"), at: 1)
        wand.wand.slots[1]?.cooldownRemaining = 20

        let decoded = try codec.decode(try codec.encode(run, wands: wand))
        var restored = decoded.run
        var restoredWand = decoded.wand
        var restoredCamera = camera
        for _ in 0..<25 {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            XCTAssertTrue(wand.tick().isEmpty)
            try restored.advance(horizontal: 0, jump: false) { restoredCamera.residency(focus: $0) }
            XCTAssertTrue(restoredWand.tick().isEmpty)
        }

        XCTAssertEqual(restoredWand.wand, wand.wand)
        XCTAssertEqual(restoredWand.manaPool, wand.manaPool)
        XCTAssertEqual(restored.snapshot.digest, run.snapshot.digest)
        XCTAssertEqual(try codec.encode(restored, wands: restoredWand), try codec.encode(run, wands: wand))
    }

    // MARK: Layout and bounds

    func testWandSectionLayout() throws {
        let encoded = try codec.encodeWithSectionOffsets(try freshRun(), wands: try layoutWand())
        let section = Array(encoded.bytes[try wandSectionRange(encoded)])
        let expected: [UInt8] = [3, 2]                     // capacity, active slot
            + [3, 0, 0, 0] + [12, 0, 0, 0]                 // cast delay, recharge
            + [200, 2]                                     // mana maximum, regeneration
            + [5, 0, 0, 0] + [3]                           // spread, slot count
            + [1, 8, 0] + Array("firebolt".utf8) + [7, 0, 0, 1]
            + [0]                                          // empty slot
            + [1, 8, 0] + Array("waterjet".utf8) + [0, 0, 0, 0]
            + [150]                                        // current mana
        XCTAssertEqual(section, expected)
        XCTAssertEqual(section.count, Self.layoutSectionByteCount)
        XCTAssertEqual(section[Self.manaCurrentOffset], 150)
        XCTAssertEqual(section[Self.emptySlotFlagOffset], 0)
    }

    func testMaximumBlueprintIdByteCountValue() {
        XCTAssertEqual(StreamedRunCodec.maximumBlueprintIdByteCount, 15)
        XCTAssertGreaterThan(StreamedRunCodec.maximumBlueprintIdByteCount, 0)
        XCTAssertEqual(StreamedRunCodec.maximumBlueprintIdByteCount, "gunpowder_blast".utf8.count)
        XCTAssertEqual(RecipeRegistry.blueprintById.keys.map(\.utf8.count).max(),
                       StreamedRunCodec.maximumBlueprintIdByteCount)
    }

    func testLargestWandSectionMatchesBound() throws {
        let longest = try spell("gunpowder_blast")
        XCTAssertEqual(longest.blueprint.id.utf8.count, StreamedRunCodec.maximumBlueprintIdByteCount)
        let capacity = SaveCodec.maximumSpellSlots
        let wand = Wand(slots: Array(repeating: longest, count: capacity), capacity: capacity)
        let controller = WandController(wand: wand,
                                        manaPool: ManaPool(maximum: wand.manaMax,
                                                           regenerationPerTick: wand.manaRegenPerTick),
                                        seed: Self.seed, wandIndex: 0)
        let run = try freshRun()
        let encoded = try codec.encodeWithSectionOffsets(run, wands: controller)
        XCTAssertEqual(try wandSectionRange(encoded).count, StreamedRunCodec.maximumWandSectionByteCount)
        XCTAssertEqual(StreamedRunCodec.maximumWandSectionByteCount, 194)
        XCTAssertEqual(try codec.decode(encoded.bytes).wand.wand, wand)
    }

    // MARK: Decode refusals

    func testDecodeRejectsWandShape() throws {
        let encoded = try layoutEncoding()
        assertDecodeThrows(patched(encoded, at: Self.capacityOffset, [0]), .invalidWand(.capacity), "capacity 0")
        assertDecodeThrows(patched(encoded, at: Self.capacityOffset, [9]), .invalidWand(.capacity), "capacity 9")
        assertDecodeThrows(patched(encoded, at: Self.slotCountOffset, [2]), .invalidWand(.slotCount))
        assertDecodeThrows(patched(encoded, at: Self.activeSlotOffset, [3]), .invalidWand(.activeSlot))
        assertDecodeThrows(patched(encoded, at: Self.castDelayOffset, [0, 0, 0, 0x80]), .invalidWand(.stats))
    }

    func testDecodeRejectsWandSlots() throws {
        let encoded = try layoutEncoding()
        assertDecodeThrows(patched(encoded, at: Self.fireboltIdOffset, Array("x".utf8)),
                           .unknownBlueprintId("xirebolt"))
        assertDecodeThrows(patched(encoded, at: Self.fireboltIdLengthOffset, [16, 0]), .invalidWand(.blueprintId),
                           "an id longer than the registry's longest")
        assertDecodeThrows(patched(encoded, at: Self.fireboltIdLengthOffset, [0, 0]), .invalidWand(.blueprintId),
                           "an empty id")
        assertDecodeThrows(patched(encoded, at: Self.fireboltIdOffset, [0xFF]), .invalidWand(.blueprintId),
                           "invalid UTF-8")
        assertDecodeThrows(patched(encoded, at: Self.fireboltCooldownOffset, [31, 0]), .invalidWand(.cooldown))
        assertDecodeThrows(patched(encoded, at: Self.emptySlotFlagOffset, [2]), .invalidWand(.slotFlag))
        assertDecodeThrows(patched(encoded, at: Self.fireboltReservedOffset, [1]), .invalidWand(.reservedByte))
        assertDecodeThrows(patched(encoded, at: Self.fireboltModifierOffset, [2]), .invalidWand(.modifierFlag))
        XCTAssertNoThrow(try codec.decode(patched(encoded, at: Self.fireboltCooldownOffset, [30, 0])),
                         "a cooldown equal to the blueprint's")
    }

    func testDecodeWandStatsBoundaries() throws {
        let encoded = try layoutEncoding()
        let rechargeOffset = Self.castDelayOffset + 4
        let spreadOffset = Self.castDelayOffset + 10
        let int32Max: [UInt8] = [0xFF, 0xFF, 0xFF, 0x7F]
        let negative: [UInt8] = [0xFF, 0xFF, 0xFF, 0xFF]
        for offset in [Self.castDelayOffset, rechargeOffset, spreadOffset] {
            XCTAssertNoThrow(try codec.decode(patched(encoded, at: offset, int32Max)), "Int32.max at \(offset)")
            assertDecodeThrows(patched(encoded, at: offset, negative), .invalidWand(.stats), "negative at \(offset)")
        }
    }

    func testDecodeAcceptsZeroManaMaximumWithZeroMana() throws {
        let encoded = try layoutEncoding()
        let zeroMaximum = patched(encoded, at: Self.castDelayOffset + 8, [0])
        let zeroed = patchedAbsolute(zeroMaximum, encoded, at: Self.manaCurrentOffset, [0])
        XCTAssertNoThrow(try codec.decode(zeroed))
        assertDecodeThrows(zeroMaximum, .invalidWand(.manaCurrent), "current 150 above a maximum of 0")
    }

    func testDecodeRejectsWandMana() throws {
        let encoded = try layoutEncoding()
        assertDecodeThrows(patched(encoded, at: Self.manaCurrentOffset, [201]), .invalidWand(.manaCurrent))
        XCTAssertNoThrow(try codec.decode(patched(encoded, at: Self.manaCurrentOffset, [200])),
                         "mana at the maximum")
    }

    func testDecodeRejectsTruncatedWandAtEveryOffset() throws {
        let encoded = try layoutEncoding()
        for end in try wandSectionRange(encoded) {
            assertDecodeThrows(Array(encoded.bytes[..<end]), .truncated(.wand), "cut at \(end)")
        }
    }

    func testDecodeRejectsTrailingBytes() throws {
        let encoded = try layoutEncoding()
        assertDecodeThrows(encoded.bytes + [0], .trailingBytes(1))
    }

    func testVersionFourLayoutIsUnknownFormatVersion() throws {
        let encoded = try layoutEncoding()
        let wandRange = try wandSectionRange(encoded)
        let debrisStart = try XCTUnwrap(encoded.offsets[.debris])
        var versionFour = Array(encoded.bytes[..<wandRange.lowerBound])
            + Array(encoded.bytes[wandRange.upperBound..<debrisStart])
        versionFour[4] = 4
        versionFour[5] = 0
        assertDecodeThrows(versionFour, .unknownFormatVersion(4), "a version 4 layout")
        var relabelled = encoded.bytes
        relabelled[4] = 4
        relabelled[5] = 0
        assertDecodeThrows(relabelled, .unknownFormatVersion(4), "a version 7 layout labelled 4")
    }

    func testWandErrorCategories() throws {
        let encoded = try layoutEncoding()
        let manaCurrentStart = try wandSectionRange(encoded).lowerBound + Self.manaCurrentOffset
        let cases: [(bytes: [UInt8], category: StreamedSaveErrorCategory, label: String)] = [
            (patched(encoded, at: Self.fireboltIdOffset, Array("x".utf8)), .otherGameVersion, "unknown id"),
            (patched(encoded, at: Self.fireboltIdLengthOffset, [16, 0]), .damagedBytes, "over-long id"),
            (patched(encoded, at: Self.capacityOffset, [9]), .damagedBytes, "capacity above the maximum"),
            (patched(encoded, at: Self.manaCurrentOffset, [201]), .damagedBytes, "mana above the maximum"),
            (Array(encoded.bytes[..<manaCurrentStart]), .damagedBytes, "truncated wand"),
        ]
        for entry in cases {
            XCTAssertThrowsError(try codec.decode(entry.bytes), entry.label) { error in
                XCTAssertEqual((error as? StreamedRunSaveError)?.persistenceCategory, entry.category, entry.label)
            }
        }
    }

    // MARK: Encode refusals

    func testEncodeRejectsMissingWand() throws {
        assertEncodeThrows(try freshRun(), nil, .missingWand)
    }

    func testEncodeRejectsStateARestoreWouldNotRebuild() throws {
        let run = try freshRun()
        var perks = try layoutWand()
        perks.perkValues = WandPerkValues(spellEfficiency: true, quickHands: false)
        assertEncodeThrows(run, perks, .invalidWand(.perks))

        var pool = try layoutWand()
        pool.manaPool.maximum = pool.wand.manaMax - 1
        assertEncodeThrows(run, pool, .invalidWand(.manaPool), "mana maximum")
        var regeneration = try layoutWand()
        regeneration.manaPool.regenerationPerTick = regeneration.wand.manaRegenPerTick + 1
        assertEncodeThrows(run, regeneration, .invalidWand(.manaPool), "mana regeneration")

        var recorded = try layoutWand()
        let part = WandPart(partType: .core, tier: 0, partId: "core").saveState
        recorded.wand.installedParts = InstalledWandParts(core: part, grip: part, emitter: part)
        assertEncodeThrows(run, recorded, .invalidWand(.installedParts), "installed parts")
    }

    func testEncodeRejectsWandTheFormatCannotHold() throws {
        let run = try freshRun()
        var negativeDelay = try layoutWand()
        negativeDelay.wand.castDelayTicks = -1
        assertEncodeThrows(run, negativeDelay, .invalidWand(.stats), "negative cast delay")
        var longRecharge = try layoutWand()
        longRecharge.wand.rechargeTimeTicks = Int(Int32.max) + 1
        assertEncodeThrows(run, longRecharge, .invalidWand(.stats), "recharge above i32")
        var negativeSpread = try layoutWand()
        negativeSpread.wand.spreadDegrees = -1
        assertEncodeThrows(run, negativeSpread, .invalidWand(.stats), "negative spread")

        var cooldown = try layoutWand()
        cooldown.wand.slots[0]?.cooldownRemaining = 31
        assertEncodeThrows(run, cooldown, .invalidWand(.cooldown))

        var unknown = try layoutWand()
        let footprint = SpellFootprint(id: "not_a_spell", cells: [
            SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
        ])
        unknown.wand.slots[1] = Spell(blueprint: ProjectileBlueprint(id: "not_a_spell", name: "Not a spell",
                                                                     primaryMaterial: .fire, footprint: footprint))
        assertEncodeThrows(run, unknown, .unknownBlueprintId("not_a_spell"))
    }

    func testEncodeRejectsBadWandShape() throws {
        let run = try freshRun()
        var tooLarge = try layoutWand()
        tooLarge.wand.capacity = SaveCodec.maximumSpellSlots + 1
        tooLarge.wand.slots += Array(repeating: nil, count: tooLarge.wand.capacity - tooLarge.wand.slots.count)
        assertEncodeThrows(run, tooLarge, .invalidWand(.capacity), "capacity 9")
        var empty = try layoutWand()
        empty.wand.capacity = 0
        empty.wand.slots = []
        empty.wand.activeSlotIndex = 0
        assertEncodeThrows(run, empty, .invalidWand(.capacity), "capacity 0")
        var extraSlot = try layoutWand()
        extraSlot.wand.slots.append(nil)
        assertEncodeThrows(run, extraSlot, .invalidWand(.slotCount))
        var activeSlot = try layoutWand()
        activeSlot.wand.activeSlotIndex = activeSlot.wand.capacity
        assertEncodeThrows(run, activeSlot, .invalidWand(.activeSlot))
    }

    // MARK: Helpers

    private func freshRun() throws -> StreamedRun {
        var camera = StreamedRunCamera()
        return try StreamedRun(seed: Self.seed, start: Self.start) { camera.residency(focus: $0) }
    }

    private func blueprint(_ id: String) throws -> ProjectileBlueprint {
        try XCTUnwrap(RecipeRegistry.blueprintById[id], id)
    }

    private func spell(_ id: String) throws -> Spell {
        Spell(blueprint: try blueprint(id))
    }

    /// Capacity 3: firebolt (cooldown 7, modifier applied), an empty slot,
    /// waterjet; slot 2 active, stats 3/12/200/2/5 and 150 mana.
    private func layoutWand() throws -> WandController {
        var firebolt = try spell("firebolt")
        firebolt.cooldownRemaining = 7
        firebolt.modifierApplied = true
        let wand = Wand(slots: [firebolt, nil, try spell("waterjet")], activeSlotIndex: 2, capacity: 3,
                        castDelayTicks: 3, rechargeTimeTicks: 12, manaMax: 200, manaRegenPerTick: 2,
                        spreadDegrees: 5)
        return WandController(wand: wand,
                              manaPool: ManaPool(maximum: 200, regenerationPerTick: 2, startingMana: 150),
                              seed: Self.seed, wandIndex: 0)
    }

    private func layoutEncoding() throws -> Encoded {
        try codec.encodeWithSectionOffsets(try freshRun(), wands: try layoutWand())
    }

    private func wandSectionRange(_ encoded: Encoded) throws -> Range<Int> {
        let start = try XCTUnwrap(encoded.offsets[.wand])
        let end = try XCTUnwrap(encoded.offsets[.commands])
        return start..<end
    }

    /// `encoded` with `patch` written at `offset` inside the wand section.
    private func patched(_ encoded: Encoded, at offset: Int, _ patch: [UInt8]) -> [UInt8] {
        var bytes = encoded.bytes
        let start = (encoded.offsets[.wand] ?? 0) + offset
        bytes.replaceSubrange(start..<start + patch.count, with: patch)
        return bytes
    }

    private func patchedAbsolute(_ bytes: [UInt8], _ encoded: Encoded, at offset: Int, _ patch: [UInt8]) -> [UInt8] {
        var copy = bytes
        let start = (encoded.offsets[.wand] ?? 0) + offset
        copy.replaceSubrange(start..<start + patch.count, with: patch)
        return copy
    }

    private func assertDecodeThrows(_ bytes: [UInt8], _ expected: StreamedRunSaveError, _ message: String = "",
                                    file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try codec.decode(bytes), message, file: file, line: line) { error in
            XCTAssertEqual(error as? StreamedRunSaveError, expected, message, file: file, line: line)
        }
    }

    private func assertEncodeThrows(_ run: StreamedRun, _ wands: WandController?, _ expected: StreamedRunSaveError,
                                    _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try codec.encode(run, wands: wands), message, file: file, line: line) { error in
            XCTAssertEqual(error as? StreamedRunSaveError, expected, message, file: file, line: line)
        }
    }
}
