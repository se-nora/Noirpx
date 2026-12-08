/// Tests for CaveRun core session.
/// Covers idle stability, live replay, determinism, mutations, paint rules,
/// and that existing BeaconRun/character tests still pass.
@testable import SimulationCore
import XCTest

final class CaveRunTests: XCTestCase {
    // MARK: - Idle stability

    /// Character stays grounded at spawn for 60 ticks with no input (seed 1).
    func testIdleStaysAtSpawn_1() throws {
        for (width, height) in [(256, 128), (128, 64)] {
            var run = try CaveRun(seed: 1, width: width, height: height)

            for tick in 1...60 {
                try run.advance(horizontal: 0, jump: false)
                XCTAssertTrue(run.character.grounded, "Not grounded at idle tick \(tick), seed 1, size \(width)×\(height)")
                XCTAssertEqual(run.character.position, run.world.spawn, "Position drifted at idle tick \(tick), seed 1, size \(width)×\(height)")
            }
        }
    }

    /// Character stays grounded at spawn for 60 ticks with no input (seed 42).
    func testIdleStaysAtSpawn_42() throws {
        for (width, height) in [(256, 128), (128, 64)] {
            var run = try CaveRun(seed: 42, width: width, height: height)

            for tick in 1...60 {
                try run.advance(horizontal: 0, jump: false)
                XCTAssertTrue(run.character.grounded, "Not grounded at idle tick \(tick), seed 42, size \(width)×\(height)")
                XCTAssertEqual(run.character.position, run.world.spawn, "Position drifted at idle tick \(tick), seed 42, size \(width)×\(height)")
            }
        }
    }

    // MARK: - Replay engine with body and harmful checks (mirrors CaveSpawnReplayTests)

    private enum ReplayOutcome: Equatable {
        case descended(Int)
        case died
        case bodyOverlap(tick: Int, phase: String)
        case harmfulBody(tick: Int, phase: String)
        case idleFailed(tick: Int, reason: String)
    }

    private let harmfulMaterials: Set<Material> = [.fire, .lava, .acid, .magicLiquid]

    private func world(extra: [(CellPosition, Material)] = []) throws -> SimulationSnapshot {
        var simulation = Simulation(seed: 42)
        for x in -30...30 {
            try simulation.enqueue(.init(tick: 1, position: .init(x: x, y: -2), material: .solid))
        }
        for (position, material) in extra {
            try simulation.enqueue(.init(tick: 1, position: position, material: material))
        }
        try simulation.advance(activeChunks: ChunkRegion(x: 100...100, y: 100...100))
        return simulation.snapshot
    }

    private func landed(in snapshot: SimulationSnapshot) throws -> FixtureCharacter {
        var character = FixtureCharacter()
        for _ in 0..<40 {
            try character.advance(snapshot: snapshot, horizontal: 0, jump: false)
        }
        XCTAssertEqual(character.position.y, -1)
        XCTAssertTrue(character.grounded)
        return character
    }

    private func isHarmful(_ material: Material, at position: CellPosition, snapshot: SimulationSnapshot) -> Bool {
        if harmfulMaterials.contains(material) { return true }
        if material != .empty {
            do {
                let thermal = try snapshot.thermalState(at: position)
                if thermal.isBurning { return true }
            } catch {
                // Out of bounds treated as not harmful
            }
        }
        return false
    }

    private func checkBodyOverlapAndHarmful(
        run: CaveRun,
        tick: Int,
        phase: String
    ) -> ReplayOutcome? {
        let snapshot = run.simulation.snapshot
        let charPos = run.character.position

        for by in 0..<FixtureCharacter.height {
            for bx in 0..<FixtureCharacter.width {
                let cellPos = CellPosition(x: charPos.x + bx, y: charPos.y + by)
                do {
                    let material = try snapshot.material(at: cellPos)
                    if material.blocksCharacter {
                        return .bodyOverlap(tick: tick, phase: phase)
                    }
                    if isHarmful(material, at: cellPos, snapshot: snapshot) {
                        return .harmfulBody(tick: tick, phase: phase)
                    }
                } catch {
                    // Out of bounds treated as empty (no overlap, no harm)
                }
            }
        }
        return nil
    }

    private func replay(
        seed: UInt64, width: Int, height: Int,
        expectedMinDescent: Int? = nil
    ) throws -> (ReplayOutcome, Int) {
        var run = try CaveRun(seed: seed, width: width, height: height)
        let maxTicks = 200

        // Idle phase: 60 ticks, character should stay grounded at spawn
        for t in 1...60 {
            try run.advance(horizontal: 0, jump: false)
            if run.outcome == .died { return (.died, run.world.spawn.y - run.character.position.y) }
            if run.outcome != .playing { return (.idleFailed(tick: t, reason: "outcome \(run.outcome)"), run.world.spawn.y - run.character.position.y) }
            if let issue = checkBodyOverlapAndHarmful(run: run, tick: t, phase: "idle") { return (issue, run.world.spawn.y - run.character.position.y) }
        }

        // Walk phase: 7 ticks of horizontal -1
        for t in 1...7 {
            try run.advance(horizontal: -1, jump: false)
            if run.outcome != .playing { return (.died, run.world.spawn.y - run.character.position.y) }
            if let issue = checkBodyOverlapAndHarmful(run: run, tick: 60 + t, phase: "walk") { return (issue, run.world.spawn.y - run.character.position.y) }
        }

        // Fall phase: horizontal 0 until grounded or maxTicks
        var fallTicks = 0
        while fallTicks < maxTicks {
            fallTicks += 1
            try run.advance(horizontal: 0, jump: false)
            if run.outcome == .died {
                return (.died, run.world.spawn.y - run.character.position.y)
            }
            if let issue = checkBodyOverlapAndHarmful(run: run, tick: 67 + fallTicks, phase: "fall") { return (issue, run.world.spawn.y - run.character.position.y) }
            if run.character.grounded {
                // Grounded but not fell → descended
                let descent = run.world.spawn.y - run.character.position.y
                if let expected = expectedMinDescent, descent >= expected {
                    if let issue = checkBodyOverlapAndHarmful(run: run, tick: 67 + fallTicks, phase: "fall") { return (issue, descent) }
                    return (.descended(descent), descent)
                }
                return (.descended(descent), descent)
            }
        }
        return (.descended(run.world.spawn.y - run.character.position.y), run.world.spawn.y - run.character.position.y)
    }

    /// 256×128 replay per seed (~2.4 s each). Default tier: seeds 1, 2, 3, 4, 42, 64.
    func testLiveReplay256x128_1() throws {
        let (outcome, descent) = try replay(seed: 1, width: 256, height: 128, expectedMinDescent: 32)
        XCTAssertTrue(outcome == .descended(descent) || outcome == .died, "Seed 1 256×128: \(outcome)")
        if case .descended = outcome { XCTAssertGreaterThanOrEqual(descent, 32) }
    }

    /// 256×128 replay per seed (~2.4 s each). Default tier.
    func testLiveReplay256x128_2() throws {
        let (outcome, descent) = try replay(seed: 2, width: 256, height: 128, expectedMinDescent: 32)
        XCTAssertTrue(outcome == .descended(descent) || outcome == .died, "Seed 2 256×128: \(outcome)")
        XCTAssertGreaterThanOrEqual(descent, 32)
    }

    /// 256×128 replay per seed (~2.4 s each). Default tier.
    func testLiveReplay256x128_3() throws {
        let (outcome, descent) = try replay(seed: 3, width: 256, height: 128, expectedMinDescent: 32)
        XCTAssertTrue(outcome == .descended(descent) || outcome == .died, "Seed 3 256×128: \(outcome)")
        XCTAssertGreaterThanOrEqual(descent, 32)
    }

    /// 256×128 replay per seed (~2.4 s each). Default tier.
    func testLiveReplay256x128_4() throws {
        let (outcome, descent) = try replay(seed: 4, width: 256, height: 128, expectedMinDescent: 32)
        XCTAssertTrue(outcome == .descended(descent) || outcome == .died, "Seed 4 256×128: \(outcome)")
        XCTAssertGreaterThanOrEqual(descent, 32)
    }

    /// 256×128 replay per seed (~2.4 s each). Default tier.
    func testLiveReplay256x128_42() throws {
        let (outcome, descent) = try replay(seed: 42, width: 256, height: 128, expectedMinDescent: 32)
        XCTAssertTrue(outcome == .descended(descent) || outcome == .died, "Seed 42 256×128: \(outcome)")
        XCTAssertGreaterThanOrEqual(descent, 32)
    }

    /// 256×128 replay per seed (~2.4 s each). Default tier.
    func testLiveReplay256x128_64() throws {
        let (outcome, descent) = try replay(seed: 64, width: 256, height: 128, expectedMinDescent: 32)
        XCTAssertTrue(outcome == .descended(descent) || outcome == .died, "Seed 64 256×128: \(outcome)")
        XCTAssertGreaterThanOrEqual(descent, 32)
    }

    func testLiveReplay128x64_1() throws {
        let (outcome, descent) = try replay(seed: 1, width: 128, height: 64)
        XCTAssertTrue(outcome == .descended(descent) || outcome == .died, "Seed 1 128×64: \(outcome)")
    }

    func testLiveReplay128x64_2() throws {
        let (outcome, descent) = try replay(seed: 2, width: 128, height: 64)
        XCTAssertTrue(outcome == .descended(descent) || outcome == .died, "Seed 2 128×64: \(outcome)")
    }

    func testLiveReplay128x64_3() throws {
        let (outcome, descent) = try replay(seed: 3, width: 128, height: 64)
        XCTAssertTrue(outcome == .descended(descent) || outcome == .died, "Seed 3 128×64: \(outcome)")
    }

    func testLiveReplay128x64_4() throws {
        let (outcome, descent) = try replay(seed: 4, width: 128, height: 64)
        XCTAssertTrue(outcome == .descended(descent) || outcome == .died, "Seed 4 128×64: \(outcome)")
    }

    func testLiveReplay128x64_42() throws {
        let (outcome, descent) = try replay(seed: 42, width: 128, height: 64)
        XCTAssertTrue(outcome == .descended(descent) || outcome == .died, "Seed 42 128×64: \(outcome)")
    }

    func testLiveReplay128x64_64() throws {
        let (outcome, descent) = try replay(seed: 64, width: 128, height: 64)
        XCTAssertTrue(outcome == .descended(descent) || outcome == .died, "Seed 64 128×64: \(outcome)")
    }

    // MARK: - Deterministic replay

    /// Same seed, size, and inputs produce identical position sequence and snapshot digests.
    /// Different seeds produce divergent results. Uses walk+fall inputs per spec.
    /// Slow tier: full 256×128, 50-tick coverage.
    func testDeterministicReplay() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        // Test with seeds 1 and 42 as per spec
        for seed in [UInt64(1), UInt64(42)] {
            let width = 256
            let height = 128

            // Run A: walk left for 7 ticks, then fall with no horizontal input
            var runA = try CaveRun(seed: seed, width: width, height: height)
            var positionsA: [CellPosition] = []
            var digestsA: [UInt64] = []
            for tick in 1...50 {
                let horizontal = tick <= 7 ? -1 : 0
                let jump = false
                try runA.advance(horizontal: horizontal, jump: jump)
                positionsA.append(runA.character.position)
                digestsA.append(runA.simulation.snapshot.digest)
                if runA.outcome != .playing { break }
            }

            // Run B - same seed, size, inputs
            var runB = try CaveRun(seed: seed, width: width, height: height)
            var positionsB: [CellPosition] = []
            var digestsB: [UInt64] = []
            for tick in 1...50 {
                let horizontal = tick <= 7 ? -1 : 0
                let jump = false
                try runB.advance(horizontal: horizontal, jump: jump)
                positionsB.append(runB.character.position)
                digestsB.append(runB.simulation.snapshot.digest)
                if runB.outcome != .playing { break }
            }

            XCTAssertEqual(positionsA, positionsB, "Character positions diverge for seed \(seed)")
            XCTAssertEqual(digestsA, digestsB, "Snapshot digests diverge for seed \(seed)")
            comboCount += 2

            // Different seeds should produce different results (check both positions and digests)
            if seed == 1 {
                var runC = try CaveRun(seed: 42, width: width, height: height)
                var positionsC: [CellPosition] = []
                var digestsC: [UInt64] = []
                for tick in 1...50 {
                    let horizontal = tick <= 7 ? -1 : 0
                    let jump = false
                    try runC.advance(horizontal: horizontal, jump: jump)
                    positionsC.append(runC.character.position)
                    digestsC.append(runC.simulation.snapshot.digest)
                    if runC.outcome != .playing { break }
                }
                XCTAssertNotEqual(positionsA, positionsC, "Different seeds (1 vs 42) produced identical positions")
                XCTAssertNotEqual(digestsA, digestsC, "Different seeds (1 vs 42) produced identical digests")
                comboCount += 1
            }
        }
        XCTAssertEqual(comboCount, 5, "Expected 5 run comparisons (2 same-seed + 1 cross-seed)")
    }

    /// What a scripted Cave Run observed, tick by tick, until its last tick or its death.
    private struct ScriptedCaveRunRecord {
        var positions: [CellPosition] = []
        /// Empty unless the run recorded digests.
        var digests: [UInt64] = []
        var healths: [Int] = []
        var outcome: CaveRun.Outcome = .playing

        /// One row `[digest, x, y, health]` per advanced tick, then one `[outcome]` row
        /// (`.playing` is 0, `.died` is 1). Requires a run that recorded digests.
        var replayTrace: ReplayTrace {
            precondition(digests.count == positions.count, "replayTrace needs a run with recordDigests: true")
            var trace: ReplayTrace = positions.indices.map { index in
                [digests[index], replayWord(positions[index].x), replayWord(positions[index].y), replayWord(healths[index])]
            }
            switch outcome {
            case .playing: trace.append([0])
            case .died: trace.append([1])
            }
            return trace
        }
    }

    /// Advances a Cave Run for up to `ticks` ticks with `jump: false`, recording
    /// position and health after every tick and stopping once the run is over.
    /// - Parameters:
    ///   - schedule: How the simulation runs its material pass.
    ///   - recordDigests: Whether to read `simulation.snapshot.digest` after every tick.
    ///   - horizontal: The horizontal input for the 1-based tick.
    private func scriptedCaveRun(seed: UInt64, width: Int, height: Int, ticks: Int,
                                 schedule: SimulationSchedule = .scan, recordDigests: Bool,
                                 horizontal: (Int) -> Int) throws -> ScriptedCaveRunRecord {
        var run = try CaveRun(seed: seed, width: width, height: height, schedule: schedule)
        var record = ScriptedCaveRunRecord()
        for tick in 1...ticks {
            try run.advance(horizontal: horizontal(tick), jump: false)
            record.positions.append(run.character.position)
            if recordDigests { record.digests.append(run.simulation.snapshot.digest) }
            record.healths.append(run.health)
            if run.outcome != .playing { break }
        }
        record.outcome = run.outcome
        return record
    }

    /// Default-tier deterministic-replay proxy: same-seed equality at 128×64 over 20 ticks.
    func testDeterministicReplayQuick_128x64() throws {
        let width = 128
        let height = 64

        func runPositions(seed: UInt64) throws -> ([CellPosition], [UInt64]) {
            let record = try scriptedCaveRun(seed: seed, width: width, height: height, ticks: 20,
                                             recordDigests: true) { $0 <= 7 ? -1 : 0 }
            return (record.positions, record.digests)
        }

        let (positionsA, digestsA) = try runPositions(seed: 1)
        let (positionsB, digestsB) = try runPositions(seed: 1)
        XCTAssertEqual(positionsA, positionsB, "Character positions diverge for same seed")
        XCTAssertEqual(digestsA, digestsB, "Snapshot digests diverge for same seed")

        let (_, digestsC) = try runPositions(seed: 42)
        // Cross-seed divergence: digests differ (worlds are different). Character
        // positions stay identical at this size because both fall out of bounds the
        // same way; position divergence is covered by the 256×128 method below.
        XCTAssertNotEqual(digestsA, digestsC, "Different seeds (1 vs 42) produced identical snapshot digests")
    }

    /// Default-tier deterministic-replay proxy: cross-seed divergence at 256×128.
    /// Seeds share the spawn template, so positions only diverge below it.
    func testDeterministicReplayCrossSeed_256x128() throws {
        let width = 256
        let height = 128

        func runPositions(seed: UInt64) throws -> ([CellPosition], [UInt64]) {
            let record = try scriptedCaveRun(seed: seed, width: width, height: height, ticks: 120,
                                             recordDigests: true) { $0 <= 7 ? -1 : 0 }
            return (record.positions, record.digests)
        }

        let (positionsA, digestsA) = try runPositions(seed: 1)
        let (positionsC, digestsC) = try runPositions(seed: 42)
        XCTAssertNotEqual(positionsA, positionsC, "Different seeds (1 vs 42) produced identical positions")
        XCTAssertNotEqual(digestsA, digestsC, "Different seeds (1 vs 42) produced identical snapshot digests")
    }

    /// Quick scenario under `.phased(workers:)`: walk then fall, seeds 1 then 42,
    /// 20 ticks each at 128×64, identical on workers 1, 2 and 4.
    func testPhasedReplayQuick_128x64() throws {
        try assertPhasedReplayAgrees(key: "CaveRunTests/testPhasedReplayQuick_128x64") { schedule in
            try [1, 42].flatMap { seed in
                try scriptedCaveRun(seed: UInt64(seed), width: 128, height: 64, ticks: 20, schedule: schedule,
                                    recordDigests: true) { $0 <= 7 ? -1 : 0 }.replayTrace
            }
        }
    }

    /// Cross-seed scenario under `.phased(workers:)`: walk then fall, 120 ticks at 256×128,
    /// seed 1 only. Two seeds on three worker counts exceed the 3 s default-tier cap, and
    /// `testOneAndFourWorkersAgreeEveryTickOnScriptedCaveRun` covers seed 42 at this size.
    func testPhasedReplayCrossSeed_256x128() throws {
        try assertPhasedReplayAgrees(key: "CaveRunTests/testPhasedReplayCrossSeed_256x128") { schedule in
            try scriptedCaveRun(seed: 1, width: 256, height: 128, ticks: 120, schedule: schedule,
                                recordDigests: true) { $0 <= 7 ? -1 : 0 }.replayTrace
        }
    }

    // MARK: - Mutations (seed 42, 256×128)

    private struct MutatedRun {
        var run: CaveRun
    }

    private func makeMutatedRun(
        mutate: (inout [CellPosition: Material], CaveSpawnTemplate.Layout) -> Void
    ) throws -> MutatedRun {
        let (world, prePass) = caveMatrixCache.world(for: 42, width: 256, height: 128)
        guard prePass != nil else { XCTFail("prePass missing"); throw TestError.missingPrePass }
        guard let layout = CaveSpawnTemplate.layout(width: 256, height: 128) else { XCTFail("Layout missing"); throw TestError.missingLayout }

        var mutatedCells = world.cells
        mutate(&mutatedCells, layout)

        let mutatedWorld = CaveWorld(
            seed: world.seed,
            size: world.size,
            extents: world.extents,
            spawn: world.spawn,
            goal: world.goal,
            cells: mutatedCells,
            vaults: world.vaults
        )

        // Build simulation with mutated world
        var simulation = Simulation(seed: 42)
        let sortedCells = mutatedWorld.cells.keys.sorted { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }
        for pos in sortedCells {
            try simulation.enqueue(SimulationCommand(tick: 1, position: pos, material: mutatedWorld.cells[pos]!))
        }
        try simulation.advance()

        let character = FixtureCharacter(
            position: mutatedWorld.spawn,
            grounded: false,
            verticalVelocity: 0,
            verticalRemainder: 0
        )
        let fallLimit = mutatedWorld.extents.minY - 4

        // Use internal restoring initializer
        let run = CaveRun(
            seed: 42,
            size: mutatedWorld.size,
            world: mutatedWorld,
            character: character,
            outcome: .playing,
            simulation: simulation,
            fallLimit: fallLimit
        )

        return MutatedRun(run: run)
    }

    enum TestError: Error { case missingPrePass, missingLayout }

    private func runMutationTest(_ mutated: inout MutatedRun, maxTicks: Int = 200) -> (ReplayOutcome, Int) {
        // Idle phase
        for t in 1...60 {
            try? mutated.run.advance(horizontal: 0, jump: false)
            if mutated.run.outcome != .playing { return (.died, mutated.run.world.spawn.y - mutated.run.character.position.y) }
            if let issue = checkBodyOverlapAndHarmful(run: mutated.run, tick: t, phase: "idle") { return (issue, mutated.run.world.spawn.y - mutated.run.character.position.y) }
        }
        // Walk phase
        for t in 1...7 {
            try? mutated.run.advance(horizontal: -1, jump: false)
            if mutated.run.outcome != .playing { return (.died, mutated.run.world.spawn.y - mutated.run.character.position.y) }
            if let issue = checkBodyOverlapAndHarmful(run: mutated.run, tick: 60 + t, phase: "walk") { return (issue, mutated.run.world.spawn.y - mutated.run.character.position.y) }
        }
        // Fall phase
        var fallTicks = 0
        while fallTicks < maxTicks {
            fallTicks += 1
            try? mutated.run.advance(horizontal: 0, jump: false)
            if mutated.run.outcome == .died {
                return (.died, mutated.run.world.spawn.y - mutated.run.character.position.y)
            }
            if let issue = checkBodyOverlapAndHarmful(run: mutated.run, tick: 67 + fallTicks, phase: "fall") { return (issue, mutated.run.world.spawn.y - mutated.run.character.position.y) }
            if mutated.run.character.grounded {
                let descent = mutated.run.world.spawn.y - mutated.run.character.position.y
                if let issue = checkBodyOverlapAndHarmful(run: mutated.run, tick: 67 + fallTicks, phase: "fall") { return (issue, descent) }
                return (.descended(descent), descent)
            }
        }
        return (.descended(mutated.run.world.spawn.y - mutated.run.character.position.y), mutated.run.world.spawn.y - mutated.run.character.position.y)
    }

    func testPlugMutation() throws {
        // Plug: make 7 band cells at row pf-10 solid
        var mutated = try makeMutatedRun { cells, layout in
            let pf = layout.padFloorRow
            let plugRow = pf - 10
            for gx in layout.shaftLeftCol...layout.shaftRightCol {
                let wx = layout.originX + gx
                let wy = layout.originY + plugRow
                cells[CellPosition(x: wx, y: wy)] = .solid
            }
        }

        let (outcome, descent) = runMutationTest(&mutated)
        XCTAssertTrue(outcome == .descended(10) || outcome == .died,
                      "Plug mutation should cause descended(10) or death from fall damage, got \(outcome)")
        if case .descended(10) = outcome {
            XCTAssertEqual(descent, 10, "Descent should be 10 for plug mutation")
        }
    }

    func testNarrowMutation() throws {
        // Narrow: cols 8-10 solid for rows carveBottom...pf
        let (world, prePass) = caveMatrixCache.world(for: 42, width: 256, height: 128)
        guard let prePass = prePass else { XCTFail("prePass missing"); return }
        guard let layout = CaveSpawnTemplate.layout(width: 256, height: 128) else { XCTFail("Layout missing"); return }
        let termination = CaveSpawnTemplate.termination(layout: layout) { gx, gy in prePass[gy][gx] == .empty }

        var mutatedCells = world.cells
        for gy in termination.carveBottomRow...layout.padFloorRow {
            for gx in layout.shaftLeftCol...(layout.shaftLeftCol + 2) { // cols 8,9,10
                let wx = layout.originX + gx
                let wy = layout.originY + gy
                mutatedCells[CellPosition(x: wx, y: wy)] = .solid
            }
        }
        let mutatedWorld = CaveWorld(
            seed: world.seed, size: world.size, extents: world.extents,
            spawn: world.spawn, goal: world.goal, cells: mutatedCells,
            vaults: world.vaults
        )

        var simulation = Simulation(seed: 42)
        let sortedCells = mutatedWorld.cells.keys.sorted { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }
        for pos in sortedCells {
            try simulation.enqueue(SimulationCommand(tick: 1, position: pos, material: mutatedWorld.cells[pos]!))
        }
        try simulation.advance()

        let character = FixtureCharacter(
            position: mutatedWorld.spawn,
            grounded: false,
            verticalVelocity: 0,
            verticalRemainder: 0
        )
        let fallLimit = mutatedWorld.extents.minY - 4

        var run = CaveRun(
            seed: 42, size: mutatedWorld.size, world: mutatedWorld,
            character: character, outcome: .playing, simulation: simulation,
            fallLimit: fallLimit
        )

        // Idle phase
        for t in 1...60 {
            try run.advance(horizontal: 0, jump: false)
            if run.outcome != .playing { break }
            if let issue = checkBodyOverlapAndHarmful(run: run, tick: t, phase: "idle") { XCTFail("Body overlap/harmful during idle: \(issue)"); return }
        }
        // Walk phase
        for t in 1...7 {
            try run.advance(horizontal: -1, jump: false)
            if run.outcome != .playing { break }
            if let issue = checkBodyOverlapAndHarmful(run: run, tick: 60 + t, phase: "walk") { XCTFail("Body overlap/harmful during walk: \(issue)"); return }
        }
        // Fall phase
        var fallTicks = 0
        while fallTicks < 200 {
            fallTicks += 1
            try run.advance(horizontal: 0, jump: false)
            if run.outcome == .died {
                XCTFail("Narrow shaft should cause descended(0), got fell")
                return
            }
            if let issue = checkBodyOverlapAndHarmful(run: run, tick: 67 + fallTicks, phase: "fall") { XCTFail("Body overlap/harmful during fall: \(issue)"); return }
            if run.character.grounded {
                let descent = run.world.spawn.y - run.character.position.y
                XCTAssertEqual(descent, 0, "Narrow shaft should cause descent 0, got \(descent)")
                return
            }
        }
        let descent = run.world.spawn.y - run.character.position.y
        XCTAssertEqual(descent, 0, "Narrow shaft should cause descent 0, got \(descent)")
    }

    func testEmbeddedBlockMutation() throws {
        // Character walks away during walk phase, then falls shaft normally and reaches depth.
        var mutated = try makeMutatedRun { cells, layout in
            let blockGX = layout.bodyLeftCol + 2 // 19
            let blockGY = layout.bodyTopRow + 4 // pf+5
            let wx = layout.originX + blockGX
            let wy = layout.originY + blockGY
            cells[CellPosition(x: wx, y: wy)] = .solid
        }

        let (outcome, _) = runMutationTest(&mutated)
        XCTAssertEqual(outcome, .bodyOverlap(tick: 1, phase: "idle"), "Embedded block at spawn should cause bodyOverlap at tick 1 postPhysics, got \(outcome)")
    }

    func testHarmfulBranchMutation() throws {
        // Same cell as embedded block but magicLiquid (harmless per acceptance gap, but we detect it)
        // Character walks away during walk phase, then falls shaft normally and reaches depth.
        var mutated = try makeMutatedRun { cells, layout in
            let blockGX = layout.bodyLeftCol + 2 // 19
            let blockGY = layout.bodyTopRow + 4 // pf+5
            let wx = layout.originX + blockGX
            let wy = layout.originY + blockGY
            cells[CellPosition(x: wx, y: wy)] = .magicLiquid
        }

        let (outcome, _) = runMutationTest(&mutated)
        XCTAssertEqual(outcome, .harmfulBody(tick: 1, phase: "idle"), "Hazard at spawn should cause harmfulBody at tick 1 postPhysics, got \(outcome)")
    }

    // MARK: - Paint rules

    func testPaintDisabledAfterTerminalOutcome() throws {
        let run = try CaveRun(seed: 42, width: 256, height: 128)

        // Force fell by advancing until fall limit
        // Instead just verify paint is no-op after outcome is set via internal init
        var simulation = Simulation(seed: 42)
        let sortedCells = run.world.cells.keys.sorted { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }
        for pos in sortedCells {
            try simulation.enqueue(SimulationCommand(tick: 1, position: pos, material: run.world.cells[pos]!))
        }
        try simulation.advance()

        var fellRun = CaveRun(
            seed: 42, size: run.size, world: run.world,
            character: run.character, outcome: .died, simulation: simulation,
            fallLimit: run.fallLimit
        )

        let tickBefore = fellRun.simulation.snapshot.tick
        let digestBefore = fellRun.simulation.snapshot.digest
        try fellRun.paint(.sand, at: CellPosition(x: 0, y: 0))
        XCTAssertEqual(fellRun.outcome, .died)
        XCTAssertEqual(fellRun.simulation.snapshot.tick, tickBefore, "Tick should not advance after paint on terminal outcome")
        XCTAssertEqual(fellRun.simulation.snapshot.digest, digestBefore, "Digest should not change after paint on terminal outcome")
    }

    func testPaintBlockingInsideCharacterRejected() throws {
        var run = try CaveRun(seed: 42, width: 256, height: 128)
        let charPos = run.character.position
        // Paint solid inside character body (5x9)
        let bodyPos = CellPosition(x: charPos.x + 2, y: charPos.y + 4)
        let tickBefore = run.simulation.snapshot.tick
        let digestBefore = run.simulation.snapshot.digest
        try run.paint(.solid, at: bodyPos)
        // Should not throw, just silently rejected
        XCTAssertEqual(run.outcome, .playing)
        XCTAssertEqual(run.simulation.snapshot.tick, tickBefore, "Tick should not advance after paint rejected in body")
        XCTAssertEqual(run.simulation.snapshot.digest, digestBefore, "Digest should not change after paint rejected in body")
    }

    // MARK: - Host contract tests

    /// Camera target is character center (position + width/2, height/2) for both sizes.
    func testHostContractCameraTarget() throws {
        for (width, height) in [(256, 128), (128, 64)] {
            for seed in [1, 42] {
                let run = try CaveRun(seed: UInt64(seed), width: width, height: height)
                let cameraCenter = run.character.cameraCenter
                let expectedX = run.character.position.x + FixtureCharacter.width / 2
                let expectedY = run.character.position.y + FixtureCharacter.height / 2
                XCTAssertEqual(cameraCenter.x, expectedX, "Camera center X mismatch seed \(seed) \(width)×\(height)")
                XCTAssertEqual(cameraCenter.y, expectedY, "Camera center Y mismatch seed \(seed) \(width)×\(height)")
            }
        }
    }

    /// Terminal outcomes freeze advance and paint.
    func testHostContractOutcomeFreeze() throws {
        let run = try CaveRun(seed: 42, width: 256, height: 128)

        // Force fell
        var fellRun = CaveRun(
            seed: 42, size: run.size, world: run.world,
            character: run.character, outcome: .died,
            simulation: run.simulation,
            fallLimit: run.fallLimit
        )

        let tickBefore = fellRun.simulation.snapshot.tick
        let digestBefore = fellRun.simulation.snapshot.digest

        // advance should no-op
        try fellRun.advance(horizontal: 0, jump: false)
        XCTAssertEqual(fellRun.outcome, .died)
        XCTAssertEqual(fellRun.simulation.snapshot.tick, tickBefore)
        XCTAssertEqual(fellRun.simulation.snapshot.digest, digestBefore)

        // paint should no-op
        try fellRun.paint(.sand, at: CellPosition(x: 0, y: 0))
        XCTAssertEqual(fellRun.simulation.snapshot.tick, tickBefore)
        XCTAssertEqual(fellRun.simulation.snapshot.digest, digestBefore)
    }

    /// Restart with same seed produces identical world and character position.
    func testHostContractRestartSameSeed() throws {
        let seed = UInt64(42)
        let width = 256
        let height = 128

        let run1 = try CaveRun(seed: seed, width: width, height: height)
        let world1 = run1.world.cells
        let spawn1 = run1.world.spawn
        let charPos1 = run1.character.position

        let run2 = try CaveRun(seed: seed, width: width, height: height)
        let world2 = run2.world.cells
        let spawn2 = run2.world.spawn
        let charPos2 = run2.character.position

        XCTAssertEqual(world1, world2, "World cells differ on restart with same seed")
        XCTAssertEqual(spawn1, spawn2, "Spawn differs on restart with same seed")
        XCTAssertEqual(charPos1, charPos2, "Character position differs on restart with same seed")
    }

    /// New Run advances seed by golden ratio constant.
    func testHostContractNewRunSeedAdvance() throws {
        let seed = UInt64(42)
        let width = 256
        let height = 128
        let goldenRatio = UInt64(0x9e3779b97f4a7c15)

        let run1 = try CaveRun(seed: seed, width: width, height: height)
        let run2 = try CaveRun(seed: seed &+ goldenRatio, width: width, height: height)

        // Different seeds should produce different worlds
        XCTAssertNotEqual(run1.world.cells, run2.world.cells, "New Run seed should produce different world")
        XCTAssertNotEqual(run1.seed, run2.seed, "New Run seed should differ from original")
        XCTAssertEqual(run2.seed, seed &+ goldenRatio, "New Run seed should be original + golden ratio")
    }

    /// CaveRun.init throws on invalid size (below minimum playable).
    func testHostContractGenerateThrowOnInvalidSize() throws {
        // Below minimum width (layout requires width >= 30, height >= 56)
        XCTAssertThrowsError(try CaveRun(seed: 42, width: 20, height: 64)) { error in
            guard case SimulationError.worldGenerationFailed = error else {
                XCTFail("Expected worldGenerationFailed, got \(error)")
                return
            }
        }
        // Below minimum height
        XCTAssertThrowsError(try CaveRun(seed: 42, width: 64, height: 40)) { error in
            guard case SimulationError.worldGenerationFailed = error else {
                XCTFail("Expected worldGenerationFailed, got \(error)")
                return
            }
        }
        // Both below minimum
        XCTAssertThrowsError(try CaveRun(seed: 42, width: 20, height: 40)) { error in
            guard case SimulationError.worldGenerationFailed = error else {
                XCTFail("Expected worldGenerationFailed, got \(error)")
                return
            }
        }
        // Minimum playable 128×64 should succeed
        let run = try CaveRun(seed: 42, width: 128, height: 64)
        XCTAssertEqual(run.size.width, 128)
        XCTAssertEqual(run.size.height, 64)
    }

    /// Host error surfacing: init throw → errorMessage set pattern.
    func testHostContractErrorSurfacingInitThrow() throws {
        // This test documents the expected error type for host wiring
        // The actual host catches SimulationError.worldGenerationFailed
        XCTAssertThrowsError(try CaveRun(seed: 42, width: 64, height: 32)) { error in
            XCTAssertTrue(error is SimulationError, "Error should be SimulationError for host to surface")
        }
    }

    // MARK: - Health tests

    func testHealthStartsAtMaxHealth() throws {
        let run = try CaveRun(seed: 42, width: 128, height: 64)
        XCTAssertEqual(run.health, run.maxHealth)
        XCTAssertEqual(run.maxHealth, CaveRun.baseMaxHealth)
        XCTAssertEqual(run.maxHealth, 100)
        XCTAssertEqual(run.damageProtectionTimer, 0)
    }

    func testFireDamageReducesHealthAndSetsProtection() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        let p = run.character.position
        // Paint fire under the character's body cells
        for y in p.y..<(p.y + FixtureCharacter.height) {
            for x in p.x..<(p.x + FixtureCharacter.width) {
                try run.paint(.fire, at: CellPosition(x: x, y: y))
            }
        }
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, run.maxHealth - CaveRun.playerHitPointsPerDamageUnit)
        XCTAssertEqual(run.damageProtectionTimer, 30)
    }

    func testLavaDamageReducesHealthAndSetsProtection() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        let p = run.character.position
        for y in p.y..<(p.y + FixtureCharacter.height) {
            for x in p.x..<(p.x + FixtureCharacter.width) {
                try run.paint(.lava, at: CellPosition(x: x, y: y))
            }
        }
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, run.maxHealth - CaveRun.playerHitPointsPerDamageUnit)
        XCTAssertEqual(run.damageProtectionTimer, 30)
    }

    func testAcidDamageReducesHealthAndSetsProtection() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        let p = run.character.position
        for y in p.y..<(p.y + FixtureCharacter.height) {
            for x in p.x..<(p.x + FixtureCharacter.width) {
                try run.paint(.acid, at: CellPosition(x: x, y: y))
            }
        }
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, run.maxHealth - CaveRun.playerHitPointsPerDamageUnit)
        XCTAssertEqual(run.damageProtectionTimer, 30)
    }

    func testProtectionTimerBlocksSubsequentDamage() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        let p = run.character.position
        for y in p.y..<(p.y + FixtureCharacter.height) {
            for x in p.x..<(p.x + FixtureCharacter.width) {
                try run.paint(.fire, at: CellPosition(x: x, y: y))
            }
        }
        // First tick: damage applied, timer = 30
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, 100 - CaveRun.playerHitPointsPerDamageUnit)
        XCTAssertEqual(run.damageProtectionTimer, 30)

        // Repaint fire each tick (timer blocks damage while > 0)
        for _ in 0..<15 {
            for y in p.y..<(p.y + FixtureCharacter.height) {
                for x in p.x..<(p.x + FixtureCharacter.width) {
                    try run.paint(.fire, at: CellPosition(x: x, y: y))
                }
            }
            try run.advance(horizontal: 0, jump: false)
            // Timer decrements each tick; damage blocked while timer > 0
        }
        XCTAssertEqual(run.health, 100 - CaveRun.playerHitPointsPerDamageUnit)
        XCTAssertGreaterThanOrEqual(run.damageProtectionTimer, 0)
    }

    func testProtectionTimerExpiresAllowsDamage() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        let p = run.character.position
        for y in p.y..<(p.y + FixtureCharacter.height) {
            for x in p.x..<(p.x + FixtureCharacter.width) {
                try run.paint(.fire, at: CellPosition(x: x, y: y))
            }
        }
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, 100 - CaveRun.playerHitPointsPerDamageUnit)
        XCTAssertEqual(run.damageProtectionTimer, 30)

        // Advance 30 ticks until timer expires
        for _ in 0..<30 {
            try run.advance(horizontal: 0, jump: false)
        }
        // After timer expires, fire still under body → another damage tick
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, 100 - 2 * CaveRun.playerHitPointsPerDamageUnit)
    }

    func testProtectionTimerBoundaryExact() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        let p = run.character.position
        for y in p.y..<(p.y + FixtureCharacter.height) {
            for x in p.x..<(p.x + FixtureCharacter.width) {
                try run.paint(.fire, at: CellPosition(x: x, y: y))
            }
        }
        // First tick: damage applied, timer = 30
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, 100 - CaveRun.playerHitPointsPerDamageUnit)
        XCTAssertEqual(run.damageProtectionTimer, 30)

        // Advance 29 ticks → timer == 1, damage still blocked
        for _ in 0..<29 {
            for y in p.y..<(p.y + FixtureCharacter.height) {
                for x in p.x..<(p.x + FixtureCharacter.width) {
                    try run.paint(.fire, at: CellPosition(x: x, y: y))
                }
            }
            try run.advance(horizontal: 0, jump: false)
        }
        XCTAssertEqual(run.damageProtectionTimer, 1)
        XCTAssertEqual(run.health, 100 - CaveRun.playerHitPointsPerDamageUnit)

        // One more tick → timer reaches 0, damage applies
        for y in p.y..<(p.y + FixtureCharacter.height) {
            for x in p.x..<(p.x + FixtureCharacter.width) {
                try run.paint(.fire, at: CellPosition(x: x, y: y))
            }
        }
        try run.advance(horizontal: 0, jump: false)
        // Timer hits 0 during this tick → damage applies → timer resets to 30
        XCTAssertEqual(run.damageProtectionTimer, 30)
        XCTAssertEqual(run.health, 100 - 2 * CaveRun.playerHitPointsPerDamageUnit)
    }

    func testHealthZeroDies() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        // Paint fire under body each tick to sustain damage
        for _ in 0..<100 {
            let p = run.character.position
            for y in p.y..<(p.y + FixtureCharacter.height) {
                for x in p.x..<(p.x + FixtureCharacter.width) {
                    try run.paint(.fire, at: CellPosition(x: x, y: y))
                }
            }
            try run.advance(horizontal: 0, jump: false)
            if run.outcome == .died { break }
        }
        XCTAssertEqual(run.outcome, .died)
    }

    func testFrozenInputAfterDeath() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        // Paint fire under body each tick to sustain damage
        for _ in 0..<100 {
            let p = run.character.position
            for y in p.y..<(p.y + FixtureCharacter.height) {
                for x in p.x..<(p.x + FixtureCharacter.width) {
                    try run.paint(.fire, at: CellPosition(x: x, y: y))
                }
            }
            try run.advance(horizontal: 0, jump: false)
            if run.outcome == .died { break }
        }
        XCTAssertEqual(run.outcome, .died)
        // Further advance should no-op
        let tickBefore = run.simulation.snapshot.tick
        try run.advance(horizontal: 1, jump: true)
        XCTAssertEqual(run.simulation.snapshot.tick, tickBefore)
    }

    func testRestartRestoresHealth() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        // Paint fire under body each tick to sustain damage
        for _ in 0..<100 {
            let p = run.character.position
            for y in p.y..<(p.y + FixtureCharacter.height) {
                for x in p.x..<(p.x + FixtureCharacter.width) {
                    try run.paint(.fire, at: CellPosition(x: x, y: y))
                }
            }
            try run.advance(horizontal: 0, jump: false)
            if run.outcome == .died { break }
        }
        XCTAssertEqual(run.outcome, .died)
        // New Run restores health
        run = try CaveRun(seed: run.seed, width: 128, height: 64)
        XCTAssertEqual(run.health, run.maxHealth)
        XCTAssertEqual(run.damageProtectionTimer, 0)
        XCTAssertEqual(run.outcome, .playing)
    }

    func testFallDamageThresholds() throws {
        // Jumping in place deals zero damage.
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        try run.advance(horizontal: 0, jump: true)
        while run.character.grounded == false {
            try run.advance(horizontal: 0, jump: false)
        }
        XCTAssertEqual(run.health, run.maxHealth)

        // Fall distance end-to-end via FixtureCharacter: an airborne character
        // dropped from a known height lands once, measured from where it started.
        let snapshot = try world()
        let landingY = try landed(in: snapshot).position.y
        for height in [3, 30, 80] {
            var character = FixtureCharacter(position: CellPosition(x: 0, y: landingY + height))
            for _ in 0..<200 where !character.landedThisTick {
                try character.advance(snapshot: snapshot, horizontal: 0, jump: false)
            }
            XCTAssertTrue(character.landedThisTick)
            XCTAssertEqual(character.position.y, landingY)
            // The first 2 cells are at safe speed and do not accumulate.
            XCTAssertEqual(character.lastLandingFallDistance, height - 2)
        }
    }

    func testFallPastLimitIsDeath() throws {
        // Use test-only initializer to place character at fall limit boundaries.
        // Construct world + simulation once, then test two fallLimit scenarios.
        let seed: UInt64 = 42
        let width = 128
        let height = 64
        let generator = CaveWorldGenerator(seed: seed, width: width, height: height)
        let world = generator.generate()
        var simulation = Simulation(seed: seed)
        try generator.stamp(into: &simulation, tick: 1)
        try simulation.advance()

        // New fallLimit is at world boundary: world.extents.minY - 4
        let newFallLimit = world.extents.minY - 4

        // Scenario A: fallLimit >= character position.y → instant death on advance.
        // Place character at the fall limit boundary (world bottom - 4)
        let fallLimitAtBoundary = newFallLimit
        let characterAtLimit = FixtureCharacter(position: CellPosition(x: world.spawn.x, y: fallLimitAtBoundary))
        var runAtLimit = CaveRun(
            seed: seed, size: CaveWorldSize(width: width, height: height),
            world: world, character: characterAtLimit,
            outcome: CaveRun.Outcome.playing, simulation: simulation, fallLimit: fallLimitAtBoundary
        )
        try runAtLimit.advance(horizontal: 0, jump: false)
        XCTAssertEqual(runAtLimit.outcome, CaveRun.Outcome.died)
        // Further advances should not change state
        let digestAfterDeath = runAtLimit.simulation.snapshot.digest
        try runAtLimit.advance(horizontal: 0, jump: false)
        XCTAssertEqual(runAtLimit.outcome, CaveRun.Outcome.died)
        XCTAssertEqual(runAtLimit.simulation.snapshot.digest, digestAfterDeath)

        // Scenario B: fallLimit < character position.y → survives fall-limit check.
        // Place character one cell above the fall limit boundary
        let fallLimitOneAboveBoundary = newFallLimit + 1
        let characterAboveLimit = FixtureCharacter(position: CellPosition(x: world.spawn.x, y: fallLimitOneAboveBoundary))
        var runAboveLimit = CaveRun(
            seed: seed, size: CaveWorldSize(width: width, height: height),
            world: world, character: characterAboveLimit,
            outcome: CaveRun.Outcome.playing, simulation: simulation, fallLimit: fallLimitAtBoundary
        )
        try runAboveLimit.advance(horizontal: 0, jump: false)
        XCTAssertEqual(runAboveLimit.outcome, CaveRun.Outcome.playing)
    }

    // MARK: - Body-scan boundary

    /// touchesHazard checks every cell of the character body (width × height cells),
    /// not just the feet cell. A hazard at any body cell causes damage.
    func testTouchesHazardScansWholeBody() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        let pos = run.character.position

        // Place fire only at a body cell other than the feet (top-right cell).
        let hazardCell = CellPosition(x: pos.x + FixtureCharacter.width - 1, y: pos.y)
        try run.paint(.fire, at: hazardCell)
        try run.advance(horizontal: 0, jump: false)

        XCTAssertTrue(run.damageProtectionTimer > 0, "Fire at body cell should trigger damage + protection")
    }

    // MARK: - Determinism with health path

    /// Same seed, size, and inputs produce identical health trajectories and terminal
    /// outcomes across runs. This guards against any non-deterministic damage application.
    func testDeterministicReplayWithHealth() throws {
        let width = 128
        let height = 64

        func healthTrajectory(seed: UInt64) throws -> ([Int], CaveRun.Outcome) {
            let record = try scriptedCaveRun(seed: seed, width: width, height: height, ticks: 60,
                                             recordDigests: false) { _ in 0 }
            return (record.healths, record.outcome)
        }

        let (h1, o1) = try healthTrajectory(seed: 42)
        let (h2, o2) = try healthTrajectory(seed: 42)
        XCTAssertEqual(h1, h2, "Health trajectory must be deterministic for same seed")
        XCTAssertEqual(o1, o2, "Outcome must be deterministic for same seed")
    }

    /// The health scenario under `.phased(workers:)`: idle for 60 ticks, seed 42 at 128×64.
    func testPhasedReplayWithHealth() throws {
        try assertPhasedReplayAgrees(key: "CaveRunTests/testPhasedReplayWithHealth") { schedule in
            try scriptedCaveRun(seed: 42, width: 128, height: 64, ticks: 60, schedule: schedule,
                                recordDigests: true) { _ in 0 }.replayTrace
        }
    }

    // MARK: - Fall damage gating

    /// Fall damage is applied exactly once per landing. The tick after landing (still
    /// grounded, no transition) must not re-apply fall damage.
    func testFallDamageNotDoubleAppliedAfterLanding() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64)

        // Jump high to generate a non-trivial impact on landing.
        try run.advance(horizontal: 0, jump: true)
        while !run.character.grounded {
            try run.advance(horizontal: 0, jump: false)
        }
        let healthAfterFirstLanding = run.health

        // Continue advancing while still grounded (no airborne→grounded transition).
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false)
            XCTAssertEqual(run.health, healthAfterFirstLanding,
                           "No further fall damage should occur while already grounded")
        }
    }
    // MARK: - Explosion visibility

    /// Gunpowder painted next to fire explodes, leaving a visible crater
    /// (gunpowder consumed, neighbors cleared) and a blast flash sidecar.
    /// Seed 42, gunpowder at (10,10), fire at (11,10), sand at adjacent cells,
    /// advance once (the explosion drains in the same tick).
    func testGunpowderExplosionVisible() throws {
        var run = try CaveRun(seed: 42, width: 256, height: 128)

        // Paint gunpowder, adjacent fire, and destructible sand neighbors.
        try run.paint(.gunpowder, at: p(10, 10))
        try run.paint(.fire, at: p(11, 10))
        try run.paint(.sand, at: p(10, 9))
        try run.paint(.sand, at: p(9, 10))

        // Ignition and explosion resolve in the same tick as the paint: gunpowder
        // sees its burning neighbor during the material pass and the queued
        // explosion is drained before the tick publishes. A second idle tick
        // would reset lastBlastFlash (no pending explosions), hiding the flash.
        try run.advance(horizontal: 0, jump: false)

        // Gunpowder cell must be consumed (crater).
        let gunpowderCell = try run.simulation.snapshot.material(at: p(10, 10))
        XCTAssertNotEqual(gunpowderCell, .gunpowder, "Gunpowder cell must be consumed by explosion")

        // Blast flash sidecar must be non-empty (presentation effect emitted).
        XCTAssertFalse(run.simulation.snapshot.blastFlash.cells.isEmpty, "Blast flash must be emitted")

        // Character must not be harmed by a distant explosion (no-op seam).
        XCTAssertEqual(run.outcome, .playing)
    }

    // MARK: - Character explosion damage

    /// Gunpowder explosion at character's position (distance 0) kills the character.
    /// Gunpowder explosions have power 100. Character has 3 health. 100 > 3 → died.
    func testExplosionDamageAtCharacter() throws {
        var run = try CaveRun(seed: 1, width: 256, height: 128)
        let spawn = run.world.spawn

        // Paint gunpowder adjacent to spawn. Character body occupies [spawn.x..spawn.x+4] × [spawn.y..spawn.y+8].
        // Place gunpowder at spawn.x + 5, spawn.y (distance 1 from nearest body cell at spawn.x+4).
        // Paint fire adjacent to gunpowder to trigger explosion.
        let gunpowderPos = CellPosition(x: spawn.x + 5, y: spawn.y)
        let firePos = CellPosition(x: spawn.x + 6, y: spawn.y)

        try run.paint(.gunpowder, at: gunpowderPos)
        try run.paint(.fire, at: firePos)

        // Advance once: gunpowder sees fire, explodes (power 100), damages character.
        try run.advance(horizontal: 0, jump: false)

        // Damage = max(0, 100 - 1) = 99 > 3 → died
        XCTAssertEqual(run.health, 0)
        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.damageProtectionTimer, 30)
    }

    /// Gunpowder explosion at distance 10 from character (power 100) kills.
    /// Damage = 100 - 10 = 90 units (× 30 HP) > 100 HP → died.
    func testExplosionDamageDistanceScaled() throws {
        var run = try CaveRun(seed: 1, width: 256, height: 128)
        let spawn = run.world.spawn

        // Place gunpowder at distance 10 from spawn's right edge (spawn.x + 4 + 10 = spawn.x + 14).
        // Character body right edge at spawn.x + 4. Gunpowder at spawn.x + 14 → distance 10.
        let gunpowderPos = CellPosition(x: spawn.x + 14, y: spawn.y)
        let firePos = CellPosition(x: spawn.x + 15, y: spawn.y)

        try run.paint(.gunpowder, at: gunpowderPos)
        try run.paint(.fire, at: firePos)

        try run.advance(horizontal: 0, jump: false)

        // Damage = max(0, 100 - 10) = 90 units (× 30 HP) > 100 HP → died
        XCTAssertEqual(run.health, 0)
        XCTAssertEqual(run.outcome, .died)
    }

    /// Gunpowder explosion beyond effective radius (distance >= 100) deals no damage.
    /// At distance 110, damage = max(0, 100 - 110) = 0.
    func testExplosionDamageBeyondRadius() throws {
        var run = try CaveRun(seed: 1, width: 256, height: 128)
        let spawn = run.world.spawn

        // Place gunpowder far from character: spawn.x + 4 + 110 = spawn.x + 114.
        let gunpowderPos = CellPosition(x: spawn.x + 114, y: spawn.y)
        let firePos = CellPosition(x: spawn.x + 115, y: spawn.y)

        try run.paint(.gunpowder, at: gunpowderPos)
        try run.paint(.fire, at: firePos)

        try run.advance(horizontal: 0, jump: false)

        // Distance 110 >= power 100 → damage = 0
        XCTAssertEqual(run.health, run.maxHealth)
        XCTAssertEqual(run.outcome, .playing)
        XCTAssertEqual(run.damageProtectionTimer, 0)
    }

    /// Explosion event is consumed after being applied once (exactly-once semantics).
    /// Second advance with no new explosion applies no further damage.
    func testExplosionEventConsumedAfterApplication() throws {
        var run = try CaveRun(seed: 1, width: 256, height: 128)
        let spawn = run.world.spawn

        let gunpowderPos = CellPosition(x: spawn.x + 5, y: spawn.y)
        let firePos = CellPosition(x: spawn.x + 6, y: spawn.y)

        try run.paint(.gunpowder, at: gunpowderPos)
        try run.paint(.fire, at: firePos)

        try run.advance(horizontal: 0, jump: false)

        // First explosion killed character, event consumed.
        XCTAssertEqual(run.health, 0)
        XCTAssertEqual(run.outcome, .died)

        // Second advance with no new explosion → no further damage (already dead).
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, 0)
        XCTAssertEqual(run.outcome, .died)
    }

/// Deep descent test: continuous descent in a large cave for 5000+ ticks
    /// without spurious fellBelowLimit death. Verifies the fix for cave-depth-death-bugfix.
    func testDeepDescentNoSpuriousDeath() throws {
        let seed: UInt64 = 1
        let width = 256
        let height = 128
        let generator = CaveWorldGenerator(seed: seed, width: width, height: height)
        let world = generator.generate()
        var simulation = Simulation(seed: seed)
        try generator.stamp(into: &simulation, tick: 1)
        try simulation.advance()

        // Use the actual fallLimit from the world (world.extents.minY - 4)
        let fallLimit = world.extents.minY - 4
        let character = FixtureCharacter(position: world.spawn)
        var run = CaveRun(
            seed: seed, size: CaveWorldSize(width: width, height: height),
            world: world, character: character,
            outcome: CaveRun.Outcome.playing, simulation: simulation, fallLimit: fallLimit
        )

        // Phase 1: Walk off the spawn pad (7 ticks horizontal -1) to get into falling state
        for _ in 1...7 {
            try run.advance(horizontal: -1, jump: false)
            if run.outcome != CaveRun.Outcome.playing {
                XCTFail("Unexpected outcome during walk-off: \(run.outcome)")
                return
            }
        }

        // Phase 2: Continuous fall (horizontal 0) for 5000+ ticks
        let targetTicks = 5500
        for _ in 0..<targetTicks {
            try run.advance(horizontal: 0, jump: false)
            if run.outcome == CaveRun.Outcome.died {
                // If died, check if it's from fall damage (expected) or spurious fall limit
                let pos = run.character.position
                let runFallLimit = run.fallLimit
                // Spurious death if above world bottom + safety margin
                let worldBottom = world.extents.minY
                if pos.y > worldBottom + 10 {
                    XCTFail("Spurious fellBelowLimit death at depth \(pos.y), worldBottom=\(worldBottom), fallLimit=\(runFallLimit)")
                    return
                }
                // Legitimate death from falling off world bottom - this is expected
                return
            }
        }

        // After 5500 ticks, should still be alive (or died from legitimate fall off world bottom)
        XCTAssertEqual(run.outcome, CaveRun.Outcome.playing, "Player should survive 5500 ticks of continuous descent")
        // Verify descent occurred past the old fall limit at ~shaft depth.
        // The old fall limit was at world.spawn.y - termination.descent - 4 (max ~52 cells below spawn).
        // The new fall limit is at world.extents.minY - 4 (world bottom).
        // The character descends 33 cells in this seed, which is past the minimum shaft depth of 32.
        let descent = world.spawn.y - run.character.position.y
        XCTAssertGreaterThan(descent, 32, "Should have descended past minimum shaft depth (>32 cells), actual=\(descent)")
    }

    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }
}

// MARK: - Progress callback tests (256×128 world)

extension CaveRunTests {
    /// Simple thread-safe box for collecting progress events in tests.
    /// CaveRun.init calls the callback synchronously on the calling thread,
    /// so no real concurrency; this just satisfies Swift 6 @Sendable capture rules.
    private final class EventBox: @unchecked Sendable {
        var events: [SimulationProgress] = []
    }

    /// CaveRun init with progressCallback produces deterministic events and
    /// does not affect sessionDigest or snapshot.digest.
    func testCaveRunInitDeterminismWithProgressCallback() throws {
        let seed: UInt64 = 12345
        let width = 256
        let height = 128

        // Run WITHOUT callback
        let runNoCB = try CaveRun(seed: seed, width: width, height: height)
        let digestNoCB = runNoCB.sessionDigest
        let snapshotDigestNoCB = runNoCB.simulation.snapshot.digest

        // Run WITH callback - capture events
        let capturedEvents = EventBox()
        let runWithCB = try CaveRun(
            seed: seed, width: width, height: height
        ) { event in
            capturedEvents.events.append(event)
        }
        let digestWithCB = runWithCB.sessionDigest
        let snapshotDigestWithCB = runWithCB.simulation.snapshot.digest

        // Digests must match (callback is pure observation, no RNG consumed)
        XCTAssertEqual(digestWithCB, digestNoCB, "progressCallback must not affect sessionDigest")
        XCTAssertEqual(snapshotDigestWithCB, snapshotDigestNoCB, "progressCallback must not affect snapshot.digest")

        // Run again with callback - events must be identical
        let capturedEvents2 = EventBox()
        _ = try CaveRun(
            seed: seed, width: width, height: height
        ) { event in
            capturedEvents2.events.append(event)
        }
        XCTAssertEqual(capturedEvents.events, capturedEvents2.events, "Progress events must be identical for same seed")
    }

    /// WorldGen progress emits monotonic numeric current 0..4 with total==4 and messages.
    func testWorldGenProgressEmitsMonotonicNumeric() throws {
        let seed: UInt64 = 98765
        let width = 256
        let height = 128

        let capturedEvents = EventBox()
        _ = try CaveRun(
            seed: seed, width: width, height: height
        ) { event in
            capturedEvents.events.append(event)
        }

        let worldGenEvents = capturedEvents.events.filter { $0.stage == .worldGen }
        XCTAssertGreaterThanOrEqual(worldGenEvents.count, 5, "Expected 5 worldGen stages (0..4)")

        // Check monotonic current 0..4
        var prevCurrent = -1
        for event in worldGenEvents {
            guard let current = event.current, let total = event.total else {
                XCTFail("worldGen event missing current/total: \(event)")
                continue
            }
            XCTAssertEqual(total, 4, "worldGen total must be 4")
            XCTAssertTrue(current >= 0 && current <= 4, "worldGen current must be 0..4, got \(current)")
            XCTAssertGreaterThan(current, prevCurrent, "worldGen current must increase monotonically: \(prevCurrent) -> \(current)")
            XCTAssertNotNil(event.message, "worldGen event must have a message")
            prevCurrent = current
        }

        // At least one worldGen event has total > 1 (numeric criterion)
        XCTAssertTrue(worldGenEvents.contains { ($0.total ?? 0) > 1 }, "At least one worldGen event must have total > 1")

        // Creature placement stages
        let creatureEvents = capturedEvents.events.filter { $0.stage == .creaturePlacement }
        XCTAssertEqual(creatureEvents.count, 3, "Expected 3 creaturePlacement stages (0,1,2)")
        for event in creatureEvents {
            guard let current = event.current, let total = event.total else {
                XCTFail("creaturePlacement event missing current/total: \(event)")
                continue
            }
            XCTAssertEqual(total, 2, "creaturePlacement total must be 2")
            XCTAssertTrue(current >= 0 && current <= 2, "creaturePlacement current must be 0..2, got \(current)")
            XCTAssertNotNil(event.message)
        }
    }

    // MARK: - Run Modifiers (hardcore, noSanctuary, pacifist)

    /// RunModifiers.none produces default behavior identical to current CaveRun init.
    func testRunModifiersNoneDefaultBehavior() throws {
        let seed: UInt64 = 42
        let runNone = try CaveRun(seed: seed, width: 256, height: 128, modifiers: .none)
        let runDefault = try CaveRun(seed: seed, width: 256, height: 128)

        XCTAssertEqual(runNone.health, runDefault.health)
        XCTAssertEqual(runNone.modifiers, .none)
        XCTAssertEqual(runDefault.modifiers, .none)
        XCTAssertFalse(runNone.modifiers.contains(.hardcore))
        XCTAssertFalse(runNone.modifiers.contains(.noSanctuary))
        XCTAssertFalse(runNone.modifiers.contains(.pacifist))
    }

    /// hardcore: health starts at 1.
    func testRunModifiersHardcoreHealthStartsAt1() throws {
        let seed: UInt64 = 42
        let run = try CaveRun(seed: seed, width: 256, height: 128, modifiers: .hardcore)

        XCTAssertEqual(run.health, 1, "hardcore should start health at 1")
        XCTAssertTrue(run.modifiers.contains(.hardcore))
    }

    /// pacifist: no creatures spawn.
    func testRunModifiersPacifistNoCreatures() throws {
        let seed: UInt64 = 42
        let runPacifist = try CaveRun(seed: seed, width: 256, height: 128, modifiers: .pacifist)
        let runNormal = try CaveRun(seed: seed, width: 256, height: 128, modifiers: .none)

        XCTAssertTrue(runPacifist.modifiers.contains(.pacifist))
        XCTAssertEqual(runPacifist.creatures.count, 0, "pacifist should spawn no creatures")
        XCTAssertGreaterThan(runNormal.creatures.count, 0, "normal run should spawn creatures")
    }

    /// makeSaveState() returns nil when .hardcore is set.
    @available(*, deprecated) // exercises the deprecated save/course API on purpose
    func testRunModifiersHardcoreMakeSaveStateReturnsNil() throws {
        let seed: UInt64 = 42
        let run = try CaveRun(seed: seed, width: 256, height: 128, modifiers: .hardcore)

        let saveBytes = try run.makeSaveState()
        XCTAssertNil(saveBytes, "makeSaveState should return nil for hardcore runs")

        // Non-hardcore run should not return nil.
        let runNormal = try CaveRun(seed: seed, width: 256, height: 128, modifiers: .none)
        let normalSaveBytes = try runNormal.makeSaveState()
        XCTAssertNotNil(normalSaveBytes, "makeSaveState should return bytes for non-hardcore runs")
    }

    /// Same seed + modifiers produces deterministic identical run (same digest, health, creatures).
    func testRunModifiersDeterministicWithModifiers() throws {
        let seed: UInt64 = 98765

        let modifiers: RunModifiers = [.hardcore, .noSanctuary, .pacifist]

        let run1 = try CaveRun(seed: seed, width: 256, height: 128, modifiers: modifiers)
        let run2 = try CaveRun(seed: seed, width: 256, height: 128, modifiers: modifiers)

        // Same seed + same modifiers => identical health
        XCTAssertEqual(run1.health, run2.health)

        // Same seed + same modifiers => same creature count
        XCTAssertEqual(run1.creatures.count, run2.creatures.count)

        // Same seed + same modifiers => same snapshot digest
        XCTAssertEqual(run1.simulation.snapshot.digest, run2.simulation.snapshot.digest)
    }

    /// RunModifiers can combine flags (hardcore + pacifist).
    func testRunModifiersCombinedFlags() throws {
        let seed: UInt64 = 42
        let combined: RunModifiers = [.hardcore, .pacifist]
        let run = try CaveRun(seed: seed, width: 256, height: 128, modifiers: combined)

        XCTAssertTrue(run.modifiers.contains(.hardcore))
        XCTAssertTrue(run.modifiers.contains(.pacifist))
        XCTAssertFalse(run.modifiers.contains(.noSanctuary))
        XCTAssertEqual(run.health, 1)
        XCTAssertEqual(run.creatures.count, 0)
    }

    /// noSanctuary: sanctuary is skipped between levels; nextLevel() returns next level directly.
    func testRunModifiersNoSanctuarySkipsSanctuary() throws {
        let seed: UInt64 = 42
        var run = try CaveRun(seed: seed, width: 256, height: 128, modifiers: .noSanctuary)

        XCTAssertTrue(run.modifiers.contains(.noSanctuary))
        XCTAssertEqual(run.sanctuaryState, .notInSanctuary)

        // Simulate level completion.
        run.levelComplete = true

        // nextLevel should skip sanctuary and return the next level run directly.
        let nextRun = run.nextLevel(unlockedSpellIds: [])

        XCTAssertNotNil(nextRun, "nextLevel should return a run when noSanctuary is set and levelComplete is true")
        XCTAssertEqual(nextRun?.sanctuaryState, .notInSanctuary, "noSanctuary should keep sanctuaryState as notInSanctuary")
        XCTAssertEqual(nextRun?.level, 2, "Next level should be level 2")
        XCTAssertFalse(nextRun?.biomeName == "sanctuary", "Biome should not be sanctuary")

        // Non-noSanctuary run should enter sanctuary.
        var runNormal = try CaveRun(seed: seed, width: 256, height: 128, modifiers: .none)
        runNormal.levelComplete = true
        let sanctuaryRun = runNormal.nextLevel(unlockedSpellIds: [])

        XCTAssertNotNil(sanctuaryRun, "nextLevel should return sanctuary run for normal run")
        guard case .inSanctuary(let level, let shopInventory, let enteredAtTick) = sanctuaryRun?.sanctuaryState else {
            XCTFail("Normal run should enter sanctuary state")
            return
        }
        XCTAssertEqual(level, 2)
        XCTAssertEqual(shopInventory.generationSeed, seed)
        XCTAssertEqual(enteredAtTick, sanctuaryRun?.currentTick)
        XCTAssertEqual(sanctuaryRun?.biomeName, "sanctuary", "Biome should be sanctuary")
    }

    // MARK: - Exit-band completion rule (public API exposure and latch behavior)

    /// cellsToExitBand is publicly exposed and reflects distance to exit band.
    func testCellsToExitBandExposed() throws {
        let run = try CaveRun(seed: 1, width: 128, height: 64)
        // cellsToExitBand should be accessible and positive at start
        XCTAssertGreaterThan(run.cellsToExitBand, 0)
        // Verify it's computed from exitBandY
        let expectedBandY = run.world.extents.minY + run.size.height / CaveRun.completionBandFraction
        XCTAssertEqual(run.exitBandY, expectedBandY)
        XCTAssertEqual(run.cellsToExitBand, run.character.position.y - run.exitBandY)
    }

    /// Latch: no damage or death after levelComplete becomes true.
    func testLevelCompleteLatchNoDamageAfter() throws {
        var run = try CaveRun(seed: 1, width: 128, height: 64)
        let bandY = run.character.position.y - run.cellsToExitBand
        run.character = FixtureCharacter(position: CellPosition(x: run.world.spawn.x, y: bandY))
        // First tick: completion latches
        try run.advance(horizontal: 0, jump: false)
        XCTAssertTrue(run.isLevelComplete)
        let healthAfterLatch = run.health
        // Paint fire under character
        for y in bandY..<(bandY + FixtureCharacter.height) {
            for x in run.world.spawn.x..<(run.world.spawn.x + FixtureCharacter.width) {
                try run.paint(.fire, at: CellPosition(x: x, y: y))
            }
        }
        // Second tick: should no-op due to latch, no damage
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, healthAfterLatch, "No damage after completion latch")
        XCTAssertEqual(run.outcome, .playing)
    }
}
