import XCTest
@testable import SimulationCore

/// Material-contact audio on the phased schedule: the same event sequence at every
/// worker count, the earliest key's candidate for a group offered more than once,
/// the expected events in small scenes, the fire cadence and the per-tick cap, and
/// contact buffers that are reserved only with a sink and never grow.
final class AudioContactPhasedTests: XCTestCase {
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

    private struct Contact: Equatable {
        let tick: UInt64
        let material: Material
        let secondary: Material?
        let position: CellPosition
        let intensity: UInt8
    }

    private func contacts(_ recorder: Recorder) -> [Contact] {
        recorder.events.compactMap { event in
            guard case .materialContact(let material, let secondary, let position, let intensity, let tick) = event else {
                return nil
            }
            return Contact(tick: tick, material: material, secondary: secondary, position: position, intensity: intensity)
        }
    }

    private func contacts(_ recorder: Recorder, tick: UInt64) -> [Contact] {
        contacts(recorder).filter { $0.tick == tick }
    }

    private func sink(_ sim: inout Simulation) -> Recorder {
        let recorder = Recorder()
        sim.audioPlayback = recorder
        return recorder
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

    private func key(_ phase: Int, _ unitOrdinal: Int, _ index: Int) -> ContactKey {
        ContactKey(phase: phase, unitOrdinal: unitOrdinal, index: index)
    }

    // MARK: - Worker-count invariance

    /// 40 lava/water cups in tile rows 0 and 1, burning pitch in ten tiles of both
    /// rows, and a falling sand block of 24 tiles at x < -64 that touches no contact
    /// cell and keeps every phase busy.
    private func manyTileScene(workers: Int) throws -> Simulation {
        var sim = Simulation(seed: 11, schedule: try .phased(workers: workers))
        for index in 0..<20 {
            lavaWaterCup(&sim, x: 16 * index + 4, y: 4)
            lavaWaterCup(&sim, x: 16 * index + 4, y: 36)
        }
        for index in 0..<10 {
            burningPitch(&sim, at: p(16 * index + 8, 20))
            burningPitch(&sim, at: p(16 * index + 8, 52))
        }
        fill(&sim, .sand, x: -192...(-65), y: -128...63)
        return sim
    }

    /// A fresh cup every 5 ticks, each in its own tile of tile rows 0 and 1.
    private func freshCup(at tick: Int) -> CellPosition? {
        guard tick % 5 == 0 else { return nil }
        let index = tick / 5 - 1
        return p(12 + 32 * (index % 12), index < 12 ? 12 : 44)
    }

    private struct PhasedRun {
        var sequence: [Contact] = []
        var eventsPerTick: [Int] = []
        var firstTickUnitsPerPhase: [Int] = []
        var maxThreadCount = 0
        var emittedOnSeveralThreads = false
    }

    private func runManyTileScene(workers: Int) throws -> PhasedRun {
        var sim = try manyTileScene(workers: workers)
        let recorder = sink(&sim)
        let character = p(150, 30)
        var run = PhasedRun()
        for tick in 1...120 {
            if let cup = freshCup(at: tick) {
                lavaWaterCup(&sim, x: cup.x, y: cup.y)
            }
            try sim.advance(characterPosition: character)
            let diagnostics = sim.phasedDiagnostics
            let events = contacts(recorder, tick: UInt64(tick)).count
            if tick == 1 { run.firstTickUnitsPerPhase = diagnostics.unitsPerPhase }
            run.eventsPerTick.append(events)
            run.maxThreadCount = max(run.maxThreadCount, diagnostics.threadCount)
            if events > 0 && diagnostics.threadCount > 1 { run.emittedOnSeveralThreads = true }
        }
        run.sequence = contacts(recorder)
        return run
    }

    /// `concurrentPerform` may run every iteration on the calling thread when the
    /// machine is busy, so the thread assertion passes once any of the 120 ticks
    /// emitted while several threads ran, as in `PhasedScheduleTests`.
    func testPhasedContactSequenceIdenticalAcrossWorkerCounts() throws {
        let runs = try workerCounts.map { try runManyTileScene(workers: $0) }
        let reference = runs[0]
        XCTAssertFalse(reference.sequence.isEmpty)
        XCTAssertTrue(reference.eventsPerTick.contains(MaterialContact.eventCap), "\(reference.eventsPerTick)")
        // The compared sequence holds both event kinds, from tiles of all four colours.
        XCTAssertTrue(reference.sequence.contains { $0.material == .lava && $0.secondary == .water })
        XCTAssertTrue(reference.sequence.contains { $0.material == .pitch && $0.secondary == .fire })
        let tileColours = Set(reference.sequence.map { [($0.position.x >> 5) & 1, ($0.position.y >> 5) & 1] })
        XCTAssertEqual(tileColours.count, PhasedChunkTable.phaseCount, "\(tileColours)")
        XCTAssertEqual(reference.firstTickUnitsPerPhase.count, PhasedChunkTable.phaseCount)
        XCTAssertTrue(reference.firstTickUnitsPerPhase.allSatisfy { $0 > 0 }, "\(reference.firstTickUnitsPerPhase)")
        XCTAssertEqual(reference.maxThreadCount, 1)
        for (workers, run) in zip(workerCounts, runs).dropFirst() {
            XCTAssertEqual(run.sequence, reference.sequence, "workers \(workers)")
            XCTAssertEqual(run.eventsPerTick, reference.eventsPerTick, "workers \(workers)")
            XCTAssertTrue(run.emittedOnSeveralThreads, "workers \(workers): no emitting tick ran on several threads")
        }
    }

    // MARK: - Offer and fold

    func testFoldMatchesSerialReferenceForAnySplitAndOrder() {
        let characterBucket = ContactBucket(containing: p(16 * 10 + 5, 5))
        func lavaWater(bucket: Int, cellX: Int, cellY: Int, key: ContactKey) -> ContactCandidate {
            ContactCandidate(reaction: .lava, other: .water, position: p(16 * bucket + cellX, cellY),
                             intensity: 200, characterBucket: characterBucket, key: key)
        }
        // 24 groups in 24 buckets, offered out of bucket order. The top 16 by
        // distance to the character's bucket 10 are buckets 2...17.
        var candidates = (0..<24).map { index in
            lavaWater(bucket: (5 * index) % 24, cellX: 1, cellY: 3, key: key(1 + index % 3, index, 0))
        }
        // Duplicates of six top-16 groups at another cell. Duplicate `offset` sits at
        // index 24 + offset, an odd distance from its original, so it lands in
        // another buffer for 2 and 4 buffers.
        let duplicates: [(original: Int, key: ContactKey)] = [
            (1, key(0, 40, 0)),  // earlier phase, later unit than (2, 1, 0): wins
            (2, key(1, 41, 0)),  // earlier phase, later unit than (3, 2, 0): wins
            (3, key(1, 3, 1)),   // same unit as (1, 3, 0), later index: loses
            (6, key(3, 0, 0)),   // later phase, earlier unit than (1, 6, 0): loses
            (7, key(2, 5, 7)),   // same phase, earlier unit than (2, 7, 0): wins
            (8, key(3, 8, 1)),   // same unit as (3, 8, 0), later index: loses
        ]
        for duplicate in duplicates {
            let bucket = candidates[duplicate.original].group.bucket.x
            candidates.append(lavaWater(bucket: bucket, cellX: 9, cellY: 7, key: duplicate.key))
        }
        XCTAssertEqual(candidates.count, 30)
        let sortedKeys = candidates.map(\.key).sorted()
        XCTAssertTrue(zip(sortedKeys, sortedKeys.dropFirst()).allSatisfy { $0 < $1 }, "keys must be distinct")
        XCTAssertEqual(duplicates.filter { $0.key.phase < candidates[$0.original].key.phase
            && $0.key.unitOrdinal > candidates[$0.original].key.unitOrdinal }.count, 2)

        var reference: [ContactCandidate] = []
        for candidate in candidates.sorted(by: { $0.key < $1.key }) {
            MaterialContact.offer(candidate, into: &reference)
        }
        XCTAssertEqual(reference.count, MaterialContact.eventCap)
        XCTAssertEqual(reference.map(\.group.bucket.x), [10, 9, 11, 8, 12, 7, 13, 6, 14, 5, 15, 4, 16, 3, 17, 2])
        for (offset, duplicate) in duplicates.enumerated() {
            let original = candidates[duplicate.original]
            let copy = candidates[24 + offset]
            let expected = copy.key < original.key ? copy : original
            XCTAssertEqual(reference.filter { $0.group == original.group }, [expected], "duplicate \(offset)")
        }

        for bufferCount in [1, 2, 4] {
            func bufferIndex(_ candidateIndex: Int) -> Int { (candidateIndex * 7) % bufferCount }
            if bufferCount > 1 {
                for (offset, duplicate) in duplicates.enumerated() {
                    XCTAssertNotEqual(bufferIndex(24 + offset), bufferIndex(duplicate.original),
                                      "\(bufferCount) buffers: duplicate \(offset) shares its original's buffer")
                }
            }
            var buffers = [[ContactCandidate]](repeating: [], count: bufferCount)
            for (index, candidate) in candidates.enumerated().sorted(by: { $0.element.key > $1.element.key }) {
                MaterialContact.offer(candidate, into: &buffers[bufferIndex(index)])
            }
            for buffer in buffers {
                XCTAssertLessThanOrEqual(buffer.count, MaterialContact.eventCap)
            }
            let identity = Array(buffers.indices)
            for order in [identity, Array(identity.reversed()), Array(identity.dropFirst()) + [0]] {
                var tick: [ContactCandidate] = []
                for index in order {
                    MaterialContact.fold(buffers[index], into: &tick)
                }
                XCTAssertEqual(tick, reference, "\(bufferCount) buffers folded in order \(order)")
                XCTAssertEqual(tick.count, MaterialContact.eventCap)
            }
        }
    }

    func testOfferReplacesHeldGroupOnlyWithSmallerKey() {
        func lavaWater(_ x: Int, _ y: Int, _ key: ContactKey) -> ContactCandidate {
            ContactCandidate(reaction: .lava, other: .water, position: p(x, y), intensity: 200,
                             characterBucket: nil, key: key)
        }

        // (a) An earlier phase replaces a held candidate of a later phase, whatever the unit.
        var buffer: [ContactCandidate] = []
        let laterPhase = lavaWater(1, 1, key(1, 0, 0))
        let earlierPhase = lavaWater(2, 2, key(0, 9, 0))
        MaterialContact.offer(laterPhase, into: &buffer)
        MaterialContact.offer(earlierPhase, into: &buffer)
        XCTAssertEqual(buffer, [earlierPhase])

        // (b) A larger index of the same unit does not replace.
        buffer = []
        let firstOfUnit = lavaWater(1, 1, key(0, 3, 0))
        MaterialContact.offer(firstOfUnit, into: &buffer)
        MaterialContact.offer(lavaWater(2, 2, key(0, 3, 5)), into: &buffer)
        XCTAssertEqual(buffer, [firstOfUnit])

        // (c) Equal keys keep the first offer.
        buffer = []
        let firstOffer = lavaWater(1, 1, key(0, 4, 0))
        MaterialContact.offer(firstOffer, into: &buffer)
        MaterialContact.offer(lavaWater(2, 2, key(0, 4, 0)), into: &buffer)
        XCTAssertEqual(buffer, [firstOffer])

        // (d) A replacement keeps the group's place in rank order.
        buffer = []
        let bucket0 = lavaWater(1, 1, key(0, 5, 0))
        let bucket1 = lavaWater(17, 1, key(0, 5, 1))
        let bucket2 = lavaWater(33, 1, key(0, 5, 2))
        for candidate in [bucket2, bucket0, bucket1] {
            MaterialContact.offer(candidate, into: &buffer)
        }
        XCTAssertEqual(buffer, [bucket0, bucket1, bucket2])
        let bucket1Earlier = lavaWater(18, 2, key(0, 1, 0))
        MaterialContact.offer(bucket1Earlier, into: &buffer)
        XCTAssertEqual(buffer, [bucket0, bucket1Earlier, bucket2])

        // (e) A full buffer evicts its last entry only for a better-ranked new group.
        let full = (1...16).map { lavaWater(16 * $0 + 1, 1, key(0, $0, 0)) }
        buffer = []
        for candidate in full {
            MaterialContact.offer(candidate, into: &buffer)
        }
        XCTAssertEqual(buffer, full)
        MaterialContact.offer(lavaWater(16 * 17 + 1, 1, key(0, 0, 0)), into: &buffer)
        XCTAssertEqual(buffer, full)
        let better = lavaWater(1, 1, key(3, 99, 0))
        MaterialContact.offer(better, into: &buffer)
        XCTAssertEqual(buffer, [better] + full.prefix(15))
    }

    // MARK: - A group offered from two phases

    /// Lava (32, 4) in tile 1 (phase 1) steams water (31, 4) in bucket (1, 0).
    private func cupInPhaseOne(_ sim: inout Simulation) {
        fill(&sim, .solid, x: 30...33, y: 3...3)
        sim.set(.solid, at: p(30, 4))
        sim.set(.solid, at: p(33, 4))
        sim.set(.water, at: p(31, 4))
        sim.set(.lava, at: p(32, 4))
    }

    /// Lava (26, 10) in tile 0 (phase 0) steams water (27, 10) in bucket (1, 0).
    private func cupInPhaseZero(_ sim: inout Simulation) {
        lavaWaterCup(&sim, x: 26, y: 10)
    }

    private func firstTickContacts(schedule: SimulationSchedule,
                                   _ build: (inout Simulation) -> Void) throws -> [Contact] {
        var sim = Simulation(seed: 1, schedule: schedule)
        build(&sim)
        let recorder = sink(&sim)
        try sim.advance()
        return contacts(recorder, tick: 1)
    }

    func testGroupOfferedFromTwoPhasesKeepsEarlierPhasePosition() throws {
        let phaseOneContact = Contact(tick: 1, material: .lava, secondary: .water, position: p(31, 4), intensity: 200)
        let phaseZeroContact = Contact(tick: 1, material: .lava, secondary: .water, position: p(27, 10), intensity: 200)
        XCTAssertEqual(ContactBucket(containing: p(31, 4)), ContactBucket(containing: p(27, 10)))
        let phased = try workerCounts.map { try SimulationSchedule.phased(workers: $0) }
        for schedule in phased {
            XCTAssertEqual(try firstTickContacts(schedule: schedule, cupInPhaseOne), [phaseOneContact], "\(schedule)")
            XCTAssertEqual(try firstTickContacts(schedule: schedule, cupInPhaseZero), [phaseZeroContact], "\(schedule)")
        }

        let both: (inout Simulation) -> Void = { sim in
            self.cupInPhaseOne(&sim)
            self.cupInPhaseZero(&sim)
        }
        for schedule in phased {
            XCTAssertEqual(try firstTickContacts(schedule: schedule, both), [phaseZeroContact], "\(schedule)")
        }
    }

    // MARK: - Small scenes emit the expected contacts

    func testPhasedLavaWaterCupEmitsExpectedContacts() throws {
        for workers in workerCounts {
            var sim = Simulation(seed: 1, schedule: try .phased(workers: workers))
            lavaWaterCup(&sim, x: 20, y: 4)
            let recorder = sink(&sim)
            try advance(&sim, ticks: 5)

            XCTAssertEqual(contacts(recorder),
                           [Contact(tick: 1, material: .lava, secondary: .water, position: p(21, 4), intensity: 200)],
                           "workers \(workers)")
        }
    }

    func testPhasedFireQuenchEmitsExpectedContacts() throws {
        for workers in workerCounts {
            var sim = Simulation(seed: 1, schedule: try .phased(workers: workers))
            fill(&sim, .solid, x: 3...6, y: 3...3)
            sim.set(.solid, at: p(3, 4))
            sim.set(.solid, at: p(6, 4))
            sim.set(.fire, at: p(4, 4))
            sim.set(.water, at: p(5, 4))
            let recorder = sink(&sim)
            try sim.advance()

            XCTAssertEqual(contacts(recorder),
                           [Contact(tick: 1, material: .fire, secondary: .water, position: p(5, 4), intensity: 150)],
                           "workers \(workers)")
        }
    }

    /// Cups at negative coordinates, one per bucket, with water cells at x = -1 and
    /// x = 0 on either side of the bucket boundary at zero.
    func testPhasedCupsAtNegativeCoordinatesEmitExpectedContacts() throws {
        let positions = [p(-33, -20), p(-1, -12), p(0, -4)]
        XCTAssertEqual(positions.map { bucketX($0.x) }, [-3, -1, 0])
        let expected = positions.map {
            Contact(tick: 1, material: .lava, secondary: .water, position: $0, intensity: 200)
        }
        let phased = try workerCounts.map { try SimulationSchedule.phased(workers: $0) }
        for schedule in phased {
            var sim = Simulation(seed: 1, schedule: schedule)
            for position in positions {
                lavaWaterCup(&sim, x: position.x - 1, y: position.y)
            }
            let recorder = sink(&sim)
            try advance(&sim, ticks: 5)

            XCTAssertEqual(contacts(recorder), expected, "\(schedule)")
        }
    }

    func testPhasedBurningBucketEmitsExpectedContacts() throws {
        for workers in workerCounts {
            var sim = Simulation(seed: 1, schedule: try .phased(workers: workers))
            burningPitch(&sim, at: p(8, 8))
            let recorder = sink(&sim)
            var burnoutTick: UInt64?
            for tick in UInt64(1)...200 where burnoutTick == nil {
                try sim.advance()
                if sim.material(at: p(8, 8)) == .empty { burnoutTick = tick }
            }
            let burnout = try XCTUnwrap(burnoutTick, "workers \(workers)")
            try advance(&sim, ticks: 40)

            let ticks = contacts(recorder).map(\.tick)
            XCTAssertEqual(ticks.first, 1, "workers \(workers)")
            XCTAssertGreaterThanOrEqual(ticks.count, 5, "workers \(workers)")
            for (earlier, later) in zip(ticks, ticks.dropFirst()) {
                XCTAssertTrue((10...30).contains(later - earlier),
                              "workers \(workers): gap \(later - earlier) between \(earlier) and \(later)")
            }
            XCTAssertTrue(ticks.allSatisfy { $0 < burnout }, "workers \(workers): events at or after burnout \(burnout)")
            XCTAssertTrue(contacts(recorder).allSatisfy { $0.material == .pitch && $0.secondary == .fire },
                          "workers \(workers)")
        }
    }

    // MARK: - Cadence and cap

    func testPhasedBurningCadenceStaysWithinTenToThirtyTicks() throws {
        let buckets = (0..<20).map { ContactBucket(containing: p(16 * $0 + 8, 8)) }
        for workers in workerCounts {
            var sim = Simulation(seed: 1, schedule: try .phased(workers: workers))
            for index in 0..<20 {
                burningPitch(&sim, at: p(16 * index + 8, 8))
            }
            let recorder = sink(&sim)
            try advance(&sim, ticks: 60)

            let all = contacts(recorder)
            XCTAssertTrue(all.allSatisfy { $0.material == .pitch && $0.secondary == .fire }, "workers \(workers)")
            for tick in UInt64(1)...60 {
                XCTAssertLessThanOrEqual(all.filter { $0.tick == tick }.count, MaterialContact.eventCap)
            }
            let firstThirty = Set(all.filter { $0.tick <= 30 }.map { ContactBucket(containing: $0.position) })
            XCTAssertEqual(firstThirty, Set(buckets), "workers \(workers)")
            for bucket in buckets {
                let ticks = all.filter { ContactBucket(containing: $0.position) == bucket }.map(\.tick)
                XCTAssertGreaterThanOrEqual(ticks.count, 2, "workers \(workers) bucket \(bucket.x)")
                for (earlier, later) in zip(ticks, ticks.dropFirst()) {
                    XCTAssertTrue((10...30).contains(later - earlier),
                                  "workers \(workers) bucket \(bucket.x): gap \(later - earlier) after \(earlier)")
                }
            }
        }
    }

    func testPhasedBurstEmitsSixteenIncludingCharacterBucket() throws {
        for workers in workerCounts {
            var sim = Simulation(seed: 1, schedule: try .phased(workers: workers))
            for index in 0..<20 {
                lavaWaterCup(&sim, x: 16 * index + 4, y: 4)
            }
            let recorder = sink(&sim)
            try sim.advance(characterPosition: p(296, 8))

            let first = contacts(recorder, tick: 1)
            XCTAssertEqual(first.count, MaterialContact.eventCap, "workers \(workers)")
            XCTAssertTrue(first.allSatisfy { $0.material == .lava && $0.secondary == .water }, "workers \(workers)")
            XCTAssertEqual(first.map { bucketX($0.position.x) },
                           [18, 17, 19, 16, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4], "workers \(workers)")
        }
    }

    // MARK: - Buffers

    private func burstAndBurningScene(workers: Int) throws -> Simulation {
        var sim = Simulation(seed: 1, schedule: try .phased(workers: workers))
        for index in 0..<20 {
            lavaWaterCup(&sim, x: 16 * index + 4, y: 4)
        }
        burningPitch(&sim, at: p(8, 40))
        return sim
    }

    func testPhasedNoSinkNeverReservesContactBuffers() throws {
        for workers in workerCounts {
            var sim = try burstAndBurningScene(workers: workers)
            try advance(&sim, ticks: 30)

            XCTAssertEqual(sim.phasedContactCapacities.count, workers)
            XCTAssertTrue(sim.phasedContactCapacities.allSatisfy { $0 == 0 }, "workers \(workers): \(sim.phasedContactCapacities)")
            XCTAssertEqual(sim.contactCandidateCapacity, 0, "workers \(workers)")
            XCTAssertTrue(sim.contactCandidates.isEmpty)
            XCTAssertTrue(sim.fireCadence.isEmpty)
        }
    }

    func testPhasedSinkBuffersDoNotGrowAfterFirstReservation() throws {
        for workers in workerCounts {
            var sim = try burstAndBurningScene(workers: workers)
            let recorder = sink(&sim)
            try sim.advance()
            let workerCapacities = sim.phasedContactCapacities
            let tickCapacity = sim.contactCandidateCapacity
            XCTAssertEqual(workerCapacities.count, workers)
            XCTAssertTrue(workerCapacities.allSatisfy { $0 >= MaterialContact.eventCap }, "workers \(workers): \(workerCapacities)")
            XCTAssertGreaterThanOrEqual(tickCapacity, MaterialContact.eventCap)

            var laterCapTicks = 0
            for tick in UInt64(2)...60 {
                if tick == 30 {
                    for index in 0..<20 {
                        lavaWaterCup(&sim, x: 16 * index + 4, y: 60)
                    }
                }
                try sim.advance()
                if contacts(recorder, tick: tick).count == MaterialContact.eventCap { laterCapTicks += 1 }
            }
            XCTAssertGreaterThan(laterCapTicks, 0, "workers \(workers): no 16-event tick after tick 1")
            XCTAssertEqual(sim.phasedContactCapacities, workerCapacities, "workers \(workers)")
            XCTAssertEqual(sim.contactCandidateCapacity, tickCapacity, "workers \(workers)")
        }
    }
}
