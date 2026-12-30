/// `StartingRunCache`: which requests hit, what a stored run shares with the
/// runs it hands out, and that a served run plays like a generated one.
import Dispatch
import Foundation
@testable import SimulationCore
import Synchronization
import WorldTestSupport
import XCTest

extension CaveRun {
    /// Whether this run is a copy of the run `other` was copied from, rather
    /// than generated on its own: untouched copies share the storage of their
    /// arrays. Both runs are alive here, so equal addresses mean one storage.
    func isCopy(of other: CaveRun) -> Bool {
        wands.withUnsafeBufferPointer { mine in
            other.wands.withUnsafeBufferPointer { mine.baseAddress == $0.baseAddress }
        }
    }
}

final class StartingRunCacheTests: XCTestCase {
    private typealias Inputs = StartingRunCache.Inputs

    private static let seeds = DailyWorld.seeds
    private static let seed = seeds[0]

    private final class EventLog: Sendable {
        private let log = Mutex<[SimulationProgress]>([])

        var events: [SimulationProgress] { log.withLock { $0 } }

        func append(_ event: SimulationProgress) {
            log.withLock { $0.append(event) }
        }
    }

    // MARK: - Helpers

    /// The inputs of a level 1 run of 128x64 cells, the smallest world a run is verified for.
    private func smallInputs(seed: UInt64 = StartingRunCacheTests.seed, level: Int = 1,
                             modifiers: RunModifiers = .none) -> Inputs {
        Inputs(seed: seed, width: 128, height: 64, level: level,
               biomeConfig: CaveBiomeRoster.config(forLevel: level, height: 64),
               modifiers: modifiers, schedule: .singleWorker)
    }

    private func request(_ cache: StartingRunCache, _ inputs: Inputs, skipCache: Bool = false) throws -> CaveRun {
        try cache.run(seed: inputs.seed, width: inputs.width, height: inputs.height, level: inputs.level,
                      biomeConfig: inputs.biomeConfig, modifiers: inputs.modifiers, schedule: inputs.schedule,
                      skipCache: skipCache)
    }

    /// Walks, jumps, holds the jump and sets off a blast beside the character
    /// every 30 ticks. Returns the session digest after every tick.
    private func drive(_ run: inout CaveRun, ticks: Int) throws -> [UInt64] {
        var digests: [UInt64] = []
        for tick in 0..<ticks {
            let phase = tick / 40 % 4
            let horizontal = phase == 0 ? 1 : phase == 2 ? -1 : 0
            if tick % 30 == 10 {
                let center = CellPosition(x: run.character.position.x + 12, y: run.character.position.y)
                _ = try run.enqueuePaintedBlast(center: center, radius: 5)
            }
            try run.advance(input: CharacterInput(horizontal: horizontal, jump: tick.isMultiple(of: 50),
                                                  heldJump: phase == 1))
            digests.append(run.sessionDigest)
        }
        return digests
    }

    private func saveState(of run: CaveRun) throws -> RunSaveState {
        let wandRuntimes = run.wands.indices.map { index in
            WandController(wand: run.wands[index], manaPool: ManaPool(),
                           seed: run.seed, wandIndex: index).saveRuntimeState()
        }
        return try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntimes))
    }

    private func assertSameState(_ run: CaveRun, _ control: CaveRun, _ label: String,
                                 file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(run.sessionDigest, control.sessionDigest, label, file: file, line: line)
        XCTAssertEqual(run.simulation.snapshot.digest, control.simulation.snapshot.digest, label, file: file, line: line)
        XCTAssertTrue(try saveState(of: run) == saveState(of: control), "\(label): save states differ",
                      file: file, line: line)
    }

    // MARK: - What is kept

    func testEleventhRunDropsTheLeastRecentlyUsedOfTen() throws {
        let cache = StartingRunCache()
        let inputs = [RunModifiers.none, .pacifist].flatMap { modifiers in
            Self.seeds.map { smallInputs(seed: $0, modifiers: modifiers) }
        }
        XCTAssertEqual(inputs.count, 10)
        let stored = try inputs.map { try request(cache, $0) }
        XCTAssertTrue(try request(cache, inputs[0]).isCopy(of: stored[0]), "ten runs fit; this hit is a use")

        let eleventh = try request(cache, smallInputs(level: 2))
        for index in [0] + Array(2..<10) {
            XCTAssertTrue(try request(cache, inputs[index]).isCopy(of: stored[index]), "input \(index) stays")
        }
        XCTAssertTrue(try request(cache, smallInputs(level: 2)).isCopy(of: eleventh))
        XCTAssertFalse(try request(cache, inputs[1]).isCopy(of: stored[1]), "input 1 was the least recently used")
    }

    func testSkipCacheNeitherReadsNorStoresNorCountsAsAUse() throws {
        let cache = StartingRunCache(capacity: 2)
        let inputs = (0..<3).map { smallInputs(seed: Self.seeds[$0]) }
        let skipped = try request(cache, inputs[0], skipCache: true)
        let first = try request(cache, inputs[0])
        XCTAssertFalse(first.isCopy(of: skipped), "a skipped run is not stored")
        let second = try request(cache, inputs[1])

        XCTAssertFalse(try request(cache, inputs[0], skipCache: true).isCopy(of: first), "the stored run is not read")
        let third = try request(cache, inputs[2])
        XCTAssertTrue(try request(cache, inputs[1]).isCopy(of: second))
        XCTAssertTrue(try request(cache, inputs[2]).isCopy(of: third))
        XCTAssertFalse(try request(cache, inputs[0]).isCopy(of: first), "the skipped request was no use of input 0")
    }

    // MARK: - Key

    func testChangingAnySingleInputMisses() throws {
        let cache = StartingRunCache()
        let base = Inputs(seed: Self.seed, width: 128, height: 64, level: 1,
                          biomeConfig: CaveBiomeRoster.config(forLevel: 1, height: 64),
                          modifiers: .none, schedule: .singleWorker)
        let config = base.biomeConfig
        let variants: [(field: String, inputs: Inputs)] = [
            ("seed", Inputs(seed: Self.seeds[1], width: 128, height: 64, level: 1,
                            biomeConfig: config, modifiers: .none, schedule: .singleWorker)),
            ("width", Inputs(seed: Self.seed, width: 256, height: 64, level: 1,
                             biomeConfig: config, modifiers: .none, schedule: .singleWorker)),
            ("height", Inputs(seed: Self.seed, width: 128, height: 128, level: 1,
                              biomeConfig: config, modifiers: .none, schedule: .singleWorker)),
            ("level", Inputs(seed: Self.seed, width: 128, height: 64, level: 2,
                             biomeConfig: config, modifiers: .none, schedule: .singleWorker)),
            ("biomeConfig", Inputs(seed: Self.seed, width: 128, height: 64, level: 1,
                                   biomeConfig: CaveBiomeRoster.config(forLevel: 2, height: 64),
                                   modifiers: .none, schedule: .singleWorker)),
            ("modifiers", Inputs(seed: Self.seed, width: 128, height: 64, level: 1,
                                 biomeConfig: config, modifiers: .pacifist, schedule: .singleWorker)),
            ("schedule", Inputs(seed: Self.seed, width: 128, height: 64, level: 1,
                                biomeConfig: config, modifiers: .none, schedule: try .phased(workers: 2)))
        ]
        XCTAssertEqual(variants.map(\.field), Mirror(reflecting: base).children.map { $0.label ?? "" },
                       "a new input needs a variant here")

        var stored = [try request(cache, base)]
        for variant in variants {
            let run = try request(cache, variant.inputs)
            XCTAssertFalse(stored.contains { run.isCopy(of: $0) }, "\(variant.field) alone must miss")
            stored.append(run)
        }
        for (inputs, run) in zip([base] + variants.map(\.inputs), stored) {
            XCTAssertTrue(try request(cache, inputs).isCopy(of: run), "every request repeated unchanged hits")
        }
    }

    func testNoConfigSharesTheEntryOfTheLevelsRosterConfig() throws {
        let cache = StartingRunCache()
        for level in [1, 2] {
            let implicit = try cache.run(seed: Self.seed, width: 128, height: 64, level: level)
            XCTAssertTrue(try request(cache, smallInputs(level: level)).isCopy(of: implicit), "level \(level)")
        }
    }

    func testOnePhasedWorkerSharesTheEntryOfTheSingleWorker() throws {
        let cache = StartingRunCache()
        let single = try cache.run(seed: Self.seed, width: 128, height: 64, schedule: .singleWorker)
        XCTAssertTrue(try cache.run(seed: Self.seed, width: 128, height: 64, schedule: .phased(workers: 1)).isCopy(of: single))
    }

    // MARK: - A served run plays like a generated one

    func testServedRunMatchesAGeneratedRunFor300Ticks() throws {
        let configurations: [(width: Int, height: Int, level: Int, modifiers: RunModifiers, workers: Int)] = [
            (256, 128, 1, .none, 1),
            (256, 128, 2, .pacifist, 2),
            (512, 256, 5, .none, 1),
            (1024, 512, CaveRun.bossLevel, .none, 2),
            (256, 128, 1, [.hardcore, .pacifist], 1),
            (1024, 512, 1, .none, 2)
        ]
        for (width, height, level, modifiers, workers) in configurations {
            let label = "seed \(Self.seed) \(width)x\(height) level \(level) modifiers \(modifiers.rawValue) workers \(workers)"
            let schedule = try SimulationSchedule.phased(workers: workers)
            let cache = StartingRunCache()
            func request() throws -> CaveRun {
                try cache.run(seed: Self.seed, width: width, height: height, level: level,
                              modifiers: modifiers, schedule: schedule)
            }
            let generated = try request()
            var served = try request()
            XCTAssertTrue(served.isCopy(of: generated), "\(label): the second request must hit")
            var control = try CaveRun(seed: Self.seed, width: width, height: height, level: level,
                                      modifiers: modifiers, schedule: schedule)
            XCTAssertEqual(served.sessionDigest, control.sessionDigest, "\(label) at the start")

            let servedDigests = try drive(&served, ticks: 300)
            let controlDigests = try drive(&control, ticks: 300)
            XCTAssertNil(zip(servedDigests, controlDigests).enumerated().first { $0.element.0 != $0.element.1 }?.offset,
                         "\(label) differs at this tick")
            XCTAssertGreaterThan(Set(controlDigests).count, 1, "\(label): the script must change the run")
            if !modifiers.contains(.hardcore) {
                XCTAssertTrue(try saveState(of: served) == saveState(of: control), "\(label): save states differ")
            }
        }
    }

    // MARK: - Detachment

    func testChangingAServedRunLeavesOtherCopiesAndTheStoredRunAlone() throws {
        let cache = StartingRunCache()
        func request() throws -> CaveRun { try cache.run(seed: Self.seed, width: 256, height: 128) }
        let generated = try request()
        var changed = try request()
        var other = try request()
        var control = try CaveRun(seed: Self.seed, width: 256, height: 128)
        XCTAssertTrue(changed.isCopy(of: generated))
        XCTAssertTrue(other.isCopy(of: generated))

        _ = changed.simulation.snapshot
        try changed.paint(.solid, at: CellPosition(x: changed.world.spawn.x + 20, y: changed.world.spawn.y))
        _ = try drive(&changed, ticks: 60)
        XCTAssertNotEqual(changed.sessionDigest, control.sessionDigest)

        var later = try request()
        XCTAssertTrue(later.isCopy(of: generated))
        try assertSameState(other, control, "copy taken before the change")
        try assertSameState(later, control, "copy taken after the change")
        let expected = try drive(&control, ticks: 60)
        XCTAssertEqual(try drive(&other, ticks: 60), expected)
        XCTAssertEqual(try drive(&later, ticks: 60), expected)
        try assertSameState(other, control, "earlier copy after 60 ticks")
        try assertSameState(later, control, "later copy after 60 ticks")
    }

    func testChangingTheRunOfAMissLeavesTheStoredRunAlone() throws {
        let cache = StartingRunCache()
        var generated = try cache.run(seed: Self.seed, width: 256, height: 128)
        let untouched = generated
        _ = generated.simulation.snapshot
        try generated.paint(.solid, at: CellPosition(x: generated.world.spawn.x + 20, y: generated.world.spawn.y))
        _ = try drive(&generated, ticks: 60)

        var served = try cache.run(seed: Self.seed, width: 256, height: 128)
        XCTAssertTrue(served.isCopy(of: untouched))
        var control = try CaveRun(seed: Self.seed, width: 256, height: 128)
        XCTAssertNotEqual(generated.sessionDigest, control.sessionDigest)
        try assertSameState(served, control, "served after the miss was changed")
        XCTAssertEqual(try drive(&served, ticks: 60), try drive(&control, ticks: 60))
        try assertSameState(served, control, "served after 60 ticks")
    }

    /// A copy the first tick had to separate from the stored run would raise the count.
    func testTickingACachedRunCopiesNoStorage() throws {
        let cache = StartingRunCache()
        var generated = try cache.run(seed: Self.seed, width: 256, height: 128)
        var served = try cache.run(seed: Self.seed, width: 256, height: 128)
        XCTAssertTrue(served.isCopy(of: generated))
        try generated.advance(input: CharacterInput())
        try served.advance(input: CharacterInput())
        XCTAssertEqual(generated.simulation.storageCopyCount, 0)
        XCTAssertEqual(served.simulation.storageCopyCount, 0)
    }

    // MARK: - Progress

    func testHitSendsTheProgressEventsOfANewRun() throws {
        let expected = [
            SimulationProgress(stage: .worldGen, current: 0, total: 4, message: "Generating cave structure…"),
            SimulationProgress(stage: .worldGen, current: 1, total: 4, message: "Carving caves…"),
            SimulationProgress(stage: .worldGen, current: 2, total: 4, message: "Placing spawn template…"),
            SimulationProgress(stage: .worldGen, current: 3, total: 4, message: "Stamping materials…"),
            SimulationProgress(stage: .worldGen, current: 4, total: 4, message: "World generation complete"),
            SimulationProgress(stage: .creaturePlacement, current: 0, total: 2, message: "Placing creatures…"),
            SimulationProgress(stage: .creaturePlacement, current: 1, total: 2, message: "Spawning biome hazards…"),
            SimulationProgress(stage: .creaturePlacement, current: 2, total: 2, message: "Creature placement complete")
        ]
        let cache = StartingRunCache()
        let fresh = EventLog(), miss = EventLog(), hit = EventLog()
        _ = try CaveRun(seed: Self.seed, width: 128, height: 64, progressCallback: { fresh.append($0) })
        let generated = try cache.run(seed: Self.seed, width: 128, height: 64, progressCallback: { miss.append($0) })
        let served = try cache.run(seed: Self.seed, width: 128, height: 64, progressCallback: { hit.append($0) })
        XCTAssertTrue(served.isCopy(of: generated))
        XCTAssertEqual(fresh.events, expected)
        XCTAssertEqual(miss.events, expected)
        XCTAssertEqual(hit.events, expected)
    }

    // MARK: - Failures

    /// The injection exists only on `CaveRun`: it fails although the cache
    /// holds the run of the same inputs, and changes nothing the cache serves.
    func testForcedArenaFailureBypassesAStoredBossRun() throws {
        let cache = StartingRunCache(capacity: 1)
        func request() throws -> CaveRun { try cache.run(seed: Self.seed, level: CaveRun.bossLevel) }
        var stored = try request()
        XCTAssertNotNil(stored.boss)
        XCTAssertThrowsError(try CaveRun(seed: Self.seed, width: 1024, height: 512, level: CaveRun.bossLevel,
                                         biomeConfig: nil, modifiers: .none, progressCallback: nil,
                                         schedule: .singleWorker, forcesArenaPlacementFailure: true)) {
            XCTAssertEqual($0 as? SimulationError, .bossArenaPlacementFailed)
        }
        stored.forcesArenaPlacementFailureForTesting = true
        let served = try request()
        XCTAssertTrue(served.isCopy(of: stored), "the request after the failure hits")
        XCTAssertFalse(served.forcesArenaPlacementFailureForTesting)
        XCTAssertNotNil(served.boss)
    }

    /// A world lower than the spawn room has no layout, so its run always fails.
    func testFailedGenerationThrowsEveryTimeAndDropsNoStoredRun() throws {
        let cache = StartingRunCache(capacity: 1)
        let stored = try request(cache, smallInputs())
        for _ in 1...2 {
            let log = EventLog()
            XCTAssertThrowsError(try cache.run(seed: Self.seed, width: 128, height: 48,
                                               progressCallback: { log.append($0) })) {
                XCTAssertEqual($0 as? SimulationError, .worldGenerationFailed)
            }
            XCTAssertFalse(log.events.isEmpty, "each request generates again")
        }
        XCTAssertTrue(try request(cache, smallInputs()).isCopy(of: stored), "the failure took no place in the cache")
    }

    // MARK: - Simultaneous misses

    /// Holds two requests inside the generation at once, on their first
    /// progress event, then lets the second finish only after the first returned.
    func testSimultaneousMissesBothGenerateAndTheFirstStoredRunStays() throws {
        let cache = StartingRunCache()
        let entered = Mutex(0)
        let secondEntered = DispatchSemaphore(value: 0)
        let oneReturned = DispatchSemaphore(value: 0)
        let timeouts = Mutex(0)
        /// Unchecked: each thread writes its run once and stops using it; the
        /// test reads them after both threads have finished.
        struct Returned: @unchecked Sendable { let run: CaveRun }
        let returned = Mutex<[Returned]>([])
        performOnThreads(2) { _ in
            let isFirstEvent = Mutex(true)
            let run = try? cache.run(seed: Self.seed, width: 128, height: 64, progressCallback: { _ in
                guard isFirstEvent.withLock({ let first = $0; $0 = false; return first }) else { return }
                let number = entered.withLock { $0 += 1; return $0 }
                if number == 2 { secondEntered.signal() }
                let gate = number == 1 ? secondEntered : oneReturned
                if gate.wait(timeout: .now() + 60) != .success { timeouts.withLock { $0 += 1 } }
            })
            if let run {
                let result = Returned(run: run)
                returned.withLock { $0.append(result) }
            }
            oneReturned.signal()
        }
        let runs = returned.withLock { $0 }.map(\.run)
        XCTAssertEqual(entered.withLock { $0 }, 2, "both requests generated")
        XCTAssertEqual(timeouts.withLock { $0 }, 0)
        XCTAssertEqual(runs.count, 2)
        guard runs.count == 2 else { return }
        XCTAssertFalse(runs[0].isCopy(of: runs[1]), "each request returns the run it generated")
        let served = try cache.run(seed: Self.seed, width: 128, height: 64)
        XCTAssertTrue(served.isCopy(of: runs[0]), "the first stored run stays")
    }
}
