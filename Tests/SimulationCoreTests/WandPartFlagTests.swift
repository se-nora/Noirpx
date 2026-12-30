import GamePresentation
import WorldTestSupport
import XCTest
@testable import SimulationCore

/// Wand part flags: the composed wand carries them and `WandController` applies
/// alwaysCast, manaFree, noSpread and chainCast while casting.
final class WandPartFlagTests: XCTestCase {

    private typealias Controller = WandController
    private let gamma: UInt64 = 0x9e3779b97f4a7c15
    private let allFlags: WandPartFlags = [.alwaysCast, .manaFree, .noSpread, .chainCast]

    // MARK: - Helpers

    private func blueprint(_ id: String) -> ProjectileBlueprint {
        RecipeRegistry.blueprintById[id]!
    }

    private func cost(_ id: String) -> Int {
        Int(blueprint(id).manaCost)
    }

    /// A wand of the given slot ids. Mana does not regenerate, so mana
    /// assertions are exact.
    private func makeController(_ ids: [String?],
                                flags: WandPartFlags = [],
                                startingMana: UInt8 = 100,
                                castDelay: Int = 3,
                                recharge: Int = 10,
                                spreadDegrees: Int = 0,
                                seed: UInt64 = 1) -> Controller {
        let wand = Wand(slots: ids.map { $0.map { Spell(blueprint: blueprint($0)) } },
                        capacity: ids.count,
                        castDelayTicks: castDelay, rechargeTimeTicks: recharge,
                        manaMax: 255, manaRegenPerTick: 0,
                        spreadDegrees: spreadDegrees,
                        flags: flags)
        return WandController(wand: wand,
                              manaPool: ManaPool(maximum: 255, regenerationPerTick: 0,
                                                 startingMana: startingMana),
                              seed: seed, wandIndex: 0)
    }

    /// Starts a sequence and returns the casts of every tick until the
    /// sequence ends in its recharge; element 0 is the first tick.
    private func runSequence(_ controller: inout Controller,
                             file: StaticString = #filePath,
                             line: UInt = #line) -> [[Controller.PendingCast]] {
        XCTAssertEqual(controller.tryStartCast(), .started, file: file, line: line)
        var log: [[Controller.PendingCast]] = []
        for _ in 0..<80 {
            log.append(controller.tick())
            if case .recharging = controller.castState { return log }
        }
        XCTFail("sequence did not end", file: file, line: line)
        return log
    }

    private func ids(_ casts: [Controller.PendingCast]) -> [String] {
        casts.map(\.blueprint.id)
    }

    private func ids(_ log: [[Controller.PendingCast]]) -> [[String]] {
        log.map { ids($0) }
    }

    private func rngState(seed: UInt64 = 1, draws: Int) -> UInt64 {
        seed &+ UInt64(draws) &* gamma
    }

    private func parts(core: WandPartFlags = [], grip: WandPartFlags = [],
                       emitter: WandPartFlags = []) -> [WandPart] {
        [
            WandPart(partType: .core, tier: 2, partId: "core", flags: core),
            WandPart(partType: .grip, tier: 1, partId: "grip", flags: grip),
            WandPart(partType: .emitter, tier: 1, partId: "emitter", flags: emitter),
        ]
    }

    /// A sanctuary run that assembled a flagged wand around a firebolt and a
    /// waterjet, then left for the next level.
    private func runWithFlaggedWand() throws -> (sanctuary: CaveRun, next: CaveRun) {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertTrue(run.requestLevelComplete())
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        sanctuary.testSetCarriedParts(parts(core: .alwaysCast, grip: .manaFree,
                                            emitter: [.noSpread, .chainCast]))
        sanctuary.wands[0] = Wand(slots: [Spell(blueprint: blueprint("firebolt")),
                                          Spell(blueprint: blueprint("waterjet"))],
                                  capacity: 2)
        XCTAssertEqual(sanctuary.assembleWand(coreId: "core", gripId: "grip", emitterId: "emitter"),
                       .assembled)
        let next = try XCTUnwrap(sanctuary.exitSanctuary())
        return (sanctuary, next)
    }

    // MARK: - Carriage

    func testComposedWandCarriesTheUnionOfPartFlags() {
        let union = WandComposer.composeWand(
            parts: parts(core: .alwaysCast, grip: .manaFree, emitter: [.noSpread, .chainCast]),
            baseSeed: 7)
        XCTAssertEqual(union.flags, allFlags)
        XCTAssertEqual(WandComposer.composeWand(parts: parts(grip: .manaFree), baseSeed: 7).flags, .manaFree)
        XCTAssertEqual(WandComposer.composeWand(parts: parts(), baseSeed: 7).flags, [])
        XCTAssertEqual(WandComposer.composeWand(parts: [], baseSeed: 7).flags, [])
    }

    func testFlagsSurviveAssemblyWithKeptSpellsAndLevelTransition() throws {
        let (sanctuary, next) = try runWithFlaggedWand()

        for wand in [sanctuary.wands[0], next.wands[0]] {
            XCTAssertEqual(wand.flags, allFlags)
            XCTAssertEqual(wand.slots.compactMap { $0?.blueprint.id }, ["firebolt", "waterjet"])
        }
    }

    func testSaveCodecDropsFlagsButKeepsStatsAndSpells() throws {
        let (_, run) = try runWithFlaggedWand()
        let codec = SaveCodec()

        let restored = try CaveRun.restore(from: try codec.decodeRun(try codec.encodeRun(run)))

        var expected = run.wands[0]
        expected.flags = []
        XCTAssertEqual(restored.wands[0], expected)
    }

    func testStreamedRunCodecDropsFlagsButKeepsStatsAndSpells() throws {
        var camera = StreamedRunCamera()
        let run = try StreamedRun(seed: DailyWorld.seed, start: .corridor(depth: 2_000)) {
            camera.residency(focus: $0)
        }
        let controller = makeController(["firebolt", nil, "waterjet"], flags: allFlags,
                                        spreadDegrees: 5)
        let codec = StreamedRunCodec()

        let decoded = try codec.decode(try codec.encode(run, wands: controller))

        var expected = controller.wand
        expected.flags = []
        XCTAssertEqual(decoded.wand.wand, expected)
    }

    // MARK: - manaFree

    func testManaFreeCastsAtZeroManaIncludingModifierAndPayload() {
        var controller = makeController(["damage_plus", "trigger", "firebolt", "ice_shard"],
                                        flags: .manaFree, startingMana: 0, castDelay: 0)
        XCTAssertGreaterThan(cost("firebolt"), 0)
        XCTAssertGreaterThan(cost("ice_shard"), 0)
        XCTAssertGreaterThan(blueprint("firebolt").cooldownTicks, 0)

        let log = runSequence(&controller)

        XCTAssertEqual(ids(log), [[], [], ["firebolt"]])
        XCTAssertEqual(log[2].first?.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(log[2].first?.blueprint.damageBonus, blueprint("firebolt").damageBonus + 5)
        XCTAssertEqual(controller.manaPool.current, 0)
        XCTAssertEqual(controller.castEvents.map(\.manaCost), [0])
        XCTAssertEqual(controller.wand.slots[2]?.cooldownRemaining, blueprint("firebolt").cooldownTicks)
        XCTAssertEqual(controller.wand.slots[3]?.cooldownRemaining, blueprint("ice_shard").cooldownTicks)
    }

    func testManaFreeStaysFreeWithTheSpellEfficiencyPerk() {
        var controller = makeController(["waterjet", "ice_shard"], flags: .manaFree)
        controller.perkValues = WandPerkValues(spellEfficiency: true, quickHands: false)

        XCTAssertEqual(ids(runSequence(&controller)), [["waterjet"], [], [], [], ["ice_shard"]])
        XCTAssertEqual(controller.manaPool.current, 100)
        XCTAssertEqual(controller.castEvents.map(\.manaCost), [0, 0])
    }

    func testManaFreeFiresADrawManyWindowOnAnEmptyPool() {
        var controller = makeController(["draw_many", "waterjet", "ice_shard"], flags: .manaFree,
                                        startingMana: 0)

        XCTAssertEqual(ids(runSequence(&controller)), [["waterjet", "ice_shard"]])
        XCTAssertEqual(controller.manaPool.current, 0)
        XCTAssertEqual(controller.castEvents.map(\.manaCost), [0, 0])
    }

    func testManaFreeNeverSpendsMana() {
        var controller = makeController(["waterjet", "ice_shard"], flags: .manaFree)

        _ = runSequence(&controller)

        XCTAssertEqual(controller.manaPool.current, 100)
        XCTAssertEqual(controller.castEvents.map(\.manaCost), [0, 0])
    }

    func testWithoutManaFreeAnEmptyPoolRefusesTheCast() {
        var controller = makeController(["firebolt"], startingMana: 0)

        XCTAssertEqual(controller.tryStartCast(),
                       .insufficientMana(required: blueprint("firebolt").manaCost, available: 0))
    }

    // MARK: - noSpread

    func testNoSpreadFiresStraightWithoutADraw() {
        var controller = makeController(["firebolt"], flags: .noSpread, spreadDegrees: 40)

        let log = runSequence(&controller)

        XCTAssertEqual(log[0].map(\.aimOffset), [CellPosition(x: 0, y: 0)])
        XCTAssertEqual(controller.castEvents.map(\.direction), [CellPosition(x: 0, y: 0)])
        XCTAssertEqual(controller.saveRuntimeState().rngState, rngState(draws: 0))
        XCTAssertEqual(controller.wand.spreadDegrees, 40)
    }

    func testNoSpreadKeepsMulticastOffsets() {
        var flagged = makeController(["multicast", "firebolt"], flags: .noSpread, spreadDegrees: 40)
        var straight = makeController(["multicast", "firebolt"])

        let flaggedLog = runSequence(&flagged)

        XCTAssertEqual(flaggedLog, runSequence(&straight))
        XCTAssertTrue(flaggedLog.joined().contains { $0.aimOffset != CellPosition(x: 0, y: 0) })
        XCTAssertEqual(flagged.saveRuntimeState().rngState, rngState(draws: 3))
    }

    func testWithoutNoSpreadAFiredSpellDrawsOnce() {
        var controller = makeController(["firebolt"], spreadDegrees: 40)

        let log = runSequence(&controller)

        XCTAssertEqual(controller.saveRuntimeState().rngState, rngState(draws: 1))
        XCTAssertNotEqual(log[0].first?.aimOffset, CellPosition(x: 0, y: 0))
        XCTAssertEqual(log[0].first?.aimOffset, controller.castEvents.first?.direction)
    }

    // MARK: - alwaysCast

    func testAlwaysCastAddsAnUnmodifiedFireboltAfterTheSpell() {
        var flagged = makeController(["damage_plus", "waterjet"], flags: .alwaysCast,
                                     castDelay: 0, spreadDegrees: 40)
        var plain = makeController(["damage_plus", "waterjet"], castDelay: 0, spreadDegrees: 40)

        let flaggedLog = runSequence(&flagged)
        let plainLog = runSequence(&plain)

        let firebolt = Controller.PendingCast(blueprint: blueprint("firebolt"), slotIndex: 1)
        XCTAssertEqual(flaggedLog, [[], plainLog[1] + [firebolt]])
        XCTAssertEqual(flagged.castEvents, plain.castEvents)
        XCTAssertEqual(flagged.manaPool, plain.manaPool)
        XCTAssertEqual(flagged.saveRuntimeState(), plain.saveRuntimeState())
    }

    func testAlwaysCastAddsOneFireboltPerMulticastSlot() {
        var controller = makeController(["multicast", "waterjet"], flags: .alwaysCast, castDelay: 0)

        XCTAssertEqual(ids(runSequence(&controller)),
                       [[], ["waterjet", "waterjet", "waterjet", "firebolt"]])
    }

    func testAlwaysCastAddsNothingForAConsumedPayloadSlot() {
        var controller = makeController(["trigger", "waterjet", "ice_shard"], flags: .alwaysCast,
                                        castDelay: 0)

        let log = runSequence(&controller)

        XCTAssertEqual(ids(log), [[], ["waterjet", "firebolt"]])
        XCTAssertEqual(log[1].first?.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertNil(log[1].last?.blueprint.payloadBlueprintId)
    }

    func testAlwaysCastFollowsEachDrawManyWindowSlot() {
        var controller = makeController(["draw_many", "waterjet", "ice_shard"], flags: .alwaysCast)

        XCTAssertEqual(ids(runSequence(&controller)),
                       [["waterjet", "firebolt", "ice_shard", "firebolt"]])
    }

    func testAlwaysCastFollowsASlottedFirebolt() {
        var controller = makeController(["firebolt"], flags: .alwaysCast)

        XCTAssertEqual(ids(runSequence(&controller)), [["firebolt", "firebolt"]])
    }

    func testAlwaysCastAddsNothingForModifierSkippedOrAbortedSlots() {
        var modifier = makeController(["damage_plus"], flags: .alwaysCast)
        XCTAssertEqual(ids(runSequence(&modifier)), [[]])

        var skipped = makeController(["waterjet", "ice_shard"], flags: .alwaysCast, castDelay: 0)
        skipped.wand.slots[1]?.cooldownRemaining = 50
        XCTAssertEqual(ids(runSequence(&skipped)), [["waterjet", "firebolt"], []])

        var aborted = makeController(["waterjet", "ice_shard"], flags: .alwaysCast,
                                     startingMana: UInt8(cost("waterjet")), castDelay: 0)
        XCTAssertEqual(ids(runSequence(&aborted)), [["waterjet", "firebolt"], []])
        XCTAssertEqual(aborted.manaPool.current, 0)
    }

    // MARK: - chainCast

    func testChainCastFiresTwoSpellsInOneTickAndTheThirdAfterOneDelay() {
        var controller = makeController(["waterjet", "ice_shard", "acid_spray"], flags: .chainCast)

        XCTAssertEqual(ids(runSequence(&controller)),
                       [["waterjet", "ice_shard"], [], [], [], ["acid_spray"]])
    }

    func testChainCastPaysAndAppliesAGapModifierToTheTarget() {
        var controller = makeController(["waterjet", "double_cast", "ice_shard"], flags: .chainCast)

        XCTAssertEqual(ids(runSequence(&controller)), [["waterjet", "ice_shard", "ice_shard"]])
        XCTAssertEqual(Int(controller.manaPool.current),
                       100 - cost("waterjet") - cost("double_cast") - cost("ice_shard"))
    }

    func testChainCastConsumesADrawManyInTheGapWithoutOpeningAWindow() {
        var controller = makeController(["waterjet", "draw_many", "ice_shard", "acid_spray"],
                                        flags: .chainCast)

        XCTAssertEqual(ids(runSequence(&controller)),
                       [["waterjet", "ice_shard"], [], [], [], ["acid_spray"]])
    }

    func testChainCastReachesAcrossEmptySlots() {
        var controller = makeController(["waterjet", nil, nil, "ice_shard"], flags: .chainCast)

        XCTAssertEqual(ids(runSequence(&controller)), [["waterjet", "ice_shard"]])
    }

    func testChainCastWithoutATargetAdvancesAsWithoutTheFlag() {
        for slots in [["waterjet"], ["waterjet", "damage_plus", "heavy_shot"]] {
            var flagged = makeController(slots, flags: .chainCast)
            var plain = makeController(slots)

            XCTAssertEqual(runSequence(&flagged), runSequence(&plain), "\(slots)")
            XCTAssertEqual(flagged.saveRuntimeState(), plain.saveRuntimeState(), "\(slots)")
        }
    }

    func testChainCastDoesNotWrapPastTheLastSlot() {
        var controller = makeController(["waterjet", "ice_shard"], flags: .chainCast)
        controller.nextSlotIndex = 1

        XCTAssertEqual(ids(runSequence(&controller)), [["ice_shard"]])
    }

    func testChainCastConsumesATargetOnCooldownWithoutFiringIt() {
        var controller = makeController(["waterjet", "double_cast", "ice_shard", "acid_spray"],
                                        flags: .chainCast)
        controller.wand.slots[2]?.cooldownRemaining = 100

        XCTAssertEqual(ids(runSequence(&controller)),
                       [["waterjet"], [], [], [], ["acid_spray", "acid_spray"]])
    }

    func testChainCastUnaffordableGapModifierEndsTheSequence() {
        // Registry modifiers are free, so the gap needs one with a cost; the
        // pool still affords the target behind it.
        let costly = ProjectileBlueprint(id: "costly_modifier", name: "Costly Modifier",
                                         primaryMaterial: .magicLiquid,
                                         manaCost: UInt8(cost("ice_shard") + 1), flags: [.isModifier],
                                         footprint: SpellFootprint(id: "costly_modifier", cells: []))
        var controller = makeController(["waterjet", nil, "ice_shard"], flags: .chainCast,
                                        startingMana: UInt8(cost("waterjet") + cost("ice_shard")))
        controller.wand.slots[1] = Spell(blueprint: costly)

        XCTAssertEqual(ids(runSequence(&controller)), [["waterjet"]])
        XCTAssertEqual(controller.castState, .recharging(remaining: 10))
        XCTAssertTrue(controller.modifierQueue.isEmpty)
    }

    func testChainCastUnaffordableTargetLeavesTheFirstShotAndStartsRecharge() {
        let mana = cost("waterjet") + cost("ice_shard") - 1
        var controller = makeController(["waterjet", "ice_shard"], flags: .chainCast,
                                        startingMana: UInt8(mana))

        XCTAssertEqual(ids(runSequence(&controller)), [["waterjet"]])
        XCTAssertEqual(controller.castState, .recharging(remaining: 10))
        XCTAssertEqual(Int(controller.manaPool.current), cost("ice_shard") - 1)
    }

    func testChainCastCarrierAsFirstSpellConsumesItsPayloadAndHopsOnce() {
        var controller = makeController(
            ["trigger", "waterjet", "ice_shard", "acid_spray", "steam_cloud"],
            flags: .chainCast, castDelay: 0)

        let log = runSequence(&controller)

        XCTAssertEqual(ids(log), [[], ["waterjet", "acid_spray"], ["steam_cloud"]])
        XCTAssertEqual(log[1].first?.blueprint.payloadBlueprintId, "ice_shard")
    }

    func testChainCastCarrierAsChainedSpellConsumesItsPayloadWithoutASecondHop() {
        var controller = makeController(
            ["waterjet", "trigger", "ice_shard", "acid_spray", "steam_cloud"],
            flags: .chainCast, castDelay: 0)

        let log = runSequence(&controller)

        XCTAssertEqual(ids(log), [["waterjet", "ice_shard"], ["steam_cloud"]])
        XCTAssertEqual(log[0].last?.blueprint.payloadBlueprintId, "acid_spray")
    }

    func testChainCastDoesNotHopFromADrawManyWindow() {
        let slots = ["draw_many", "waterjet", "ice_shard", "acid_spray"]
        var flagged = makeController(slots, flags: .chainCast)
        var plain = makeController(slots)

        let log = runSequence(&flagged)

        XCTAssertEqual(ids(log), [["waterjet", "ice_shard"], [], [], [], ["acid_spray"]])
        XCTAssertEqual(log, runSequence(&plain))
    }

    func testChainCastCastsTheSameSpellsAsAnUnflaggedWand() {
        let slots = ["damage_plus", "waterjet", "multicast", "ice_shard",
                     "trigger", "acid_spray", "steam_cloud"]
        var flagged = makeController(slots, flags: .chainCast, spreadDegrees: 20)
        var plain = makeController(slots, spreadDegrees: 20)

        let flaggedLog = runSequence(&flagged)
        let plainLog = runSequence(&plain)

        XCTAssertEqual(Array(flaggedLog.joined()), Array(plainLog.joined()))
        XCTAssertLessThan(flaggedLog.count, plainLog.count)
        XCTAssertEqual(flagged.manaPool, plain.manaPool)
        XCTAssertEqual(flagged.saveRuntimeState().rngState, plain.saveRuntimeState().rngState)
    }

    // MARK: - Combined

    func testAllFlagsFollowEachChainedSpellWithAFirebolt() {
        var controller = makeController(["waterjet", "ice_shard"], flags: allFlags,
                                        startingMana: 0, spreadDegrees: 40)

        let log = runSequence(&controller)

        XCTAssertEqual(ids(log), [["waterjet", "firebolt", "ice_shard", "firebolt"]])
        XCTAssertTrue(log[0].allSatisfy { $0.aimOffset == CellPosition(x: 0, y: 0) })
        XCTAssertEqual(controller.saveRuntimeState().rngState, rngState(draws: 0))
    }

    func testSameSeedAndPartsReplayIdentically() {
        let slots = ["multicast", "waterjet", "ice_shard", "divide_by", "firebolt"]
        for flags: WandPartFlags in [allFlags, [.alwaysCast, .chainCast]] {
            let make = { () -> Controller in
                var wand = WandComposer.composeWand(parts: self.parts(core: flags), baseSeed: 99)
                for (index, id) in slots.enumerated() where index < wand.capacity {
                    wand.slots[index] = Spell(blueprint: self.blueprint(id))
                }
                return WandController(wand: wand,
                                      manaPool: ManaPool(maximum: wand.manaMax,
                                                         regenerationPerTick: wand.manaRegenPerTick,
                                                         startingMana: wand.manaMax),
                                      seed: 99, wandIndex: 0)
            }
            var first = make()
            var second = make()

            var castCount = 0
            for tick in 0..<400 {
                XCTAssertEqual(first.tryStartCast(), second.tryStartCast(), "tick \(tick)")
                let casts = first.tick()
                XCTAssertEqual(casts, second.tick(), "tick \(tick)")
                XCTAssertEqual(first.drainCastEvents(), second.drainCastEvents(), "tick \(tick)")
                XCTAssertEqual(first.saveRuntimeState(), second.saveRuntimeState(), "tick \(tick)")
                castCount += casts.count
            }
            XCTAssertGreaterThan(castCount, 20, "flags \(flags.rawValue)")
        }
    }

    func testUnflaggedWandCastsOneSpellPerStep() {
        var controller = makeController(["waterjet", "ice_shard"], spreadDegrees: 40)

        let log = runSequence(&controller)

        XCTAssertEqual(ids(log), [["waterjet"], [], [], [], ["ice_shard"]])
        XCTAssertEqual(Int(controller.manaPool.current), 100 - cost("waterjet") - cost("ice_shard"))
        XCTAssertEqual(controller.saveRuntimeState().rngState, rngState(draws: 2))
        XCTAssertEqual(log.joined().map(\.aimOffset), controller.castEvents.map(\.direction))
    }
}
