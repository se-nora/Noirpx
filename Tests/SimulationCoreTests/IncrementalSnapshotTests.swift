import GamePresentation
import WorldTestSupport
import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// PO dirty-precision gate: Σspurious / Σcomparable dirty chunks over 1000 ticks, per scene.
private let dirtyPrecisionMaxSpuriousPercent = 10
/// Per-scene limits. Equal to the gate unless the PO ratchet rule (D9) applies.
/// cave_run gates the default and slow tiers; the full 1000-tick sand_avalanche
/// runs in the slow tier only.
private let caveRunSpuriousLimitPercent = dirtyPrecisionMaxSpuriousPercent
private let sandAvalancheSpuriousLimitPercent = dirtyPrecisionMaxSpuriousPercent
/// Default-tier sand_avalanche: a 128-row column for 100 ticks without digest
/// verification, the largest candidate size whose test stays under 2.5 s in
/// Release (128 rows x 300 ticks took 5-7.5 s; 100 ticks with digest
/// verification 1.9-3.2 s). Over seeds 1001, 42, 123 and 999 it measures 0
/// spurious of 1183-1191 comparable dirty chunks, so the 10% gate applies
/// unratcheted.
private let sandAvalancheReducedColumnHeight = 128
private let sandAvalancheReducedTicks = 100
private let sandAvalancheReducedSpuriousLimitPercent = dirtyPrecisionMaxSpuriousPercent
/// Active-region ratio tripwire (dirty / active chunk slots, P95). Non-binding in
/// cave_run (at most 8 live chunks against at least 200 active chunk slots).
private let activeRatioTripwire = 0.05
/// sand_avalanche ratchet set from measured P95 after the dirty-precision fix:
/// highest P95 across seeds 1001, 42, 123, 999 rounded up to the next 0.05.
/// Local M3 Release measured P95 = 0.108 → 0.15 (gate at 0.15 per spec §10;
/// the 5% target is not met by marking alone, consistent with PLAN.md).
private let sandAvalancheActiveRatioBaselineRatchet = 0.15
/// Reporting budget for the publish and draw proxies; printed, never asserted.
private let proxyBudgetMicroseconds: UInt64 = 2_000

final class IncrementalSnapshotTests: XCTestCase {

    func testDeallocatedChunkAppearsInRemoved() throws {
        var sim = Simulation(seed: 42)
        // Allocate chunk (0,0) with one solid cell
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .solid))
        try sim.advance()
        // Clear the cell back to empty -> occupiedCount reaches 0 -> chunk deallocated
        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 32, y: 32), material: .empty))
        try sim.advance()

        // Read full snapshot first (populates COW cache), then incremental
        _ = sim.snapshot
        let inc = sim.incrementalSnapshot
        XCTAssertTrue(inc.removed.contains(ChunkPosition(x: 0, y: 0)),
            "Deallocated chunk (0,0) should be in removed set")
        XCTAssertFalse(inc.allKeys.contains(ChunkPosition(x: 0, y: 0)),
            "Deallocated chunk (0,0) should NOT be in allKeys")
    }

    func testDirtySortedByChunkYX() throws {
        var sim = Simulation(seed: 42)
        // Dirty chunks enqueued in scrambled (x, y) order
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 200, y: 200), material: .solid))  // chunk (3, 3)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .solid))    // chunk (0, 0)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 100, y: 50), material: .solid))   // chunk (1, 0)
        try sim.advance()

        _ = sim.snapshot
        let inc = sim.incrementalSnapshot
        let positions = inc.dirty.map { $0.position }
        // Expected sorted by (chunkY, chunkX): (0,0), (1,0), (3,3)
        XCTAssertEqual(positions, [
            ChunkPosition(x: 0, y: 0),
            ChunkPosition(x: 1, y: 0),
            ChunkPosition(x: 3, y: 3)
        ])
    }

    func testAllKeysMatchesActiveChunks() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .solid))
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 200, y: 200), material: .solid))
        try sim.advance()

        _ = sim.snapshot
        let inc = sim.incrementalSnapshot
        var expected = Set<ChunkPosition>()
        for chunk in sim.snapshot.fullChunks {
            expected.insert(chunk.position)
        }
        XCTAssertEqual(inc.allKeys, expected,
            "allKeys should equal the set of all active chunk positions")
    }

    func testDigestUnchangedByIncrementalSnapshot() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .solid))
        try sim.advance()
        let digestBefore = sim.snapshot.digest

        // Calling incrementalSnapshot must not alter the full snapshot's digest
        _ = sim.snapshot
        _ = sim.incrementalSnapshot
        let digestAfter = sim.snapshot.digest

        XCTAssertEqual(digestBefore, digestAfter,
            "Digest must be unchanged after building incremental snapshot")
    }

    func testDirtyChunkPrecisionCaveRun() throws {
        let seed = DailyWorld.seed
        let ticks = try playingTicks(seed: seed)
        let run = try runIncrementalScene(try CaveRunScene(seed: seed), ticks: ticks,
                                          verifiesDigests: false, measuresDrawProxy: false)
        try assertIncrementalGates(run, seed: seed, ticks: ticks,
                                   limitPercent: caveRunSpuriousLimitPercent, activeRatioLimit: activeRatioTripwire)
    }

    /// The active-region ratio is printed only: the reduced column is not the
    /// scene the 0.15 baseline ratchet was measured on. Digests are verified in
    /// the slow tier only, which runs the full scene.
    func testDirtyChunkPrecisionSandAvalancheReduced() throws {
        let scene = try SandAvalancheScene(seed: 1001, columnHeight: sandAvalancheReducedColumnHeight)
        let run = try runIncrementalScene(scene, ticks: sandAvalancheReducedTicks,
                                          verifiesDigests: false, measuresDrawProxy: false)
        try assertIncrementalGates(run, seed: 1001, ticks: sandAvalancheReducedTicks,
                                   limitPercent: sandAvalancheReducedSpuriousLimitPercent, activeRatioLimit: nil)
    }

    func testSandAvalancheSceneColumnHeight() throws {
        let defaultScene = try SandAvalancheScene()
        XCTAssertEqual(defaultScene.columnRows, -256..<256, "Default column must keep rows -256..<256")
        XCTAssertEqual(try SandAvalancheScene(columnHeight: 128).columnRows, -64..<64)
        XCTAssertEqual(try SandAvalancheScene(columnHeight: 64).columnRows, -32..<32)
        XCTAssertEqual(try SandAvalancheScene(columnHeight: 3).columnRows, -1..<2)
        for height in [0, -1] {
            XCTAssertThrowsError(try SandAvalancheScene(columnHeight: height), "height \(height)") { error in
                guard case BenchmarkError.invalidColumnHeight(height) = error else {
                    return XCTFail("height \(height): unexpected error \(error)")
                }
            }
        }

        // The default scene prepares the same world as the fixed 512-row column.
        var expected = Simulation(seed: 1001)
        for y in -256..<256 {
            for x in 0..<64 {
                try expected.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: .sand))
            }
        }
        try expected.advance()
        try defaultScene.prepare()
        XCTAssertEqual(defaultScene.snapshot.digest, expected.snapshot.digest,
            "Default sand_avalanche must prepare the 64 x 512 column at y -256..<256")
        XCTAssertEqual(try defaultScene.currentViewport().center, CellPosition(x: 32, y: 0))

        let reduced = try SandAvalancheScene(columnHeight: 128)
        try reduced.prepare()
        XCTAssertEqual(try reduced.currentViewport().center, CellPosition(x: 32, y: 0))
    }

    func testIncrementalSnapshotDeterministicSequence() throws {
        var sim1 = Simulation(seed: 12345)
        var sim2 = Simulation(seed: 12345)

        for tick in 1...50 {
            try sim1.enqueue(SimulationCommand(
                tick: UInt64(tick),
                position: CellPosition(x: 10 + tick, y: 10),
                material: .sand
            ))
            try sim2.enqueue(SimulationCommand(
                tick: UInt64(tick),
                position: CellPosition(x: 10 + tick, y: 10),
                material: .sand
            ))

            try sim1.advance()
            try sim2.advance()

            _ = sim1.snapshot
            _ = sim2.snapshot

            let inc1 = sim1.incrementalSnapshot
            let inc2 = sim2.incrementalSnapshot

            XCTAssertEqual(inc1.dirty, inc2.dirty,
                "Tick \(tick): dirty chunks must be identical for same seed")
            XCTAssertEqual(inc1.removed, inc2.removed,
                "Tick \(tick): removed chunks must be identical for same seed")
            XCTAssertEqual(inc1.allKeys, inc2.allKeys,
                "Tick \(tick): allKeys must be identical for same seed")
        }
    }

    // MARK: - Digest invariance

    /// 60 ticks per seed keeps the test under the 3 s default-tier budget (100 ticks
    /// measured 4.4 s in Release); the slow tier runs 1000 ticks per seed.
    func testDigestInvariance() throws {
        let seeds: [UInt64] = [7, 42, 123, 999, 2026]
        var sampleCount = 0
        for seed in seeds {
            let samples = try runDigestWorkload(seed: seed, ticks: 60)
            assertDigestSamplesMatch(samples, context: "workload seed=\(seed)")
            sampleCount += samples.count
        }
        XCTAssertEqual(sampleCount, 300, "5 seeds x 60 ticks must all be checked")
    }

    func testReconstructionDetectsDroppedDirtyChunkAndIgnoredRemoval() throws {
        var sim = try makeDigestWorkload(seed: 42)
        var previous = IncrementalReconstruction.chunksByPosition(sim.snapshot)
        var foundDroppedDirtyCase = false
        var foundIgnoredRemovalCase = false

        for tick in UInt64(1)...300 {
            try enqueueWorkloadCommands(&sim, forTick: tick)
            try sim.advance()
            let first = sim.snapshot
            let inc = sim.incrementalSnapshot
            let correct = IncrementalReconstruction.apply(previous: previous, dirty: inc.dirty, removed: inc.removed)

            if !foundDroppedDirtyCase,
               let changed = inc.dirty.first(where: { chunk in
                   previous[chunk.position].map { $0 != chunk } ?? false
               }) {
                foundDroppedDirtyCase = true
                XCTAssertEqual(reconstructedDigest(correct, live: first), first.digest,
                    "Tick \(tick): correct reconstruction must match the full snapshot")
                let dropped = IncrementalReconstruction.apply(
                    previous: previous,
                    dirty: inc.dirty.filter { $0.position != changed.position },
                    removed: inc.removed)
                XCTAssertNotEqual(reconstructedDigest(dropped, live: first), first.digest,
                    "Tick \(tick): dropping changed dirty chunk \(changed.position) must change the digest")
            }

            if !foundIgnoredRemovalCase, !inc.removed.isEmpty {
                foundIgnoredRemovalCase = true
                XCTAssertEqual(reconstructedDigest(correct, live: first), first.digest,
                    "Tick \(tick): correct reconstruction must match the full snapshot")
                XCTAssertEqual(Set(correct.keys), inc.allKeys,
                    "Tick \(tick): correct reconstruction keys must equal allKeys")
                let ignored = IncrementalReconstruction.apply(previous: previous, dirty: inc.dirty, removed: [])
                XCTAssertNotEqual(Set(ignored.keys), inc.allKeys,
                    "Tick \(tick): ignoring removed \(inc.removed) must leave stale keys")
                XCTAssertNotEqual(reconstructedDigest(ignored, live: first), first.digest,
                    "Tick \(tick): ignoring removed \(inc.removed) must change the digest")
            }

            previous = IncrementalReconstruction.chunksByPosition(first)
            _ = sim.takeDirtyChunks()
            _ = sim.takeRemovedChunks()
            if foundDroppedDirtyCase && foundIgnoredRemovalCase { break }
        }
        XCTAssertTrue(foundDroppedDirtyCase, "Workload must produce a tick with a changed dirty chunk")
        XCTAssertTrue(foundIgnoredRemovalCase, "Workload must produce a tick with a removed chunk")
    }

    func testReconstructionCarriesTheLiveFlowField() throws {
        var sim = Simulation(seed: 42)
        for y in 0..<8 {
            for x in -8..<8 {
                try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: .water))
            }
        }
        var ticksWithFlow = 0
        for tick in 1...10 {
            try sim.advance()
            let live = sim.snapshot
            let reconstructed = IncrementalReconstruction.snapshot(
                chunks: IncrementalReconstruction.chunksByPosition(live), copyingNonChunkFieldsFrom: live)
            XCTAssertEqual(reconstructed.chunkFlows, live.chunkFlows,
                "Tick \(tick): reconstruction must carry the live flow field")
            if !live.chunkFlows.isEmpty { ticksWithFlow += 1 }
        }
        XCTAssertGreaterThan(ticksWithFlow, 0, "Falling water must publish a flow field")
    }

    func testDirtyChunkCountEqualsPublishedDirtyPlusRemoved() throws {
        var sim = try makeDigestWorkload(seed: 42)
        var ticksWithRemovals = 0
        var ticksWithDirty = 0
        for tick in UInt64(1)...300 {
            try enqueueWorkloadCommands(&sim, forTick: tick)
            try sim.advance()
            _ = sim.snapshot
            let inc = sim.incrementalSnapshot
            XCTAssertEqual(sim.dirtyChunkCount, inc.dirty.count + inc.removed.count,
                "Tick \(tick): raw dirty set must equal published dirty plus removed")
            if !inc.removed.isEmpty { ticksWithRemovals += 1 }
            if !inc.dirty.isEmpty { ticksWithDirty += 1 }
            _ = sim.takeDirtyChunks()
            _ = sim.takeRemovedChunks()
            XCTAssertEqual(sim.dirtyChunkCount, 0, "Tick \(tick): drain must empty the raw dirty set")
        }
        XCTAssertGreaterThan(ticksWithRemovals, 0, "Workload must remove a chunk")
        XCTAssertGreaterThan(ticksWithDirty, 0, "Workload must dirty a chunk")
    }

    // MARK: - SimBenchmark --incremental

    /// Uses cave_run: 30 sand_avalanche ticks with digests measured 5.4 s in Release,
    /// over the 3 s default-tier budget.
    func testIncrementalBenchmarkJSONLineHasExactlyTheGoalAndPrecisionKeys() throws {
        let run = try runIncrementalScene(try CaveRunScene(seed: DailyWorld.seed), ticks: 30,
                                          verifiesDigests: true, measuresDrawProxy: true)
        let line = try run.result().jsonLine()
        XCTAssertFalse(line.contains("\n"), "JSON line must be a single line")

        let expectedKeys = [
            "scene",
            "dirtyChunkRatioP50", "dirtyChunkRatioP95",
            "publishTimeP50", "publishTimeP95",
            "rendererDrawTimeP50", "rendererDrawTimeP95",
            "digestMatch",
            "dirtyLiveRatioP50", "dirtyLiveRatioP95",
            "liveChunksMax", "activeChunksMin",
            "spuriousDirtyCount", "comparableDirtyCount", "spuriousDirtyFraction",
        ]
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        XCTAssertEqual(Set(object.keys), Set(expectedKeys), "JSON keys: \(line)")

        let decoded = try JSONDecoder().decode(DecodedIncrementalSceneResult.self, from: Data(line.utf8))
        XCTAssertEqual(decoded.scene, "cave_run")
        for ratio in [decoded.dirtyChunkRatioP50, decoded.dirtyChunkRatioP95,
                      decoded.dirtyLiveRatioP50, decoded.dirtyLiveRatioP95] {
            XCTAssertTrue((0.0...1.0).contains(ratio), "Ratio \(ratio) must be in [0, 1]: \(line)")
        }
        XCTAssertGreaterThan(decoded.comparableDirtyCount, 0)
        XCTAssertGreaterThanOrEqual(decoded.spuriousDirtyCount, 0)
        XCTAssertLessThanOrEqual(decoded.spuriousDirtyCount, decoded.comparableDirtyCount)
        XCTAssertEqual(decoded.spuriousDirtyFraction,
                       Double(decoded.spuriousDirtyCount) / Double(decoded.comparableDirtyCount))
        XCTAssertGreaterThanOrEqual(decoded.liveChunksMax, 1)
        XCTAssertGreaterThanOrEqual(decoded.activeChunksMin, 1)
        XCTAssertTrue(decoded.digestMatch, "Incremental reconstruction must match: \(line)")

        let offsets = try expectedKeys.sorted().map { key in
            try XCTUnwrap(line.range(of: "\"\(key)\":")?.lowerBound, "Key \(key) missing: \(line)")
        }
        XCTAssertEqual(offsets, offsets.sorted(), "JSON keys must be in sorted order: \(line)")
    }

    func testCaveRunSceneInputScriptWraps() throws {
        let scene = try CaveRunScene(seed: DailyWorld.seed)
        let segments: [(indices: Range<Int>, horizontal: Int, jump: Bool)] = [
            (0..<120, 1, false),
            (120..<240, -1, false),
            (240..<360, 0, false),
            (360..<480, 1, false),
            (480..<481, 1, true),
            (481..<540, 1, false),
            (540..<600, 0, false),
        ]
        for segment in segments {
            for index in segment.indices {
                let input = scene.input(for: index)
                XCTAssertEqual(input.horizontal, segment.horizontal, "index \(index)")
                XCTAssertEqual(input.jump, segment.jump, "index \(index)")
                let wrapped = scene.input(for: 600 + index)
                XCTAssertEqual(wrapped.horizontal, input.horizontal, "index \(600 + index)")
                XCTAssertEqual(wrapped.jump, input.jump, "index \(600 + index)")
            }
        }
    }

    func testDirtyChunkPrecisionClassifierNegativeControl() throws {
        let cellCount = Simulation.chunkWidth * Simulation.chunkWidth
        var cells = [Material](repeating: .empty, count: cellCount)
        for index in stride(from: 0, to: cellCount, by: 7) {
            cells[index] = .sand
        }
        let chunk = ChunkSnapshot(position: ChunkPosition(x: -1, y: 0), cells: cells)
        XCTAssertEqual(DirtyChunkPrecision.classify(chunk, previous: chunk), .spurious,
            "An identical previous chunk makes a dirty chunk spurious")

        var flippedCells = cells
        flippedCells[0] = .empty
        let cellChanged = ChunkSnapshot(position: chunk.position, cells: flippedCells)
        XCTAssertEqual(DirtyChunkPrecision.classify(cellChanged, previous: chunk), .changed,
            "One changed cell makes a dirty chunk changed")

        var thermalStates = [ThermalCellState](repeating: .zero, count: cellCount)
        thermalStates[5] = ThermalCellState(temperature: 40)
        let thermalChanged = ChunkSnapshot(position: chunk.position, cells: cells, thermalStates: thermalStates)
        XCTAssertEqual(DirtyChunkPrecision.classify(thermalChanged, previous: chunk), .changed,
            "One changed thermal state makes a dirty chunk changed")

        XCTAssertEqual(DirtyChunkPrecision.classify(chunk, previous: nil), .nonComparable,
            "A dirty chunk without a previous chunk is non-comparable")

        let other = ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells)
        let otherChanged = ChunkSnapshot(position: other.position, cells: flippedCells)
        let newChunk = ChunkSnapshot(position: ChunkPosition(x: 5, y: -3), cells: cells)
        let previous = IncrementalReconstruction.snapshot(
            chunks: [chunk.position: chunk, other.position: other],
            copyingNonChunkFieldsFrom: Simulation(seed: 42).snapshot)
        let tally = DirtyChunkPrecision.tally(dirty: [chunk, otherChanged, newChunk], previous: previous)
        XCTAssertEqual(tally.spurious, 1, "Only the unchanged chunk is spurious")
        XCTAssertEqual(tally.comparable, 2, "The chunk absent from previous is excluded")
    }

    // MARK: - Fail-closed branches of runIncrementalScene / IncrementalRun.result()

    func testResultThrowsDigestsNotVerifiedWhenDigestsWereNotChecked() throws {
        let run = try runIncrementalScene(try CaveRunScene(seed: DailyWorld.seed), ticks: 5,
                                          verifiesDigests: false, measuresDrawProxy: true)
        XCTAssertTrue(run.digestSamples.isEmpty)
        XCTAssertThrowsError(try run.result()) { error in
            guard case IncrementalBenchmarkError.digestsNotVerified(let scene) = error else {
                return XCTFail("Expected digestsNotVerified, got \(error)")
            }
            XCTAssertEqual(scene, "cave_run")
        }
    }

    func testResultThrowsDrawProxyNotMeasuredWhenDrawProxyWasSkipped() throws {
        let run = try runIncrementalScene(try CaveRunScene(seed: DailyWorld.seed), ticks: 5,
                                          verifiesDigests: true, measuresDrawProxy: false)
        XCTAssertFalse(run.digestSamples.isEmpty)
        XCTAssertTrue(run.drawProxyMicroseconds.isEmpty)
        XCTAssertThrowsError(try run.result()) { error in
            guard case IncrementalBenchmarkError.drawProxyNotMeasured(let scene) = error else {
                return XCTFail("Expected drawProxyNotMeasured, got \(error)")
            }
            XCTAssertEqual(scene, "cave_run")
        }
    }

    func testResultReportsDigestsNotVerifiedBeforeDrawProxyNotMeasured() throws {
        let run = try runIncrementalScene(try CaveRunScene(seed: DailyWorld.seed), ticks: 5,
                                          verifiesDigests: false, measuresDrawProxy: false)
        XCTAssertThrowsError(try run.result()) { error in
            guard case IncrementalBenchmarkError.digestsNotVerified = error else {
                return XCTFail("Expected digestsNotVerified first, got \(error)")
            }
        }
    }

    func testResultThrowsSampleCountMismatchWhenPerTickSamplesAreEmpty() throws {
        let sample = DigestInvarianceSample(tick: 1, fullCopyDigest: 1, cachePathDigest: 1,
                                            reconstructedDigest: 1, reconstructedKeysMatchAllKeys: true,
                                            differingPositions: [])
        let run = IncrementalRun(
            sceneName: "synthetic", ticks: 3,
            dirtyRatios: [], dirtyLiveRatios: [], dirtyChunkCounts: [],
            activeChunkCounts: [], liveChunkCounts: [],
            spuriousDirtyCount: 0, comparableDirtyCount: 1,
            publishMicroseconds: [], drawProxyMicroseconds: [1],
            digestSamples: [sample], drawProxySink: 0)
        XCTAssertThrowsError(try run.result()) { error in
            guard case IncrementalBenchmarkError.sampleCountMismatch(let scene, let expected, let actual) = error else {
                return XCTFail("Expected sampleCountMismatch, got \(error)")
            }
            XCTAssertEqual(scene, "synthetic")
            XCTAssertEqual(expected, 3)
            XCTAssertEqual(actual, 0)
        }
    }

    func testRunnerThrowsEmptyLiveSetWhenIncrementalAllKeysIsEmpty() throws {
        let scene = try TamperingIncrementalScene { incremental in
            IncrementalSnapshot(dirty: incremental.dirty, removed: incremental.removed, allKeys: [])
        }
        XCTAssertThrowsError(try runIncrementalScene(scene, ticks: 5,
                                                     verifiesDigests: false, measuresDrawProxy: false)) { error in
            guard case IncrementalBenchmarkError.emptyLiveSet(let name, _) = error else {
                return XCTFail("Expected emptyLiveSet, got \(error)")
            }
            XCTAssertEqual(name, "cave_run")
        }
    }

    func testRunnerThrowsNoDirtyTicksWhenNeverDirty() throws {
        let scene = try TamperingIncrementalScene { incremental in
            IncrementalSnapshot(dirty: [], removed: incremental.removed, allKeys: incremental.allKeys)
        }
        XCTAssertThrowsError(try runIncrementalScene(scene, ticks: 5,
                                                     verifiesDigests: false, measuresDrawProxy: false)) { error in
            guard case IncrementalBenchmarkError.noDirtyTicks(let name) = error else {
                return XCTFail("Expected noDirtyTicks, got \(error)")
            }
            XCTAssertEqual(name, "cave_run")
        }
    }

    func testRunnerThrowsNoComparableDirtyChunksWhenDirtyChunksHaveNoPredecessor() throws {
        let scene = try TamperingIncrementalScene { incremental in
            // Relocate every dirty chunk to a position the previous snapshot never held.
            let relocated = incremental.dirty.map {
                ChunkSnapshot(position: ChunkPosition(x: $0.position.x + 100_000, y: $0.position.y), cells: $0.cells)
            }
            return IncrementalSnapshot(dirty: relocated, removed: incremental.removed, allKeys: incremental.allKeys)
        }
        XCTAssertThrowsError(try runIncrementalScene(scene, ticks: 5,
                                                     verifiesDigests: false, measuresDrawProxy: false)) { error in
            guard case IncrementalBenchmarkError.noComparableDirtyChunks(let name) = error else {
                return XCTFail("Expected noComparableDirtyChunks, got \(error)")
            }
            XCTAssertEqual(name, "cave_run")
        }
    }

    // MARK: - Slow tier

    /// Digest, dirty-precision and dirty/active-ratio gates for sand_avalanche
    /// and for cave_run on the daily seeds, each for as long as its character
    /// lives. A run that throws fails as a FINDING.
    func testDirtyChunkPrecisionSlowTier() throws {
        try skipUnlessSlowTier()
        let scenes: [(name: String, seeds: [UInt64], limitPercent: Int, activeRatioLimit: Double,
                      make: (UInt64) throws -> any IncrementalPublishingScene)] = [
            ("cave_run", DailyWorld.seeds, caveRunSpuriousLimitPercent, activeRatioTripwire,
             { try CaveRunScene(seed: $0) }),
            ("sand_avalanche", [1001, 42, 123, 999], sandAvalancheSpuriousLimitPercent,
             sandAvalancheActiveRatioBaselineRatchet, { try SandAvalancheScene(seed: $0) }),
        ]
        for scene in scenes {
            for seed in scene.seeds {
                do {
                    let ticks = scene.name == "cave_run" ? try playingTicks(seed: seed) : incrementalMeasuredTicks
                    let run = try runIncrementalScene(try scene.make(seed), ticks: ticks,
                                                      verifiesDigests: true, measuresDrawProxy: false)
                    try assertIncrementalGates(run, seed: seed, ticks: ticks,
                                               limitPercent: scene.limitPercent,
                                               activeRatioLimit: scene.activeRatioLimit)
                    assertDigestSamplesMatch(run.digestSamples, context: "\(scene.name) seed=\(seed)")
                } catch {
                    let finding = "[IncrementalSnapshot] \(scene.name) seed=\(seed) FINDING "
                        + "error=\(error)"
                    print(finding)
                    XCTFail(finding)
                }
            }
        }
    }

    func testDigestInvarianceSlowTier() throws {
        try skipUnlessSlowTier()
        for seed: UInt64 in [7, 42, 123, 999, 2026] {
            let samples = try runDigestWorkload(seed: seed, ticks: 1000)
            assertDigestSamplesMatch(samples, context: "workload seed=\(seed)")
        }
    }

    func testPublishProxyTimeReport() throws {
        try skipUnlessSlowTier()
        #if DEBUG
        throw XCTSkip("timing proxies need an optimized build")
        #else
        let sandAvalanche = try runIncrementalScene(try SandAvalancheScene(seed: 1001), ticks: incrementalMeasuredTicks,
                                                    verifiesDigests: false, measuresDrawProxy: false)
        print(publishProxyLine(sandAvalanche, seed: 1001))
        let seed = DailyWorld.seed
        let caveRun = try runIncrementalScene(try CaveRunScene(seed: seed), ticks: try playingTicks(seed: seed),
                                              verifiesDigests: false, measuresDrawProxy: false)
        print(publishProxyLine(caveRun, seed: seed))
        #endif
    }

    func testRendererDrawProxyTimeReport() throws {
        try skipUnlessSlowTier()
        #if DEBUG
        throw XCTSkip("timing proxies need an optimized build")
        #else
        let seed = DailyWorld.seed
        let caveRun = try runIncrementalScene(try CaveRunScene(seed: seed), ticks: try playingTicks(seed: seed),
                                              verifiesDigests: false, measuresDrawProxy: true)
        print(drawProxyLine(caveRun, seed: seed))
        #endif
    }
}

/// Default-tier tests for the wake/publish separation.
extension IncrementalSnapshotTests {
    /// The neighbour's oil, sealed in rock, is an acting cell: the end-of-tick
    /// sleep sweep keeps the chunk, so only the publication gate can keep it out.
    func testWokenOnlyNeighbourNotPublished() throws {
        let source = ChunkPosition(x: 0, y: 0)
        let neighbour = ChunkPosition(x: 1, y: 0)
        for schedule in [SimulationSchedule.singleWorker, try .phased(workers: 2)] {
            var sim = Simulation(seed: 42, schedule: schedule)
            for y in 31...33 {
                for x in 83...85 {
                    let material: Material = x == 84 && y == 32 ? .oil : .solid
                    try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: material))
                }
            }
            try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 60, y: 40), material: .solid))
            try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 61, y: 40), material: .solid))
            try sim.advance()
            _ = sim.takeDirtyChunks()
            let rectBefore = try XCTUnwrap(sim.currentDirtyRect(at: neighbour), "\(schedule): neighbour is awake")
            XCTAssertGreaterThan(rectBefore.minX, 0, "\(schedule): the neighbour's edge is not yet woken")

            // The sand lands one cell short of the border, then the material pass
            // slides it onto the edge column.
            try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 61, y: 41), material: .sand))
            try sim.advance()

            XCTAssertEqual(sim.material(at: CellPosition(x: 61, y: 41)), .empty, "\(schedule): the sand moved")
            XCTAssertEqual(sim.currentDirtyRect(at: neighbour)?.minX, 0, "\(schedule): the neighbour is woken")
            let published = Set(sim.incrementalSnapshot.dirty.map(\.position))
            XCTAssertTrue(published.contains(source), "\(schedule): the changed chunk is published")
            XCTAssertFalse(published.contains(neighbour), "\(schedule): woken-only neighbour is not published")
            XCTAssertFalse(sim.takeDirtyChunks().contains(neighbour),
                           "\(schedule): woken-only neighbour is not in takeDirtyChunks()")
        }
    }

    func testSameValueWritePublishesNothing() throws {
        var sim = Simulation(seed: 42)
        // Use a non-acting material so it doesn't move during the tick.
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .solid))
        try sim.advance()
        _ = sim.snapshot
        _ = sim.takeDirtyChunks()
        XCTAssertEqual(sim.incrementalSnapshot.dirty.count, 0)
        // Same-value material write (solid → solid)
        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 10, y: 10), material: .solid))
        try sim.advance()
        _ = sim.snapshot
        XCTAssertEqual(sim.incrementalSnapshot.dirty.count, 0, "Same-value material write must not publish")
        _ = sim.takeDirtyChunks()
        // Same-value thermal write: first set a non-zero state, then rewrite the same.
        try sim.setThermalState(ThermalCellState(temperature: 100, isBurning: false, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0), at: CellPosition(x: 10, y: 10))
        _ = sim.snapshot
        XCTAssertEqual(sim.incrementalSnapshot.dirty.count, 1, "First thermal write must publish")
        _ = sim.takeDirtyChunks()
        try sim.setThermalState(ThermalCellState(temperature: 100, isBurning: false, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0), at: CellPosition(x: 10, y: 10))
        _ = sim.snapshot
        XCTAssertEqual(sim.incrementalSnapshot.dirty.count, 0, "Same-value thermal write must not publish")
    }

    func testRealChangeOnChunkBorderPublishesBoth() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 63, y: 32), material: .solid))
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 64, y: 32), material: .solid))
        try sim.advance()
        _ = sim.snapshot
        _ = sim.takeDirtyChunks()
        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 63, y: 32), material: .water))
        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 64, y: 32), material: .water))
        try sim.advance()
        _ = sim.snapshot
        let inc = sim.incrementalSnapshot
        let dirtyPositions = Set(inc.dirty.map(\.position))
        XCTAssertTrue(dirtyPositions.contains(ChunkPosition(x: 0, y: 0)))
        XCTAssertTrue(dirtyPositions.contains(ChunkPosition(x: 1, y: 0)),
            "Real changes on both sides of a chunk border must publish both chunks")
    }

    // Additional: motion-only real change publishes
    func testMotionOnlyChangePublishes() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .solid))
        try sim.advance()
        _ = sim.snapshot
        _ = sim.takeDirtyChunks()
        XCTAssertEqual(sim.incrementalSnapshot.dirty.count, 0)
        // Write a new velocity (different from default 0)
        sim.setMotionState(MaterialMotionState(velocityYQ8: 256, travelRemainderQ8: 0), at: CellPosition(x: 10, y: 10))
        _ = sim.snapshot
        XCTAssertEqual(sim.incrementalSnapshot.dirty.count, 1, "Motion state change must publish")
        _ = sim.takeDirtyChunks()
        // Same velocity again
        sim.setMotionState(MaterialMotionState(velocityYQ8: 256, travelRemainderQ8: 0), at: CellPosition(x: 10, y: 10))
        _ = sim.snapshot
        XCTAssertEqual(sim.incrementalSnapshot.dirty.count, 0, "Same motion state must not publish")
    }

    // Additional: thermal-only real change publishes
    func testThermalOnlyChangePublishes() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .solid))
        try sim.advance()
        _ = sim.snapshot
        _ = sim.takeDirtyChunks()
        XCTAssertEqual(sim.incrementalSnapshot.dirty.count, 0)
        // First thermal write (zero → non-zero)
        try sim.setThermalState(ThermalCellState(temperature: 50, isBurning: false, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0), at: CellPosition(x: 10, y: 10))
        _ = sim.snapshot
        XCTAssertEqual(sim.incrementalSnapshot.dirty.count, 1, "Thermal change must publish")
        _ = sim.takeDirtyChunks()
        // Same thermal again
        try sim.setThermalState(ThermalCellState(temperature: 50, isBurning: false, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0), at: CellPosition(x: 10, y: 10))
        _ = sim.snapshot
        XCTAssertEqual(sim.incrementalSnapshot.dirty.count, 0, "Same thermal must not publish")
    }
}

// MARK: - Gates and report lines

/// The number of ticks the scripted cave run of `seed` can be measured for:
/// `incrementalMeasuredTicks`, or fewer when its character dies earlier, since
/// `runIncrementalScene` rejects a run that stops playing.
private func playingTicks(seed: UInt64, file: StaticString = #filePath, line: UInt = #line) throws -> Int {
    let scene = try CaveRunScene(seed: seed)
    try scene.prepare()
    var ticks = 0
    while ticks < incrementalMeasuredTicks {
        let input = scene.input(for: ticks)
        do {
            try scene.advanceTick(horizontal: input.horizontal, jump: input.jump,
                                  activeChunks: scene.activeChunks(for: try scene.currentViewport()))
        } catch BenchmarkError.sceneNotPlaying {
            break
        }
        ticks += 1
    }
    print("[IncrementalSnapshot] cave_run seed=\(seed) plays \(ticks) of \(incrementalMeasuredTicks) ticks")
    XCTAssertGreaterThanOrEqual(ticks, 60, "seed \(seed): the character dies too early to measure", file: file, line: line)
    return ticks
}

/// Prints the ratio and precision lines, then asserts the incremental gates with distinct messages.
/// `activeRatioLimit` nil reports the active-region ratio without asserting it.
private func assertIncrementalGates(_ run: IncrementalRun, seed: UInt64, ticks: Int, limitPercent: Int,
                                    activeRatioLimit: Double?,
                                    file: StaticString = #filePath, line: UInt = #line) throws {
    let summary = try RunSummary(run)
    let dirty = Metrics.percentilesDouble(run.dirtyRatios)
    let live = Metrics.percentilesDouble(run.dirtyLiveRatios)
    print("[IncrementalSnapshot] \(run.sceneName) seed=\(seed) ticks=\(run.ticks) "
        + "dirtyP50=\(fourDecimals(dirty.p50)) dirtyP95=\(fourDecimals(dirty.p95)) "
        + "dirtyMax=\(fourDecimals(dirty.max)) activeChunksMin=\(summary.activeChunksMin) "
        + "activeChunksMax=\(summary.activeChunksMax) liveChunksMax=\(summary.liveChunksMax) "
        + "liveRatioP50=\(fourDecimals(live.p50)) liveRatioP95=\(fourDecimals(live.p95)) "
        + "gateBinding=\(summary.gateBinding) activeRatioLimit=\(activeRatioLimit.map(fourDecimals) ?? "none")")
    let precision = "spuriousDirty=\(run.spuriousDirtyCount) comparableDirty=\(run.comparableDirtyCount) "
        + "spuriousFraction=\(fourDecimals(run.spuriousDirtyFraction))"
    print("[IncrementalSnapshot] \(run.sceneName) seed=\(seed) ticks=\(run.ticks) "
        + "\(precision) limitPercent=\(limitPercent)")

    XCTAssertEqual(run.dirtyRatios.count, ticks,
        "\(run.sceneName) seed=\(seed): expected one dirty ratio per measured tick", file: file, line: line)
    XCTAssertTrue(run.dirtyChunkCounts.contains { $0 > 0 } && run.comparableDirtyCount > 0,
        "\(run.sceneName) seed=\(seed): non-vacuity: a tick must publish dirty chunks and "
        + "comparableDirty must be > 0 (\(precision))", file: file, line: line)
    XCTAssertLessThanOrEqual(run.spuriousDirtyCount * 100, run.comparableDirtyCount * limitPercent,
        "\(run.sceneName) seed=\(seed): dirty-precision gate (binding): spurious=\(run.spuriousDirtyCount) "
        + "comparable=\(run.comparableDirtyCount) fraction=\(fourDecimals(run.spuriousDirtyFraction)) "
        + "limit=\(limitPercent)%", file: file, line: line)
    guard let activeRatioLimit else { return }
    let limitKind = activeRatioLimit == activeRatioTripwire ? "tripwire" : "baseline ratchet (5% target not met)"
    XCTAssertLessThanOrEqual(dirty.p95, activeRatioLimit,
        "\(run.sceneName) seed=\(seed): active-region ratio \(limitKind) "
        + "limit=\(fourDecimals(activeRatioLimit)) (gateBinding=\(summary.gateBinding)): "
        + "P95=\(fourDecimals(dirty.p95)) activeChunksMin=\(summary.activeChunksMin) "
        + "liveChunksMax=\(summary.liveChunksMax)",
        file: file, line: line)
}

private func assertDigestSamplesMatch(_ samples: [DigestInvarianceSample], context: String,
                                      file: StaticString = #filePath, line: UInt = #line) {
    let matching = samples.filter(\.matches).count
    let ticks = samples.count
    print("[IncrementalSnapshot] \(context) ticks=\(ticks) digestMatches=\(matching)/\(ticks)")
    XCTAssertFalse(samples.isEmpty, "\(context): no digest samples", file: file, line: line)
    if let mismatch = samples.first(where: { !$0.matches }) {
        XCTFail("\(context): \(ticks - matching) digest mismatches; first: \(mismatch.diagnostic)",
                file: file, line: line)
    }
}

private func publishProxyLine(_ run: IncrementalRun, seed: UInt64) -> String {
    let publish = Metrics.percentiles(run.publishMicroseconds)
    return "[IncrementalSnapshot] \(run.sceneName) seed=\(seed) ticks=\(run.ticks) "
        + "publishProxyP50Us=\(publish.p50) publishProxyP95Us=\(publish.p95) "
        + "publishProxyMaxUs=\(publish.max) budgetUs=\(proxyBudgetMicroseconds) "
        + "withinBudget=\(publish.p95 <= proxyBudgetMicroseconds)"
}

private func drawProxyLine(_ run: IncrementalRun, seed: UInt64) -> String {
    let draw = Metrics.percentiles(run.drawProxyMicroseconds)
    return "[IncrementalSnapshot] \(run.sceneName) seed=\(seed) ticks=\(run.ticks) "
        + "drawProxyP50Us=\(draw.p50) drawProxyP95Us=\(draw.p95) "
        + "drawProxyMaxUs=\(draw.max) budgetUs=\(proxyBudgetMicroseconds) "
        + "withinBudget=\(draw.p95 <= proxyBudgetMicroseconds) proxy=cpu-raster"
}

private func fourDecimals(_ value: Double) -> String {
    String(format: "%.4f", value)
}

/// Chunk-count extremes of a run; `gateBinding` says whether the live chunks
/// could ever exceed the 5% active-region tripwire.
private struct RunSummary {
    let activeChunksMin: Int
    let activeChunksMax: Int
    let liveChunksMax: Int
    var gateBinding: Bool { Double(liveChunksMax) / Double(activeChunksMin) > activeRatioTripwire }

    init(_ run: IncrementalRun) throws {
        activeChunksMin = try XCTUnwrap(run.activeChunkCounts.min(), "\(run.sceneName): no active-chunk samples")
        activeChunksMax = try XCTUnwrap(run.activeChunkCounts.max(), "\(run.sceneName): no active-chunk samples")
        liveChunksMax = try XCTUnwrap(run.liveChunkCounts.max(), "\(run.sceneName): no live-chunk samples")
    }
}

/// Strict mirror of the `--incremental` JSON line.
private struct DecodedIncrementalSceneResult: Decodable {
    let scene: String
    let dirtyChunkRatioP50: Double
    let dirtyChunkRatioP95: Double
    let publishTimeP50: UInt64
    let publishTimeP95: UInt64
    let rendererDrawTimeP50: UInt64
    let rendererDrawTimeP95: UInt64
    let digestMatch: Bool
    let dirtyLiveRatioP50: Double
    let dirtyLiveRatioP95: Double
    let liveChunksMax: Int
    let activeChunksMin: Int
    let spuriousDirtyCount: Int
    let comparableDirtyCount: Int
    let spuriousDirtyFraction: Double
}

// MARK: - Plain-Simulation digest workload

/// A plain `Simulation` with the tick-1 world enqueued: a floor and walls, a sand
/// block straddling chunk-x 0 that falls out of chunk-y 0 (so chunk (-1, 0)
/// empties), water, burning oil, and one sand cell in an overflow chunk outside
/// `worldRect`. Covers chunk-boundary crossings, negative coordinates, overflow,
/// allocation, removal and thermal changes; about 8 live chunks.
private func makeDigestWorkload(seed: UInt64) throws -> Simulation {
    var sim = Simulation(seed: seed)
    var commands = [SimulationCommand]()
    func paint(_ material: Material, x: Range<Int>, y: Range<Int>) {
        for cellY in y {
            for cellX in x {
                commands.append(SimulationCommand(tick: 1, position: CellPosition(x: cellX, y: cellY),
                                                  material: material))
            }
        }
    }
    paint(.solid, x: -128..<128, y: -64 ..< -63)
    paint(.solid, x: -128 ..< -127, y: -63 ..< -32)
    paint(.solid, x: 127..<128, y: -63 ..< -32)
    paint(.sand, x: -8..<8, y: 0..<24)
    paint(.water, x: 32..<48, y: -40 ..< -24)
    paint(.oil, x: -64 ..< -48, y: -63 ..< -56)
    paint(.fire, x: -64 ..< -48, y: -56 ..< -55)
    paint(.sand, x: 2000..<2001, y: 2000..<2001)
    for command in commands {
        try sim.enqueue(command)
    }
    return sim
}

/// Per-tick workload commands for tick k > 1 (at most 3): allocate then remove
/// chunk (3, 3) every 10 ticks, and drop sand into chunk (0, 0) every 5 ticks.
private func enqueueWorkloadCommands(_ sim: inout Simulation, forTick tick: UInt64) throws {
    guard tick > 1 else { return }
    if tick % 10 == 0 {
        try sim.enqueue(SimulationCommand(tick: tick, position: CellPosition(x: 200, y: 200), material: .solid))
    }
    if tick % 10 == 1 {
        try sim.enqueue(SimulationCommand(tick: tick, position: CellPosition(x: 200, y: 200), material: .empty))
    }
    if tick % 5 == 0 {
        try sim.enqueue(SimulationCommand(tick: tick, position: CellPosition(x: 5, y: 40), material: .sand))
    }
}

/// Runs the workload from the empty tick-0 world for `ticks` ticks, publishing
/// and draining, and checks digest invariance every tick.
private func runDigestWorkload(seed: UInt64, ticks: Int) throws -> [DigestInvarianceSample] {
    var sim = try makeDigestWorkload(seed: seed)
    var checker = DigestInvarianceChecker(primedWith: sim.snapshot)
    var samples = [DigestInvarianceSample]()
    samples.reserveCapacity(ticks)
    for tick in UInt64(1)...UInt64(ticks) {
        try enqueueWorkloadCommands(&sim, forTick: tick)
        try sim.advance()
        let first = sim.snapshot
        let incremental = sim.incrementalSnapshot
        let second = sim.snapshot
        samples.append(checker.check(first: first, second: second, incremental: incremental))
        _ = sim.takeDirtyChunks()
        _ = sim.takeRemovedChunks()
    }
    return samples
}

private func reconstructedDigest(_ chunks: [ChunkPosition: ChunkSnapshot], live: SimulationSnapshot) -> UInt64 {
    IncrementalReconstruction.snapshot(chunks: chunks, copyingNonChunkFieldsFrom: live).digest
}

/// Forwards every member to a real `CaveRunScene` but rewrites the published
/// incremental payload, so the runner's fail-closed guards can be reached
/// without touching production code.
private final class TamperingIncrementalScene: IncrementalPublishingScene {
    private let inner: CaveRunScene
    private let tamper: (IncrementalSnapshot) -> IncrementalSnapshot

    init(tamper: @escaping (IncrementalSnapshot) -> IncrementalSnapshot) throws {
        inner = try CaveRunScene(seed: DailyWorld.seed)
        self.tamper = tamper
    }

    var name: String { inner.name }
    var warmUpCount: Int { inner.warmUpCount }
    var measuredCount: Int { inner.measuredCount }
    var recreatesViewportEachTick: Bool { inner.recreatesViewportEachTick }
    func prepare() throws { try inner.prepare() }
    func advanceTick(horizontal: Int, jump: Bool, activeChunks: ChunkRegion) throws {
        try inner.advanceTick(horizontal: horizontal, jump: jump, activeChunks: activeChunks)
    }
    func currentViewport() throws -> FixtureViewport { try inner.currentViewport() }
    func activeChunks(for viewport: FixtureViewport) -> ChunkRegion { inner.activeChunks(for: viewport) }
    var snapshot: SimulationSnapshot { inner.snapshot }
    var schedule: SimulationSchedule { inner.schedule }
    var character: FixtureCharacter? { inner.character }
    var finalDigest: UInt64 { inner.finalDigest }
    func validate() throws { try inner.validate() }
    func input(for index: Int) -> BenchmarkInput { inner.input(for: index) }
    func setAudioPlayback(_ playback: AudioPlayback?) { inner.setAudioPlayback(playback) }
    var incrementalSnapshot: IncrementalSnapshot { tamper(inner.incrementalSnapshot) }
    func drainIncrementalChanges() { inner.drainIncrementalChanges() }
}
