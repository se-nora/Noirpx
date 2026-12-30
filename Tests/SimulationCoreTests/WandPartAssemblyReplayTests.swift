@testable import SimulationCore
import XCTest
import WorldTestSupport

/// Replays held casting on wands assembled from parts: the same parts replay
/// identically, and changing one part's tier changes how the wand casts.
/// Only the controller advances; the world never does.
final class WandPartAssemblyReplayTests: XCTestCase {
    private let seeds = DailyWorld.seeds
    private let windowTicks = 360
    private let spellId = "firebolt"   // mana 10, cooldown 30

    private struct Shot: Equatable {
        let tick, sequence: Int
        let spellId: String
        let aimOffset: CellPosition
        let manaCost, manaAfter: Int
    }

    private struct CastLog: Equatable {
        var shots: [Shot] = []
        var manaByTick: [Int] = []

        var firstSequence: [Shot] { shots.filter { $0.sequence == 0 } }
        /// Tick deltas of neighbouring shots in the same sequence.
        var castGaps: [Int] { gaps(sameSequence: true) }
        /// Tick deltas of neighbouring shots in different sequences.
        var rechargeGaps: [Int] { gaps(sameSequence: false) }

        private func gaps(sameSequence: Bool) -> [Int] {
            zip(shots, shots.dropFirst())
                .filter { ($0.sequence == $1.sequence) == sameSequence }
                .map { $1.tick - $0.tick }
        }
    }

    // MARK: - Tests

    func testSamePartsSameSeedIdenticalCastLog() throws {
        for seed in seeds {
            for tier: UInt8 in 0...2 {
                let first = try assembledRun(seed: seed, core: tier, grip: tier, emitter: tier)
                let second = try assembledRun(seed: seed, core: tier, grip: tier, emitter: tier)
                let message = "seed \(seed), tier \(tier)"

                XCTAssertEqual(first.wands[0], second.wands[0], message)
                XCTAssertEqual(castLog(controller(for: first), seed: seed),
                               castLog(controller(for: second), seed: seed), message)
            }
        }
    }

    func testCoreTierChangesShotsPerSequence() throws {
        for seed in seeds {
            let low = try assembledRun(seed: seed, core: 0)
            let high = try assembledRun(seed: seed, core: 2)
            let lowLog = castLog(controller(for: low), seed: seed)
            let highLog = castLog(controller(for: high), seed: seed)
            let message = "seed \(seed)"

            XCTAssertGreaterThan(high.wands[0].capacity, low.wands[0].capacity, message)
            XCTAssertGreaterThan(high.wands[0].manaMax, low.wands[0].manaMax, message)
            XCTAssertEqual(high.wands[0].castDelayTicks, low.wands[0].castDelayTicks, message)
            XCTAssertEqual(high.wands[0].rechargeTimeTicks, low.wands[0].rechargeTimeTicks, message)
            XCTAssertEqual(lowLog.firstSequence.count, low.wands[0].capacity, message)
            XCTAssertEqual(highLog.firstSequence.count, high.wands[0].capacity, message)
            XCTAssertGreaterThan(highLog.firstSequence.count, lowLog.firstSequence.count, message)
            XCTAssertGreaterThan(highLog.firstSequence.reduce(0) { $0 + $1.manaCost },
                                 lowLog.firstSequence.reduce(0) { $0 + $1.manaCost }, message)
        }
    }

    func testGripTierChangesCastTiming() throws {
        for seed in seeds {
            let low = try assembledRun(seed: seed, grip: 0)
            let high = try assembledRun(seed: seed, grip: 2)
            let lowLog = castLog(controller(for: low), seed: seed)
            let highLog = castLog(controller(for: high), seed: seed)
            let message = "seed \(seed)"

            XCTAssertEqual(high.wands[0].capacity, low.wands[0].capacity, message)
            XCTAssertLessThan(try XCTUnwrap(highLog.castGaps.max(), message),
                              try XCTUnwrap(lowLog.castGaps.min(), message), message)
            XCTAssertLessThan(try XCTUnwrap(highLog.rechargeGaps.max(), message),
                              try XCTUnwrap(lowLog.rechargeGaps.min(), message), message)
            XCTAssertGreaterThan(highLog.shots.count, lowLog.shots.count, message)
            // Mana never limits either wand, so the gaps are pure timing.
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(lowLog.manaByTick.min(), message), 10, message)
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(highLog.manaByTick.min(), message), 10, message)
        }
    }

    func testEmitterTierChangesAimAndRegen() throws {
        for seed in seeds {
            let low = try assembledRun(seed: seed, emitter: 0)
            let high = try assembledRun(seed: seed, emitter: 2)
            let lowLog = castLog(controller(for: low), seed: seed)
            let highLog = castLog(controller(for: high), seed: seed)
            let message = "seed \(seed)"

            XCTAssertGreaterThanOrEqual(try XCTUnwrap(lowLog.manaByTick.min(), message), 10, message)
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(highLog.manaByTick.min(), message), 10, message)
            XCTAssertEqual(highLog.shots.map(\.tick), lowLog.shots.map(\.tick), message)
            XCTAssertNotEqual(highLog.shots.map(\.aimOffset), lowLog.shots.map(\.aimOffset), message)
            XCTAssertLessThan(high.wands[0].spreadDegrees, low.wands[0].spreadDegrees, message)
            // Tick 0 fires from a full pool; tick 1 only regenerates.
            XCTAssertGreaterThan(highLog.manaByTick[1] - highLog.manaByTick[0],
                                 lowLog.manaByTick[1] - lowLog.manaByTick[0], message)
        }
    }

    func testCastDifferenceSurvivesSaveLoad() throws {
        for seed in seeds {
            var restoredLogs: [CastLog] = []
            for tier: UInt8 in [0, 2] {
                let run = try assembledRun(seed: seed, core: tier, grip: tier, emitter: tier)
                let loaded = try savedAndLoaded(run)
                let restoredLog = castLog(loaded.controller, seed: seed)
                let message = "seed \(seed), tier \(tier)"

                XCTAssertEqual(loaded.run.wands[0], run.wands[0], message)
                XCTAssertEqual(restoredLog, castLog(controller(for: run), seed: seed), message)
                restoredLogs.append(restoredLog)
            }
            let message = "seed \(seed)"

            XCTAssertNotEqual(restoredLogs[0], restoredLogs[1], message)
            XCTAssertGreaterThan(restoredLogs[1].firstSequence.count,
                                 restoredLogs[0].firstSequence.count, message)
        }
    }

    // MARK: - Helpers

    private func part(_ type: WandPartType, tier: UInt8) -> WandPart {
        // The id seeds the part's variance, so it stays the same at every tier.
        WandPart(partType: type, tier: tier, partId: String(describing: type))
    }

    /// A sanctuary run whose active wand was assembled from parts of the given
    /// tiers and filled with `spellId`.
    private func assembledRun(seed: UInt64, core: UInt8 = 0, grip: UInt8 = 0,
                              emitter: UInt8 = 0) throws -> CaveRun {
        let message = "seed \(seed)"
        var levelRun = try CaveRun(seed: seed, width: 128, height: 64)
        XCTAssertTrue(levelRun.requestLevelComplete(), message)
        var run = try XCTUnwrap(levelRun.nextLevel(unlockedSpellIds: []), message)

        let parts = [part(.core, tier: core), part(.grip, tier: grip), part(.emitter, tier: emitter)]
        run.testSetCarriedParts(parts)
        XCTAssertEqual(run.assembleWand(coreId: parts[0].partId, gripId: parts[1].partId,
                                        emitterId: parts[2].partId), .assembled, message)

        let spell = Spell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById[spellId], message))
        let slots: [Spell?] = Array(repeating: spell, count: run.wands[0].capacity)
        XCTAssertEqual(run.commitActiveWandSlots(slots), .applied, message)
        return run
    }

    /// A controller built as the host's load path builds one.
    private func controller(for run: CaveRun, wandIndex: Int = 0) -> WandController {
        let wand = run.wands[wandIndex]
        var controller = WandController(
            wand: wand,
            manaPool: ManaPool(maximum: wand.manaMax,
                               regenerationPerTick: wand.manaRegenPerTick,
                               startingMana: wand.manaMax),
            seed: run.seed,
            wandIndex: wandIndex
        )
        controller.perkValues = run.wandPerkValues
        return controller
    }

    /// Holds cast for `windowTicks`, starting then ticking as the host does.
    private func castLog(_ controller: WandController, seed: UInt64) -> CastLog {
        var controller = controller
        var log = CastLog()
        var sequence = -1
        for tick in 0..<windowTicks {
            if controller.tryStartCast() == .started {
                sequence += 1
            }
            let casts = controller.tick()
            let events = controller.drainCastEvents()
            XCTAssertEqual(casts.count, events.count, "seed \(seed), tick \(tick)")
            for (cast, event) in zip(casts, events) {
                log.shots.append(Shot(tick: tick, sequence: sequence, spellId: event.spellId,
                                      aimOffset: cast.aimOffset, manaCost: Int(event.manaCost),
                                      manaAfter: Int(controller.manaPool.current)))
            }
            log.manaByTick.append(Int(controller.manaPool.current))
        }
        XCTAssertGreaterThanOrEqual(log.shots.count, 10, "seed \(seed)")
        return log
    }

    /// Saves every wand's runtime state and loads it as the host does.
    private func savedAndLoaded(_ run: CaveRun) throws -> (run: CaveRun, controller: WandController) {
        let message = "seed \(run.seed)"
        let runtimes = run.wands.indices.map { controller(for: run, wandIndex: $0).saveRuntimeState() }
        let state = try XCTUnwrap(run.makeSaveState(wandRuntime: runtimes), message)
        let codec = SaveCodec()
        let decoded = try codec.decodeRun(try codec.encodeRun(state))
        let restored = try CaveRun.restore(from: decoded)

        var restoredController = controller(for: restored)
        restoredController.restoreRuntimeState(try XCTUnwrap(decoded.wandRuntimes.first, message))
        return (restored, restoredController)
    }
}
