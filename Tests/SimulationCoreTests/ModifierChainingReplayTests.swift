import XCTest
@testable import SimulationCore

/// A combined modifier chain, `damage_plus` + a `trigger` carrier + two payload hops at the
/// `maxPayloadDepth` cap, plain and inside a `draw_many` window, replays bit-identically
/// through `WandController` and `Simulation`.
final class ModifierChainingReplayTests: XCTestCase {

    private typealias Controller = WandController

    private static let replayTicks = 200

    /// `damage_plus` and a three-spell trigger chain; the third hop is dropped by the depth cap.
    private static let plainLayout = ["damage_plus", "trigger", "firebolt", "trigger",
                                      "golden_touch", "trigger", "waterjet", "ice_shard"]
    /// The same chain behind a `draw_many` window (a wand holds at most eight slots).
    private static let drawManyLayout = ["damage_plus", "draw_many", "trigger", "firebolt",
                                         "trigger", "golden_touch", "trigger", "waterjet"]

    /// A two-hop chain with a stat modifier in each payload's gap.
    private static let gapModifierLayout = ["trigger", "firebolt", "trigger", "damage_plus",
                                            "golden_touch", "speed_up", "waterjet"]

    // MARK: - Helpers

    /// Starts a sequence and ticks until the wand is idle again.
    private func runSequence(_ controller: inout Controller) -> [Controller.PendingCast] {
        XCTAssertEqual(controller.tryStartCast(), .started)
        var casts: [Controller.PendingCast] = []
        for _ in 0..<20 {
            casts.append(contentsOf: controller.tick())
            if controller.isIdle { break }
        }
        XCTAssertTrue(controller.isIdle, "sequence ends")
        return casts
    }

    private func blueprint(_ id: String) -> ProjectileBlueprint {
        RecipeRegistry.blueprintById[id]!
    }

    /// A wand of the given slot ids. Mana regenerates `manaRegenPerTick` per tick.
    private func makeController(_ ids: [String?],
                                startingMana: UInt8 = 100,
                                manaRegenPerTick: UInt8 = 0,
                                castDelay: Int = 0,
                                recharge: Int = 0,
                                spreadDegrees: Int = 0,
                                seed: UInt64 = 1) -> Controller {
        let wand = Wand(slots: ids.map { $0.map { Spell(blueprint: blueprint($0)) } },
                        capacity: ids.count,
                        castDelayTicks: castDelay, rechargeTimeTicks: recharge,
                        manaMax: 255, manaRegenPerTick: manaRegenPerTick,
                        spreadDegrees: spreadDegrees)
        return Controller(wand: wand,
                          manaPool: ManaPool(maximum: 255, regenerationPerTick: manaRegenPerTick,
                                             startingMana: startingMana),
                          seed: seed, wandIndex: 0)
    }

    /// The payload state of one projectile entity (`ProjectileEntity` is not `Equatable`).
    private struct EntityTrace: Equatable {
        let id: UInt64
        let blueprintId: String
        let damageBonus: Int
        let maxSpeed: ProjectileSpeed
        let payloadTrigger: PayloadTrigger?
        let payloadBlueprintId: String?
        let payloadModifiers: [StatModifier]
        let nestedPayloads: [PayloadLink]
        let payloadDepth: UInt8
        let payloadFired: Bool

        init(_ entity: ProjectileEntity) {
            id = entity.id
            blueprintId = entity.blueprintId
            damageBonus = entity.damageBonus
            maxSpeed = entity.maxSpeed
            payloadTrigger = entity.payloadTrigger
            payloadBlueprintId = entity.payloadBlueprintId
            payloadModifiers = entity.payloadModifiers
            nestedPayloads = entity.nestedPayloads
            payloadDepth = entity.payloadDepth
            payloadFired = entity.payloadFired
        }
    }

    private struct CastRecord: Equatable {
        let tick: Int
        let cast: Controller.PendingCast
    }

    private struct ChainReplay {
        var snapshots: [SimulationSnapshot] = []
        var entityTraces: [[EntityTrace]] = []
        var casts: [CastRecord] = []
        var finalRng = SplitMix64(seed: 0)

        /// Every entity trace of the replay, over all ticks.
        var allTraces: [EntityTrace] { entityTraces.flatMap { $0 } }

        func traces(_ blueprintId: String) -> [EntityTrace] {
            allTraces.filter { $0.blueprintId == blueprintId }
        }

        func distinctIds(_ blueprintId: String) -> Set<UInt64> {
            Set(traces(blueprintId).map(\.id))
        }
    }

    /// Casts the wand on a loop for `replayTicks` ticks and spawns each cast toward two walls.
    private func replay(_ layout: [String], wandSeed: UInt64) throws -> ChainReplay {
        var sim = Simulation(seed: 5)
        for y in -6...6 {
            sim.set(.solid, at: CellPosition(x: 10, y: y))
            sim.set(.solid, at: CellPosition(x: 20, y: y))
        }
        var controller = makeController(layout, startingMana: 100, manaRegenPerTick: 1,
                                        castDelay: 0, recharge: 60, spreadDegrees: 10, seed: wandSeed)
        var result = ChainReplay()
        for tick in 1...Self.replayTicks {
            if controller.isIdle {
                _ = controller.tryStartCast()
            }
            for cast in controller.tick() {
                result.casts.append(CastRecord(tick: tick, cast: cast))
                _ = sim.spawnProjectile(blueprint: cast.blueprint, origin: CellPosition(x: 0, y: 0),
                                        target: CellPosition(x: 40 + cast.aimOffset.x, y: cast.aimOffset.y),
                                        owner: .player)
            }
            try sim.advance()
            result.snapshots.append(sim.snapshot)
            result.entityTraces.append(sim.projectiles.map(EntityTrace.init))
        }
        result.finalRng = controller.rng
        return result
    }

    private func assertBitIdentical(_ first: ChainReplay, _ second: ChainReplay,
                                    file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(first.snapshots.count, Self.replayTicks, file: file, line: line)
        XCTAssertEqual(second.snapshots.count, Self.replayTicks, file: file, line: line)
        XCTAssertEqual(first.entityTraces.count, Self.replayTicks, file: file, line: line)
        XCTAssertEqual(second.entityTraces.count, Self.replayTicks, file: file, line: line)
        XCTAssertEqual(first.casts, second.casts, "casts", file: file, line: line)
        XCTAssertEqual(first.finalRng, second.finalRng, "final wand rng", file: file, line: line)
        for (index, (firstSnapshot, secondSnapshot)) in zip(first.snapshots, second.snapshots).enumerated() {
            let tick = index + 1
            XCTAssertEqual(first.entityTraces[index], second.entityTraces[index],
                           "entity payload state at tick \(tick)", file: file, line: line)
            XCTAssertEqual(firstSnapshot.projectiles, secondSnapshot.projectiles,
                           "projectiles at tick \(tick)", file: file, line: line)
            XCTAssertEqual(firstSnapshot.digest, secondSnapshot.digest,
                           "digest at tick \(tick)", file: file, line: line)
            XCTAssertEqual(firstSnapshot, secondSnapshot, "snapshot at tick \(tick)", file: file, line: line)
        }
    }

    /// Another wand seed changes the spread draws, hence the casts and the final rng.
    private func assertOtherSeedDiverges(from first: ChainReplay, layout: [String],
                                         file: StaticString = #filePath, line: UInt = #line) throws {
        let other = try replay(layout, wandSeed: 6)
        XCTAssertNotEqual(other.finalRng, first.finalRng, "another wand seed draws a different rng",
                          file: file, line: line)
        XCTAssertNotEqual(other.casts, first.casts, "another wand seed aims differently",
                          file: file, line: line)
    }

    /// The carrier cast: damage bonus, trigger and the chain truncated at the depth cap.
    private func assertCarrierChain(_ record: CastRecord, slotIndex: Int,
                                    file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(record.cast.slotIndex, slotIndex, file: file, line: line)
        let carrier = record.cast.blueprint
        XCTAssertEqual(carrier.id, "firebolt", file: file, line: line)
        XCTAssertEqual(carrier.damageBonus, 5, file: file, line: line)
        XCTAssertEqual(carrier.payloadTrigger, .onImpact, file: file, line: line)
        XCTAssertEqual(carrier.payloadBlueprintId, "golden_touch", file: file, line: line)
        XCTAssertEqual(carrier.nestedPayloads, [PayloadLink(trigger: .onImpact, blueprintId: "waterjet")],
                       "the third hop is dropped by the depth cap", file: file, line: line)
    }

    /// The entities each hop spawns: one level lower, nothing past the cap.
    private func assertChainEntities(_ run: ChainReplay,
                                     file: StaticString = #filePath, line: UInt = #line) {
        let firebolts = run.traces("firebolt")
        XCTAssertFalse(firebolts.isEmpty, file: file, line: line)
        XCTAssertTrue(firebolts.allSatisfy { $0.damageBonus == 5 && $0.payloadDepth == 2 },
                      "the carrier holds the damage bonus and the whole chain", file: file, line: line)
        XCTAssertEqual(run.distinctIds("firebolt").count, 4, "one firebolt per cast", file: file, line: line)

        let golden = run.traces("golden_touch")
        XCTAssertFalse(golden.isEmpty, "the carrier releases its payload", file: file, line: line)
        XCTAssertTrue(golden.allSatisfy {
            $0.payloadDepth == 1 && $0.payloadTrigger == .onImpact
                && $0.payloadBlueprintId == "waterjet" && $0.nestedPayloads.isEmpty
        }, "the first hop carries one level less", file: file, line: line)

        let waterjet = run.traces("waterjet")
        XCTAssertFalse(waterjet.isEmpty, "the first hop releases the second", file: file, line: line)
        XCTAssertTrue(waterjet.allSatisfy {
            $0.payloadDepth == 0 && $0.payloadBlueprintId == nil
        }, "the second hop carries nothing and releases nothing", file: file, line: line)
    }

    // MARK: - Replay

    func testDamagePlusTriggerChainReplaysBitIdentically() throws {
        let first = try replay(Self.plainLayout, wandSeed: 5)
        let second = try replay(Self.plainLayout, wandSeed: 5)

        let expectedIds = ["firebolt", "ice_shard"]
        XCTAssertEqual(first.casts.map(\.cast.blueprint.id), Array([[String]](repeating: expectedIds, count: 4).joined()))
        XCTAssertEqual(first.casts.map(\.tick), [3, 4, 67, 68, 131, 132, 195, 196])
        let carriers = first.casts.filter { $0.cast.blueprint.id == "firebolt" }
        XCTAssertEqual(carriers.count, 4)
        for record in carriers {
            assertCarrierChain(record, slotIndex: 2)
        }
        let plain = first.casts.filter { $0.cast.blueprint.id == "ice_shard" }
        XCTAssertEqual(plain.count, 4)
        for record in plain {
            XCTAssertEqual(record.cast.slotIndex, 7)
            XCTAssertEqual(record.cast.blueprint.damageBonus, 0)
            XCTAssertNil(record.cast.blueprint.payloadTrigger)
        }

        assertChainEntities(first)
        XCTAssertEqual(first.distinctIds("ice_shard").count, 4, "one ice_shard per cast")

        assertBitIdentical(first, second)
        try assertOtherSeedDiverges(from: first, layout: Self.plainLayout)
    }

    func testDrawManyTriggerChainReplaysBitIdentically() throws {
        let first = try replay(Self.drawManyLayout, wandSeed: 5)
        let second = try replay(Self.drawManyLayout, wandSeed: 5)

        XCTAssertEqual(first.casts.map(\.cast.blueprint.id), Array(repeating: "firebolt", count: 4))
        XCTAssertEqual(first.casts.map(\.tick), [2, 64, 126, 188],
                       "the window resolves the trigger and the carrier in one tick")
        for record in first.casts {
            assertCarrierChain(record, slotIndex: 3)
        }

        assertChainEntities(first)

        assertBitIdentical(first, second)
        try assertOtherSeedDiverges(from: first, layout: Self.drawManyLayout)
    }

    func testGapStatModifiersReplayBitIdentically() throws {
        let first = try replay(Self.gapModifierLayout, wandSeed: 5)
        let second = try replay(Self.gapModifierLayout, wandSeed: 5)

        let goldenBonus = blueprint("golden_touch").damageBonus + 5
        let golden = first.traces("golden_touch")
        XCTAssertFalse(golden.isEmpty, "the carrier releases its payload")
        XCTAssertTrue(golden.allSatisfy { $0.damageBonus == goldenBonus }, "damage_plus reaches the first hop")
        let waterjet = first.traces("waterjet")
        XCTAssertFalse(waterjet.isEmpty, "the first hop releases the second")
        XCTAssertTrue(waterjet.allSatisfy { $0.maxSpeed == 2048 }, "speed_up reaches the second hop")

        assertBitIdentical(first, second)
        try assertOtherSeedDiverges(from: first, layout: Self.gapModifierLayout)
    }

    func testGapStatModifiersDrawNothing() {
        var modified = makeController(Self.gapModifierLayout, spreadDegrees: 10, seed: 5)
        var control = makeController(["trigger", "firebolt", "trigger", "golden_touch", "waterjet"],
                                     spreadDegrees: 10, seed: 5)
        XCTAssertEqual(runSequence(&modified).map(\.blueprint.id), ["firebolt"])
        XCTAssertEqual(runSequence(&control).map(\.blueprint.id), ["firebolt"])
        XCTAssertEqual(modified.rng, control.rng)
    }
}
