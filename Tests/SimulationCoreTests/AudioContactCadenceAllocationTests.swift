import Foundation
import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// The fire cadence of material-contact audio allocates nothing per tick once
/// reserved: a sink adds no heap allocation to a phased tick at one worker,
/// the every-tenth-tick prune removes exactly the expired entries in place, and
/// the burning contact sequence stays the one recorded before the prune ran in
/// place. Each test that counts opens its own `AllocationMeter` and removes it
/// before returning, so meters never overlap.
final class AudioContactCadenceAllocationTests: XCTestCase {
    private let workerCounts = [1, 2, 4]

    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    private final class Recorder: AudioPlayback, @unchecked Sendable {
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
    }

    private func fill(_ sim: inout Simulation, _ material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>) {
        for cellY in y {
            for cellX in x {
                sim.set(material, at: p(cellX, cellY))
            }
        }
    }

    /// Lava at (x, y) beside water at (x + 1, y), floored and walled in solid.
    /// The contact plays at the water cell.
    private func lavaWaterCup(_ sim: inout Simulation, x: Int, y: Int) {
        fill(&sim, .solid, x: (x - 1)...(x + 2), y: (y - 1)...(y - 1))
        sim.set(.solid, at: p(x - 1, y))
        sim.set(.solid, at: p(x + 2, y))
        sim.set(.lava, at: p(x, y))
        sim.set(.water, at: p(x + 1, y))
    }

    /// An isolated burning pitch cell: stationary, burns out after 64 turns.
    private func burningPitch(_ sim: inout Simulation, at position: CellPosition) {
        sim.set(.pitch, at: position, thermal: ThermalCellState(ignitionUnits: 200, isBurning: true))
    }

    // MARK: - Cadence scene

    /// Buckets of the burning strip, lit one every `strideTicks` ticks.
    private static let stripBuckets = 16
    private static let strideTicks = 8
    /// Cups placed one every `cupTicks` ticks in their own bucket row.
    private static let cupCount = 12
    private static let cupTicks = 15

    /// The edits made before `tick` advances: a burning pitch cell in the next
    /// bucket of a strip along y = 8 every 8 ticks from tick 1 to 121, so the
    /// buckets burn out and leave the cadence at different ticks, and a fresh
    /// lava-water cup along y = 40 every 15 ticks.
    private func applyCadenceEdits(_ sim: inout Simulation, beforeTick tick: Int) {
        if (tick - 1) % Self.strideTicks == 0 {
            let index = (tick - 1) / Self.strideTicks
            if index < Self.stripBuckets {
                burningPitch(&sim, at: p(16 * index + 8, 8))
            }
        }
        if tick % Self.cupTicks == 0 {
            let index = tick / Self.cupTicks - 1
            if index < Self.cupCount {
                lavaWaterCup(&sim, x: 16 * index + 4, y: 40)
            }
        }
    }

    private func advanceCadenceScene(_ sim: inout Simulation, tick: Int) throws {
        applyCadenceEdits(&sim, beforeTick: tick)
        try sim.advance()
    }

    // MARK: - Allocations

    /// The sink adds no allocation per tick. The meter counts every allocation of
    /// the calling thread, so under load a single stray allocation can land in
    /// one window of either simulation. Up to two stray extra allocations in 120
    /// ticks are tolerated, against 9 before the fix.
    func testSinkAddsNoAllocationsPerTickAtOneWorker() throws {
        var plain = Simulation(seed: 5, schedule: try .phased(workers: 1))
        var withSink = Simulation(seed: 5, schedule: try .phased(workers: 1))
        let counting = CountingAudioPlayback()
        withSink.audioPlayback = counting
        for tick in 1...20 {
            try advanceCadenceScene(&plain, tick: tick)
            try advanceCadenceScene(&withSink, tick: tick)
        }

        let meter = try AllocationMeter()
        defer { meter.remove() }
        var shrinkingPrunes = 0
        var excess: UInt64 = 0
        var differingTicks: [Int] = []
        for tick in 21...140 {
            applyCadenceEdits(&plain, beforeTick: tick)
            applyCadenceEdits(&withSink, beforeTick: tick)
            let entriesBefore = withSink.fireCadence.count
            let plainCount = try meter.count { try plain.advance() }
            let sinkCount = try meter.count { try withSink.advance() }
            if sinkCount.callingThread > plainCount.callingThread {
                excess += sinkCount.callingThread - plainCount.callingThread
            }
            if sinkCount.callingThread != plainCount.callingThread {
                differingTicks.append(tick)
            }
            let entriesAfter = withSink.fireCadence.count
            if tick % Int(MaterialContact.fireMinimumInterval) == 0, entriesAfter > 0, entriesAfter < entriesBefore {
                shrinkingPrunes += 1
            }
        }
        XCTAssertLessThanOrEqual(excess, 2, "sink added allocations at ticks \(differingTicks)")
        XCTAssertGreaterThan(shrinkingPrunes, 0, "no prune removed some but not all cadence entries")
        XCTAssertGreaterThan(counting.eventCount, 0)
    }

    /// The bucket of column `index` of bucket row `row`.
    private func bucket(_ index: Int, row: Int = 0) -> ContactBucket {
        ContactBucket(containing: p(16 * index, 16 * row))
    }

    /// A simulation with a sink and the reset cadence reserve, before any tick.
    private func reservedSimulation() throws -> Simulation {
        var sim = Simulation(seed: 5, schedule: try .phased(workers: 1))
        sim.audioPlayback = CountingAudioPlayback()
        sim.resetContactCandidates()
        return sim
    }

    func testCadencePruneRemovesExactlyExpiredEntriesInPlace() throws {
        var sim = try reservedSimulation()
        let capacity = sim.fireCadence.capacity
        XCTAssertGreaterThanOrEqual(capacity, MaterialContact.fireCadenceCapacity)
        let scratchCapacity = sim.expiredFireBuckets.capacity
        XCTAssertGreaterThanOrEqual(scratchCapacity, MaterialContact.fireCadenceCapacity)

        let pruneTick: UInt64 = 30
        sim.fireCadence[bucket(0)] = pruneTick
        sim.fireCadence[bucket(1)] = pruneTick - 9
        sim.fireCadence[bucket(2)] = pruneTick - 10
        sim.fireCadence[bucket(3)] = pruneTick - 15
        sim.fireCadence[bucket(4)] = pruneTick + 1
        sim.drainContactCandidates(nextTick: pruneTick)
        XCTAssertEqual(sim.fireCadence, [bucket(0): pruneTick, bucket(1): pruneTick - 9])
        XCTAssertEqual(sim.fireCadence.capacity, capacity)
        XCTAssertTrue(sim.expiredFireBuckets.isEmpty)
        XCTAssertEqual(sim.expiredFireBuckets.capacity, scratchCapacity)

        sim.fireCadence[bucket(2)] = pruneTick - 10
        sim.fireCadence[bucket(4)] = pruneTick + 5
        let unpruned = sim.fireCadence
        sim.drainContactCandidates(nextTick: pruneTick + 1)
        XCTAssertEqual(sim.fireCadence, unpruned, "a tick that is not a multiple of 10 prunes nothing")
        XCTAssertTrue(sim.expiredFireBuckets.isEmpty)
    }

    func testCadencePruneTickDoesNotAllocate() throws {
        var sim = try reservedSimulation()
        let pruneTick: UInt64 = 100
        for index in 0..<160 {
            sim.fireCadence[bucket(index, row: 1)] = pruneTick - 10 - UInt64(index % 10)
        }
        for index in 0..<150 {
            sim.fireCadence[bucket(index, row: 2)] = pruneTick - UInt64(index % 10)
        }
        for index in 0..<10 {
            sim.contactCandidates.append(ContactCandidate(burning: .pitch, position: p(16 * index, 48),
                                                          characterBucket: nil,
                                                          key: ContactKey(phase: 0, unitOrdinal: index, index: 0)))
        }
        let capacity = sim.fireCadence.capacity

        let meter = try AllocationMeter()
        defer { meter.remove() }
        let drain = try meter.count { sim.drainContactCandidates(nextTick: pruneTick) }
        XCTAssertEqual(drain.callingThread, 0)
        XCTAssertEqual(sim.fireCadence.count, 160)
        XCTAssertEqual(sim.fireCadence.capacity, capacity)
        XCTAssertTrue(sim.contactCandidates.isEmpty)
        XCTAssertTrue(sim.expiredFireBuckets.isEmpty)
    }

    func testCadenceCapacityHoldsAcrossPrunes() throws {
        for workers in workerCounts {
            var sim = Simulation(seed: 5, schedule: try .phased(workers: workers))
            sim.audioPlayback = CountingAudioPlayback()
            try advanceCadenceScene(&sim, tick: 1)
            let capacity = sim.fireCadence.capacity
            let scratchCapacity = sim.expiredFireBuckets.capacity
            XCTAssertGreaterThanOrEqual(capacity, MaterialContact.fireCadenceCapacity, "workers \(workers)")
            XCTAssertGreaterThanOrEqual(scratchCapacity, MaterialContact.fireCadenceCapacity, "workers \(workers)")
            XCTAssertTrue(sim.expiredFireBuckets.isEmpty, "workers \(workers) tick 1")
            for tick in 2...120 {
                try advanceCadenceScene(&sim, tick: tick)
                XCTAssertTrue(sim.expiredFireBuckets.isEmpty, "workers \(workers) tick \(tick)")
            }
            XCTAssertEqual(sim.fireCadence.capacity, capacity, "workers \(workers)")
            XCTAssertEqual(sim.expiredFireBuckets.capacity, scratchCapacity, "workers \(workers)")
        }
    }

    func testNoSinkNeverReservesCadence() throws {
        for workers in workerCounts {
            var sim = Simulation(seed: 5, schedule: try .phased(workers: workers))
            for tick in 1...30 {
                try advanceCadenceScene(&sim, tick: tick)
            }
            XCTAssertEqual(sim.fireCadence.capacity, 0, "workers \(workers)")
            XCTAssertEqual(sim.expiredFireBuckets.capacity, 0, "workers \(workers)")
            XCTAssertTrue(sim.fireCadence.isEmpty, "workers \(workers)")
            XCTAssertTrue(sim.expiredFireBuckets.isEmpty, "workers \(workers)")
        }
    }

    // MARK: - Contact sequence

    private static let fnvOffset: UInt64 = 0xcbf2_9ce4_8422_2325
    private static let fnvPrime: UInt64 = 0x0000_0100_0000_01b3

    private func fnv1a<Value: FixedWidthInteger>(_ hash: inout UInt64, _ value: Value) {
        withUnsafeBytes(of: value.littleEndian) { bytes in
            for byte in bytes {
                hash = (hash ^ UInt64(byte)) &* Self.fnvPrime
            }
        }
    }

    /// The material-contact events of the cadence scene over 200 ticks: their
    /// count and an FNV-1a hash over (tick, material, secondary or 0xFF, x, y,
    /// intensity) in play order.
    private func contactSequence(workers: Int) throws -> (count: Int, hash: UInt64) {
        var sim = Simulation(seed: 5, schedule: try .phased(workers: workers))
        let recorder = Recorder()
        sim.audioPlayback = recorder
        for tick in 1...200 {
            try advanceCadenceScene(&sim, tick: tick)
        }
        var count = 0
        var hash = Self.fnvOffset
        for event in recorder.events {
            guard case .materialContact(let material, let secondary, let position, let intensity, let tick) = event else {
                continue
            }
            count += 1
            fnv1a(&hash, tick)
            fnv1a(&hash, material.rawValue)
            fnv1a(&hash, secondary?.rawValue ?? 0xFF)
            fnv1a(&hash, Int64(position.x))
            fnv1a(&hash, Int64(position.y))
            fnv1a(&hash, intensity)
        }
        return (count, hash)
    }

    /// Recorded on the unfixed `filter` rebuild on the current main base (after
    /// lava-quench-heat-budget, rulesVersion 32), reproduced with the fix
    /// temporarily reverted. The earlier base gave 124 and 0x100d5ab74071799f on
    /// both the pre-fix and the fixed code. With the heat pass, boiled steam in
    /// a cup condenses after 223 ticks instead of 151, so the three contacts of
    /// condensed water with fire (ticks 166, 181 and 196) fall after the 200
    /// ticks; the other 250 contacts did not move (before: 253 and
    /// 0x012ca6fff8c7929d).
    private static let referenceContactCount = 250
    private static let referenceContactHash: UInt64 = 0x36c3_2579_e02d_9ba8

    func testBurningContactSequenceMatchesPreFixReference() throws {
        for workers in [1, 4] {
            let sequence = try contactSequence(workers: workers)
            XCTAssertEqual(sequence.count, Self.referenceContactCount, "workers \(workers)")
            XCTAssertEqual(sequence.hash, Self.referenceContactHash,
                           "workers \(workers): hash \(String(format: "0x%016llx", sequence.hash))")
        }
    }
}
