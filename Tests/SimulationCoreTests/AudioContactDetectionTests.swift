import XCTest
@testable import SimulationCore

/// Material-contact audio detected on the default schedule: what counts as a contact,
/// what never does, the per-bucket fire cadence, the per-tick cap and its ranking,
/// and that detection never changes the simulated world.
final class AudioContactDetectionTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    private final class CountingPlayback: AudioPlayback, @unchecked Sendable {
        private var _events: [AudioEvent] = []
        private let lock = NSLock()
        var events: [AudioEvent] {
            lock.lock()
            defer { lock.unlock() }
            return _events
        }
        func play(_ event: AudioEvent) {
            lock.lock()
            _events.append(event)
            lock.unlock()
        }
        func clear() {
            lock.lock()
            _events.removeAll()
            lock.unlock()
        }
    }

    private struct Contact: Equatable {
        let tick: UInt64
        let material: Material
        let secondary: Material?
        let position: CellPosition
        let intensity: UInt8
    }

    private func contacts(_ playback: CountingPlayback) -> [Contact] {
        playback.events.compactMap { event in
            guard case .materialContact(let material, let secondary, let position, let intensity, let tick) = event else {
                return nil
            }
            return Contact(tick: tick, material: material, secondary: secondary, position: position, intensity: intensity)
        }
    }

    private func contacts(_ playback: CountingPlayback, tick: UInt64) -> [Contact] {
        contacts(playback).filter { $0.tick == tick }
    }

    private func sink(_ sim: inout Simulation) -> CountingPlayback {
        let playback = CountingPlayback()
        sim.audioPlayback = playback
        return playback
    }

    private func advance(_ sim: inout Simulation, ticks: Int, characterPosition: CellPosition? = nil) throws {
        for _ in 0..<ticks {
            try sim.advance(characterPosition: characterPosition)
        }
    }

    private func fill(_ sim: inout Simulation, _ material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>) {
        for cellY in y {
            for cellX in x {
                sim.set(material, at: p(cellX, cellY))
            }
        }
    }

    /// Lava that can pay for exactly one boil before it hardens at (x, y)
    /// beside water at (x + 1, y), floored and walled in solid. It boils the water and
    /// hardens on its first turn, so the cup plays one lava + water contact, at the water
    /// cell. Multi-boil lava is covered by LavaQuenchTests.
    private func lavaWaterCup(_ sim: inout Simulation, x: Int, y: Int) {
        fill(&sim, .solid, x: (x - 1)...(x + 2), y: (y - 1)...(y - 1))
        sim.set(.solid, at: p(x - 1, y))
        sim.set(.solid, at: p(x + 2, y))
        sim.set(.lava, at: p(x, y), thermal: .lava(energyAboveHardening: ThermalCellState.waterBoilPrice))
        sim.set(.water, at: p(x + 1, y))
    }

    /// An isolated burning pitch cell: stationary, burns out after 64 turns.
    private func burningPitch(_ sim: inout Simulation, at position: CellPosition) {
        sim.set(.pitch, at: position, thermal: ThermalCellState(ignitionUnits: 200, isBurning: true))
    }

    private func bucketX(_ x: Int) -> Int { ContactBucket(containing: p(x, 0)).x }

    // MARK: - C1: contacts that play

    func testLavaNextToWaterEmitsLavaWaterInItsBucket() throws {
        var sim = Simulation(seed: 1)
        lavaWaterCup(&sim, x: 20, y: 4)
        let playback = sink(&sim)
        try advance(&sim, ticks: 5)

        XCTAssertEqual(contacts(playback), [Contact(tick: 1, material: .lava, secondary: .water, position: p(21, 4), intensity: 200)])
        XCTAssertEqual(ContactBucket(containing: p(21, 4)), ContactBucket(containing: p(16, 0)))
        XCTAssertEqual(sim.material(at: p(20, 4)), .solid)
        XCTAssertNotEqual(sim.material(at: p(21, 4)), .water)
    }

    func testAcidOnSolidEmitsAcidSolid() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 3...5, y: 3...3)
        sim.set(.solid, at: p(3, 4))
        sim.set(.solid, at: p(5, 4))
        sim.set(.acid, at: p(4, 4))
        let playback = sink(&sim)
        try advance(&sim, ticks: 5)

        XCTAssertEqual(contacts(playback), [Contact(tick: 1, material: .acid, secondary: .solid, position: p(4, 3), intensity: 180)])
    }

    func testAcidOnCorpseEmitsAcidCorpse() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 3...5, y: 2...2)
        sim.set(.solid, at: p(3, 3))
        sim.set(.solid, at: p(5, 3))
        sim.set(.solid, at: p(3, 4))
        sim.set(.solid, at: p(5, 4))
        sim.set(.corpse, at: p(4, 3))
        sim.set(.acid, at: p(4, 4))
        let playback = sink(&sim)
        try advance(&sim, ticks: 5)

        XCTAssertEqual(contacts(playback), [Contact(tick: 1, material: .acid, secondary: .corpse, position: p(4, 3), intensity: 180)])
    }

    func testBloodNextToSlimeEmitsBloodSlime() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 3...6, y: 3...3)
        sim.set(.solid, at: p(3, 4))
        sim.set(.solid, at: p(6, 4))
        sim.set(.blood, at: p(4, 4))
        sim.set(.slime, at: p(5, 4))
        let playback = sink(&sim)
        try advance(&sim, ticks: 5)

        XCTAssertEqual(contacts(playback), [Contact(tick: 1, material: .blood, secondary: .slime, position: p(5, 4), intensity: 160)])
    }

    func testFireQuenchedByWaterEmitsExactlyFireWater() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 3...6, y: 3...3)
        sim.set(.solid, at: p(3, 4))
        sim.set(.solid, at: p(6, 4))
        sim.set(.fire, at: p(4, 4))
        sim.set(.water, at: p(5, 4))
        let playback = sink(&sim)
        try sim.advance()

        XCTAssertEqual(contacts(playback), [Contact(tick: 1, material: .fire, secondary: .water, position: p(5, 4), intensity: 150)])
    }

    func testFireNextToWaterEmitsAtMostOneFireWaterPerBucketPerTick() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 1...10, y: 3...3)
        fill(&sim, .solid, x: 1...1, y: 4...6)
        fill(&sim, .solid, x: 10...10, y: 4...6)
        fill(&sim, .water, x: 2...9, y: 4...4)
        fill(&sim, .fire, x: 2...9, y: 5...5)
        let playback = sink(&sim)
        try advance(&sim, ticks: 5)

        let fireWater = contacts(playback).filter { $0.material == .fire && $0.secondary == .water }
        XCTAssertEqual(fireWater.filter { $0.tick == 1 }.count, 1)
        for tick in UInt64(1)...5 {
            let buckets = fireWater.filter { $0.tick == tick }.map { ContactBucket(containing: $0.position) }
            XCTAssertEqual(Set(buckets).count, buckets.count, "tick \(tick) repeated a (fire, water) bucket")
        }
    }

    func testBurningOilQuenchedByWaterEmitsOilWater() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 3...6, y: 3...3)
        sim.set(.solid, at: p(3, 4))
        sim.set(.solid, at: p(6, 4))
        sim.set(.oil, at: p(4, 4), thermal: ThermalCellState(ignitionUnits: 200, isBurning: true))
        sim.set(.water, at: p(5, 4))
        let playback = sink(&sim)
        try advance(&sim, ticks: 5)

        XCTAssertEqual(contacts(playback), [Contact(tick: 1, material: .oil, secondary: .water, position: p(5, 4), intensity: 150)])
    }

    func testBurningCorpseQuenchedByWaterEmitsCorpseWater() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 3...6, y: 3...3)
        sim.set(.solid, at: p(3, 4))
        sim.set(.solid, at: p(6, 4))
        sim.set(.corpse, at: p(4, 4), thermal: ThermalCellState(ignitionUnits: 200, isBurning: true))
        sim.set(.water, at: p(5, 4))
        let playback = sink(&sim)
        try advance(&sim, ticks: 5)

        XCTAssertEqual(contacts(playback), [Contact(tick: 1, material: .corpse, secondary: .water, position: p(5, 4), intensity: 150)])
    }

    func testHotButNotBurningOilNextToWaterEmitsNothing() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 3...6, y: 3...3)
        sim.set(.solid, at: p(3, 4))
        sim.set(.solid, at: p(6, 4))
        sim.set(.oil, at: p(4, 4), thermal: ThermalCellState(ignitionUnits: 76))
        sim.set(.water, at: p(5, 4))
        let playback = sink(&sim)
        try advance(&sim, ticks: 5)

        XCTAssertEqual(contacts(playback), [])
        XCTAssertNotEqual(sim.material(at: p(5, 4)), .water, "the hot oil should still steam the water")
    }

    func testMagicLiquidTransformEmitsMagicLiquidAndTarget() throws {
        var sim = Simulation(seed: 1)
        sim.set(.solid, at: p(4, 2))
        sim.set(.solid, at: p(4, 3))
        sim.set(.magicLiquid, at: p(4, 4))
        let playback = sink(&sim)
        try sim.advance()

        XCTAssertEqual(contacts(playback), [Contact(tick: 1, material: .magicLiquid, secondary: .solid, position: p(4, 3), intensity: 140)])
        XCTAssertEqual(sim.material(at: p(4, 3)), .sand)
    }

    func testBurningOilThatFlowsStillCountsAsBurning() throws {
        var sim = Simulation(seed: 1)
        sim.set(.oil, at: p(4, 8), thermal: ThermalCellState(ignitionUnits: 200, isBurning: true))
        let playback = sink(&sim)
        try sim.advance()

        XCTAssertEqual(sim.material(at: p(4, 8)), .empty, "the burning oil should have flowed")
        XCTAssertEqual(contacts(playback), [Contact(tick: 1, material: .oil, secondary: .fire, position: p(4, 8),
                                                    intensity: MaterialContact.sustainedFireIntensity)])
    }

    // MARK: - C2: movement, phase changes and spawns stay silent

    /// The bottom row lands at once and plays one event. Cells that slid off the
    /// block's edges on the first two ticks fall behind it and land on open water
    /// beside it, one tick apart.
    func testSandFallingIntoWaterEmitsOneSplashPerLanding() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 0...12, y: 0...0)
        fill(&sim, .solid, x: 0...0, y: 1...6)
        fill(&sim, .solid, x: 12...12, y: 1...6)
        fill(&sim, .water, x: 1...11, y: 1...3)
        fill(&sim, .sand, x: 4...8, y: 10...12)
        let playback = sink(&sim)
        try advance(&sim, ticks: 60)

        XCTAssertEqual(contacts(playback), [
            Contact(tick: 5, material: .sand, secondary: .water, position: p(4, 4), intensity: 128),
            Contact(tick: 6, material: .sand, secondary: .water, position: p(3, 4), intensity: 128),
            Contact(tick: 7, material: .sand, secondary: .water, position: p(10, 4), intensity: 128)
        ])
    }

    func testSandSwappingDiagonallyAndSidewaysIntoWaterEmitsNothing() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 0...16, y: 0...0)
        fill(&sim, .solid, x: 0...0, y: 1...10)
        fill(&sim, .solid, x: 16...16, y: 1...10)
        fill(&sim, .water, x: 1...15, y: 1...2)
        fill(&sim, .sand, x: 7...9, y: 3...8)
        let playback = sink(&sim)
        try advance(&sim, ticks: 60)

        XCTAssertEqual(contacts(playback), [])
        let sandInWater = (1...15).flatMap { x in (1...2).map { y in p(x, y) } }.filter { sim.material(at: $0) == .sand }
        XCTAssertFalse(sandInWater.isEmpty, "the sand should have swapped into cells that held water")
    }

    func testFlowingWaterEmitsNothing() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 0...20, y: 0...0)
        fill(&sim, .water, x: 9...11, y: 4...12)
        let playback = sink(&sim)
        try advance(&sim, ticks: 60)

        XCTAssertEqual(contacts(playback), [])
    }

    func testSteamCondensingEmitsNothing() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 1...9, y: 2...2)
        fill(&sim, .solid, x: 1...9, y: 9...9)
        fill(&sim, .solid, x: 1...1, y: 3...8)
        fill(&sim, .solid, x: 9...9, y: 3...8)
        for x in 2...8 {
            sim.set(.steam, at: p(x, 6), thermal: ThermalCellState(temperature: 1280, latentHeat: -440))
        }
        let playback = sink(&sim)
        try advance(&sim, ticks: 60)

        XCTAssertEqual(contacts(playback), [])
        let water = (2...8).flatMap { x in (3...8).map { y in p(x, y) } }.filter { sim.material(at: $0) == .water }
        XCTAssertFalse(water.isEmpty, "the steam should have condensed")
    }

    func testFireExpiringEmitsNothing() throws {
        var sim = Simulation(seed: 1)
        sim.set(.fire, at: p(8, 8), thermal: ThermalCellState(fireElapsed: 31))
        let playback = sink(&sim)
        try sim.advance()

        XCTAssertEqual(sim.material(at: p(8, 8)), .empty)
        XCTAssertEqual(contacts(playback), [])
    }

    func testLavaSpawningFireIntoAirEmitsNothingOnSpawnTick() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 7...9, y: 7...7)
        sim.set(.solid, at: p(7, 8))
        sim.set(.solid, at: p(9, 8))
        sim.set(.lava, at: p(8, 8))
        let playback = sink(&sim)
        try sim.advance()

        XCTAssertEqual(sim.material(at: p(8, 9)), .fire)
        XCTAssertEqual(contacts(playback), [])

        try sim.advance()
        let second = contacts(playback, tick: 2)
        XCTAssertEqual(second.count, 1)
        XCTAssertEqual(second.first?.material, .fire)
        XCTAssertEqual(second.first?.secondary, nil)
    }

    /// A burning corpse at (8, 8), `40 - burnElapsed` ticks from burnout (two by
    /// default): floored, walled in solid, with the cell above (8, 9) empty or
    /// `solid` when `blockedAbove`.
    private func nearlyBurntCorpse(_ sim: inout Simulation, blockedAbove: Bool = false, burnElapsed: UInt16 = 38) {
        fill(&sim, .solid, x: 7...9, y: 7...7)
        fill(&sim, .solid, x: 7...9, y: 10...10)
        for y in 8...9 {
            sim.set(.solid, at: p(7, y))
            sim.set(.solid, at: p(9, y))
        }
        if blockedAbove { sim.set(.solid, at: p(8, 9)) }
        sim.set(.corpse, at: p(8, 8), thermal: ThermalCellState(ignitionUnits: 200, isBurning: true, burnElapsed: burnElapsed))
    }

    func testCorpseBurnoutLeavesAshAndFireThenFallsSilent() throws {
        var sim = Simulation(seed: 1)
        nearlyBurntCorpse(&sim)
        let playback = sink(&sim)
        var ashTick: UInt64?
        for tick in UInt64(1)...20 where ashTick == nil {
            try sim.advance()
            if sim.material(at: p(8, 8)) == .ash { ashTick = tick }
        }
        let ash = try XCTUnwrap(ashTick, "the corpse should burn out into ash")
        XCTAssertEqual(sim.material(at: p(8, 9)), .fire)
        XCTAssertTrue(contacts(playback).contains { $0.material == .corpse && $0.secondary == .fire && $0.tick <= ash })

        var fireGoneTick: UInt64?
        for tick in (ash + 1)...(ash + 100) where fireGoneTick == nil {
            try sim.advance()
            if sim.material(at: p(8, 9)) != .fire { fireGoneTick = tick }
        }
        let fireGone = try XCTUnwrap(fireGoneTick, "the fire should expire")
        XCTAssertEqual(sim.material(at: p(8, 8)), .ash)
        XCTAssertTrue(contacts(playback).contains { $0.material == .fire && $0.tick > ash })

        try advance(&sim, ticks: 70)
        XCTAssertEqual(contacts(playback).filter { $0.tick > fireGone }, [])
        XCTAssertEqual(sim.material(at: p(8, 8)), .ash)
    }

    func testCorpseBurnoutWithBlockedAboveFallsSilentAfterBurnout() throws {
        var sim = Simulation(seed: 1)
        nearlyBurntCorpse(&sim, blockedAbove: true)
        let playback = sink(&sim)
        var ashTick: UInt64?
        for tick in UInt64(1)...20 where ashTick == nil {
            try sim.advance()
            if sim.material(at: p(8, 8)) == .ash { ashTick = tick }
        }
        let ash = try XCTUnwrap(ashTick, "the corpse should burn out into ash")
        XCTAssertEqual(sim.material(at: p(8, 9)), .solid)
        try advance(&sim, ticks: 100)

        let events = contacts(playback)
        XCTAssertEqual(events.map(\.tick), [1])
        XCTAssertEqual(events.first?.material, .corpse)
        XCTAssertEqual(events.first?.secondary, .fire)
        XCTAssertEqual(events.filter { $0.tick >= ash }, [])
        XCTAssertEqual(sim.material(at: p(8, 9)), .solid)
    }

    func testCorpseBurnoutTickCountsAsBurning() throws {
        var sim = Simulation(seed: 1)
        nearlyBurntCorpse(&sim, burnElapsed: 39)
        let playback = sink(&sim)
        try sim.advance()
        XCTAssertEqual(sim.material(at: p(8, 8)), .ash, "tick 1 is the burnout tick")
        let events = contacts(playback, tick: 1)
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.material, .corpse)
        XCTAssertEqual(events.first?.secondary, .fire)
        XCTAssertEqual(contacts(playback).count, 1)
    }

    // MARK: - C3: fire cadence

    func testBurningBucketEmitsEveryTenTicksAndStopsAtBurnout() throws {
        var sim = Simulation(seed: 1)
        burningPitch(&sim, at: p(8, 8))
        let playback = sink(&sim)
        var burnoutTick: UInt64?
        for tick in UInt64(1)...200 where burnoutTick == nil {
            try sim.advance()
            if sim.material(at: p(8, 8)) == .empty { burnoutTick = tick }
        }
        let burnout = try XCTUnwrap(burnoutTick)
        try advance(&sim, ticks: 40)

        let ticks = contacts(playback).map(\.tick)
        XCTAssertEqual(ticks.first, 1)
        XCTAssertGreaterThanOrEqual(ticks.count, 5)
        for (earlier, later) in zip(ticks, ticks.dropFirst()) {
            XCTAssertTrue((10...30).contains(later - earlier), "gap \(later - earlier) between \(earlier) and \(later)")
        }
        XCTAssertTrue(ticks.allSatisfy { $0 < burnout }, "events at or after burnout tick \(burnout): \(ticks)")
        XCTAssertTrue(contacts(playback).allSatisfy { $0.material == .pitch && $0.secondary == .fire })
    }

    func testDueBurningBucketIsNotStarvedByNotDueBuckets() throws {
        var sim = Simulation(seed: 1)
        for index in 0..<17 {
            burningPitch(&sim, at: p(16 * index + 8, 8))
        }
        let playback = sink(&sim)
        try advance(&sim, ticks: 2)

        let first = contacts(playback, tick: 1)
        XCTAssertEqual(first.count, MaterialContact.eventCap)
        XCTAssertEqual(first.map { bucketX($0.position.x) }, Array(0..<16))
        XCTAssertEqual(contacts(playback, tick: 2).map(\.position), [p(16 * 16 + 8, 8)])
    }

    // MARK: - C4: a settled world is silent

    private func settledWorld(_ sim: inout Simulation) {
        fill(&sim, .solid, x: 0...24, y: 0...0)
        fill(&sim, .solid, x: 0...0, y: 1...8)
        fill(&sim, .solid, x: 24...24, y: 1...8)
        fill(&sim, .solid, x: 12...12, y: 1...6)
        fill(&sim, .water, x: 1...11, y: 1...2)
        fill(&sim, .oil, x: 1...11, y: 3...3)
        fill(&sim, .sand, x: 13...23, y: 1...1)
        fill(&sim, .sand, x: 15...21, y: 2...2)
        fill(&sim, .sand, x: 17...19, y: 3...3)
    }

    func testSettledWorldEmitsNothingFromFirstTick() throws {
        var sim = Simulation(seed: 1)
        settledWorld(&sim)
        let playback = sink(&sim)
        try advance(&sim, ticks: 120)

        XCTAssertEqual(contacts(playback), [])
    }

    func testSettledWorldEmitsNothingAfterSaveLoad() throws {
        var original = Simulation(seed: 1)
        settledWorld(&original)
        try advance(&original, ticks: 10)
        let bytes = try original.encodedCaveRun(digest: original.snapshot.digest, characterPosition: p(30, 1),
                                                characterGrounded: true, characterVerticalVelocity: 0,
                                                characterVerticalRemainder: 0)
        var loaded = Simulation(seed: 1)
        try loaded.loadCaveRun(from: bytes)
        let playback = sink(&loaded)
        try advance(&loaded, ticks: 30)

        XCTAssertEqual(contacts(playback), [])
    }

    // MARK: - C5: the per-tick cap

    private func burst(_ sim: inout Simulation) {
        for index in 0..<20 {
            lavaWaterCup(&sim, x: 16 * index + 4, y: 4)
        }
    }

    func testBurstOfMoreThanSixteenGroupsEmitsExactlySixteen() throws {
        var sim = Simulation(seed: 1)
        burst(&sim)
        let playback = sink(&sim)
        try sim.advance()

        let first = contacts(playback, tick: 1)
        XCTAssertEqual(first.count, MaterialContact.eventCap)
        XCTAssertTrue(first.allSatisfy { $0.material == .lava && $0.secondary == .water })
        XCTAssertEqual(first.map { bucketX($0.position.x) }, Array(0..<16))
        let capacity = sim.contactCandidateCapacity
        XCTAssertGreaterThanOrEqual(capacity, MaterialContact.eventCap)
        XCTAssertTrue(sim.contactCandidates.isEmpty)

        try sim.advance()
        XCTAssertEqual(contacts(playback, tick: 2), [])
        XCTAssertEqual(sim.contactCandidateCapacity, capacity)
    }

    func testNoSinkAccumulatesNothing() throws {
        var sim = Simulation(seed: 1)
        burst(&sim)
        burningPitch(&sim, at: p(8, 40))
        try advance(&sim, ticks: 12)

        XCTAssertTrue(sim.contactCandidates.isEmpty)
        XCTAssertTrue(sim.fireCadence.isEmpty)
        XCTAssertEqual(sim.contactCandidateCapacity, 0)
    }

    // MARK: - C6: ranking

    func testTwentyBurningBucketsAllEmitWithinThirtyTicks() throws {
        var sim = Simulation(seed: 1)
        for index in 0..<20 {
            burningPitch(&sim, at: p(16 * index + 8, 8))
        }
        let playback = sink(&sim)
        try advance(&sim, ticks: 30)

        let all = contacts(playback)
        for tick in UInt64(1)...30 {
            XCTAssertLessThanOrEqual(all.filter { $0.tick == tick }.count, MaterialContact.eventCap)
        }
        XCTAssertEqual(Set(all.map { bucketX($0.position.x) }), Set(0..<20))
    }

    func testReactionNearCharacterBeatsFartherBurning() throws {
        var sim = Simulation(seed: 1)
        for index in 0..<16 {
            burningPitch(&sim, at: p(16 * index + 8, 8))
        }
        lavaWaterCup(&sim, x: 16 * 16 + 4, y: 4)
        let character = p(16 * 17 + 8, 8)
        let playback = sink(&sim)
        try advance(&sim, ticks: 2, characterPosition: character)

        let first = contacts(playback, tick: 1)
        XCTAssertEqual(first.count, MaterialContact.eventCap)
        XCTAssertEqual(first.first, Contact(tick: 1, material: .lava, secondary: .water, position: p(16 * 16 + 5, 4), intensity: 200))
        XCTAssertEqual(first.dropFirst().map { bucketX($0.position.x) }, Array((1..<16).reversed()))
        XCTAssertEqual(contacts(playback, tick: 2).map(\.position), [p(8, 8)])
    }

    func testBucketsAtNegativeCoordinates() throws {
        XCTAssertEqual([-1, -16, -17, 0, 15, 16].map(bucketX), [-1, -1, -2, 0, 0, 1])
        XCTAssertEqual(ContactBucket(containing: p(-17, -17)).y, -2)

        var sim = Simulation(seed: 1)
        lavaWaterCup(&sim, x: -18, y: -20)
        let playback = sink(&sim)
        try sim.advance()

        let played = contacts(playback)
        XCTAssertEqual(played.map(\.position), [p(-17, -20)])
        XCTAssertEqual(played.map { ContactBucket(containing: $0.position) }, [ContactBucket(containing: p(-32, -32))])
        XCTAssertEqual(ContactBucket(containing: p(-17, -20)).x, -2)
    }

    // MARK: - C7: CaveRun

    func testCaveRunDefaultScheduleEmitsLavaWater() throws {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<64 { cells[p(x, 0)] = .solid }
        for y in 1...7 {
            cells[p(29, y)] = .solid
            cells[p(35, y)] = .solid
        }
        for x in 30...34 {
            for y in 1...6 { cells[p(x, y)] = .water }
        }
        cells[p(32, 30)] = .lava
        // The player stands on a ledge above the exit band (height / 16), so the run keeps ticking.
        for x in 0...10 { cells[p(x, 39)] = .solid }
        var run = try CaveRun.authored(seed: 1, width: 64, height: 64, cells: cells, playerPosition: p(2, 40))
        let playback = CountingPlayback()
        run.setAudioPlayback(playback)
        for _ in 0..<60 {
            try run.advance(horizontal: 0, jump: false)
        }

        XCTAssertTrue(contacts(playback).contains { $0.material == .lava && $0.secondary == .water },
                      "contacts: \(contacts(playback))")
    }

    // MARK: - C8: the phased schedule

    func testPhasedDigestsIdenticalWithAndWithoutSink() throws {
        for workers in [1, 2, 4] {
            let schedule = try SimulationSchedule.phased(workers: workers)
            var withSink = try mixedScene(schedule: schedule)
            var withoutSink = try mixedScene(schedule: schedule)
            _ = sink(&withSink)
            for tick in 1...60 {
                try withSink.advance()
                try withoutSink.advance()
                XCTAssertEqual(withSink.snapshot.digest, withoutSink.snapshot.digest, "workers \(workers) tick \(tick)")
            }
        }
    }

    // MARK: - C9: determinism

    /// Lava falling into a water pool and an oil pool: reactions, ignition and burning.
    private func mixedScene(schedule: SimulationSchedule = .singleWorker) throws -> Simulation {
        var sim = Simulation(seed: 7, schedule: schedule)
        var cells: [(CellPosition, Material)] = []
        for x in 0...40 { cells.append((p(x, 0), .solid)) }
        for y in 1...10 {
            cells.append((p(0, y), .solid))
            cells.append((p(40, y), .solid))
        }
        for y in 1...6 { cells.append((p(20, y), .solid)) }
        for x in 1...19 {
            for y in 1...3 { cells.append((p(x, y), .water)) }
        }
        for x in 21...39 {
            for y in 1...2 { cells.append((p(x, y), .oil)) }
        }
        cells.append((p(10, 20), .lava))
        cells.append((p(30, 20), .lava))
        cells.append((p(31, 20), .lava))
        for (position, material) in cells {
            try sim.enqueue(SimulationCommand(tick: 1, position: position, material: material))
        }
        return sim
    }

    func testSameSeedAndCommandsGiveSameEventSequence() throws {
        var first = try mixedScene()
        var second = try mixedScene()
        let firstPlayback = sink(&first)
        let secondPlayback = sink(&second)
        try advance(&first, ticks: 120)
        try advance(&second, ticks: 120)

        XCTAssertFalse(contacts(firstPlayback).isEmpty)
        XCTAssertEqual(contacts(firstPlayback), contacts(secondPlayback))
    }

    func testDigestsIdenticalWithAndWithoutSink() throws {
        var withSink = try mixedScene()
        var withoutSink = try mixedScene()
        let playback = sink(&withSink)
        for tick in 1...120 {
            try withSink.advance()
            try withoutSink.advance()
            XCTAssertEqual(withSink.snapshot.digest, withoutSink.snapshot.digest, "tick \(tick)")
        }
        XCTAssertFalse(contacts(playback).isEmpty)
    }

    // MARK: - Structural

    func testContactActorsAreReactingAndBurnableMaterials() {
        for material in Material.allCases {
            let canBurn = MaterialBehavior.forMaterial(material).ignitionThreshold != nil
            XCTAssertEqual(MaterialContact.canBurn(material), canBurn, "\(material)")
            let reacting: Set<Material> = [.lava, .acid, .magicLiquid, .fire]
            XCTAssertEqual(MaterialContact.isActor(material), reacting.contains(material) || canBurn, "\(material)")
        }
    }
}
