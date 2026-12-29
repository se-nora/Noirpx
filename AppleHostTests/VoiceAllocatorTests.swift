import XCTest
import Noirpx

/// Pure unit tests for `VoiceAllocator` — deterministic allocation, stealing,
/// per-bus caps, fadeTicks, release/reuse, and drop behavior.
final class VoiceAllocatorTests: XCTestCase {

    private func makeAllocator() -> VoiceAllocator {
        VoiceAllocator()
    }

    // MARK: - Basic allocation

    func testFreshAllocationReturnsSequentialIndices() {
        var alloc = makeAllocator()
        let indices = (0..<10).map { _ in
            alloc.allocate(.init(soundID: .explosionHigh, tick: 1))!.voiceIndex
        }
        XCTAssertEqual(indices, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9])
    }

    func testAllocationRespectsVoiceCount() {
        var alloc = makeAllocator()
        // Fill SFX cap (64) then keep bus-stealing within SFX — every call returns
        // a non-nil allocation because steal victims exist.
        for i in 0..<128 {
            let result = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 255, tick: UInt64(i)))
            XCTAssertNotNil(result, "Allocation \(i) should return non-nil (bus steal)")
            XCTAssertLessThan(result!.voiceIndex, VoiceAllocator.voiceCount)
        }
        // Request with lower priority than all victims → drop.
        let dropped = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 100, tick: 200))
        XCTAssertNil(dropped)
    }

    // MARK: - Per-bus caps

    func testBusCapSFX() {
        var alloc = makeAllocator()
        let cap = VoiceAllocator.busCaps[.sfx] ?? 0 // 64
        for i in 0..<cap {
            let r = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 100, tick: UInt64(i)))
            XCTAssertNotNil(r, "Allocation \(i) should succeed within SFX cap")
            XCTAssertEqual(r!.voiceIndex, i)
        }
        // 65th SFX request: bus at cap → steal within SFX (same priority, highest index)
        let steal = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 100, tick: 100))
        XCTAssertNotNil(steal)
        XCTAssertTrue(steal!.stolen)
        XCTAssertEqual(steal!.stolenIndex, 63)
        XCTAssertEqual(steal!.voiceIndex, 63)
    }

    func testBusCapAmbient() {
        var alloc = makeAllocator()
        let cap = VoiceAllocator.busCaps[.ambient] ?? 0 // 8
        for i in 0..<cap {
            let r = alloc.allocate(.init(soundID: .ambientBed, bus: .ambient, priority: 100, tick: UInt64(i)))
            XCTAssertNotNil(r, "Allocation \(i) should succeed within ambient cap")
        }
        // 9th ambient request: bus at cap → steal within ambient
        let steal = alloc.allocate(.init(soundID: .ambientBed, bus: .ambient, priority: 100, tick: 100))
        XCTAssertNotNil(steal)
        XCTAssertTrue(steal!.stolen)
    }

    func testBusCapMusic() {
        var alloc = makeAllocator()
        let cap = VoiceAllocator.busCaps[.music] ?? 0 // 4
        for i in 0..<cap {
            let r = alloc.allocate(.init(soundID: .creatureDeath, bus: .music, priority: 100, tick: UInt64(i)))
            XCTAssertNotNil(r)
        }
        let steal = alloc.allocate(.init(soundID: .creatureDeath, bus: .music, priority: 100, tick: 100))
        XCTAssertNotNil(steal)
        XCTAssertTrue(steal!.stolen)
    }

    func testBusCapVoice() {
        var alloc = makeAllocator()
        let cap = VoiceAllocator.busCaps[.voice] ?? 0 // 16
        for i in 0..<cap {
            let r = alloc.allocate(.init(soundID: .creatureHurt, bus: .voice, priority: 100, tick: UInt64(i)))
            XCTAssertNotNil(r)
        }
        let steal = alloc.allocate(.init(soundID: .creatureHurt, bus: .voice, priority: 100, tick: 100))
        XCTAssertNotNil(steal)
        XCTAssertTrue(steal!.stolen)
    }

    // MARK: - Overflow reserve (free slots beyond per-bus caps)

    func testOverflowUsedByBusUnderCap() {
        var alloc = makeAllocator()
        // Fill SFX cap (64 slots, indices 0-63).
        for i in 0..<64 {
            _ = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 100, tick: UInt64(i)))
        }
        // Ambient bus is under cap (0/8). Next free slot globally is index 64
        // (overflow range). Allocation should succeed without stealing.
        let r = alloc.allocate(.init(soundID: .ambientBed, bus: .ambient, priority: 100, tick: 64))
        XCTAssertNotNil(r)
        XCTAssertFalse(r!.stolen)
        XCTAssertEqual(r!.voiceIndex, 64)
    }

    // MARK: - Stealing priority

    func testStealLowestPriorityFirst() {
        var alloc = makeAllocator()
        // Fill SFX cap with priority 100.
        for i in 0..<64 {
            _ = alloc.allocate(.init(soundID: .spellCast, bus: .sfx, priority: 100, tick: UInt64(i)))
        }
        // Request with priority 50 (lower than all victims 100) → cannot steal,
        // drop because victim priority > request priority.
        let result = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 50, tick: 100))
        XCTAssertNil(result)
    }

    func testHigherPriorityRequestStealsLowerPriorityVictim() {
        var alloc = makeAllocator()
        // Fill SFX cap with priority 50.
        for i in 0..<64 {
            _ = alloc.allocate(.init(soundID: .spellCast, bus: .sfx, priority: 50, tick: UInt64(i)))
        }
        // Request with priority 100 (higher) → steals priority 50 victim at index 63.
        let result = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 100, tick: 100))
        XCTAssertNotNil(result)
        XCTAssertTrue(result!.stolen)
        XCTAssertEqual(result!.stolenIndex, 63)
        XCTAssertEqual(result!.voiceIndex, 63)
    }

    func testStealHighestVoiceIndexWhenPriorityTied() {
        var alloc = makeAllocator()
        // Fill SFX cap with same priority.
        for i in 0..<64 {
            _ = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 100, tick: UInt64(i)))
        }
        // Same-priority request steals highest voiceIndex.
        let result = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 100, tick: 100))
        XCTAssertNotNil(result)
        XCTAssertTrue(result!.stolen)
        XCTAssertEqual(result!.stolenIndex, 63)
        XCTAssertEqual(result!.voiceIndex, 63)
    }

    func testHigherPriorityNotStolen() {
        var alloc = makeAllocator()
        // Fill with mixed priorities: 50, 100, 255.
        _ = alloc.allocate(.init(soundID: .materialContact, bus: .sfx, priority: 50, tick: 1))   // idx 0
        _ = alloc.allocate(.init(soundID: .spellCast, bus: .sfx, priority: 100, tick: 2))      // idx 1
        _ = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 255, tick: 3))  // idx 2
        // Fill rest to cap.
        for i in 3..<64 {
            _ = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 255, tick: UInt64(i)))
        }
        // Request with priority 100 → steals priority 50 (index 0), not 100 or 255.
        let result = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 100, tick: 100))
        XCTAssertNotNil(result)
        XCTAssertTrue(result!.stolen)
        XCTAssertEqual(result!.stolenIndex, 0)
    }

    // MARK: - Drop

    func testDropWhenAllSlotsHigherPriority() {
        var alloc = makeAllocator()
        // Fill SFX cap with priority 255.
        for i in 0..<64 {
            _ = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 255, tick: UInt64(i)))
        }
        // Request priority 100 — all victims have priority 255 > 100, so drop.
        let result = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 100, tick: 200))
        XCTAssertNil(result)
    }

    // MARK: - Fade ticks

    func testFreshAllocationFadeTicksZero() {
        var alloc = makeAllocator()
        let result = alloc.allocate(.init(soundID: .explosionHigh, tick: 1))
        XCTAssertNotNil(result)
        XCTAssertEqual(result!.fadeTicks, 0)
    }

    func testStealAllocationFadeTicksOne() {
        var alloc = makeAllocator()
        for i in 0..<64 {
            _ = alloc.allocate(.init(soundID: .explosionHigh, tick: UInt64(i)))
        }
        let result = alloc.allocate(.init(soundID: .explosionHigh, tick: 100))
        XCTAssertNotNil(result)
        XCTAssertTrue(result!.stolen)
        XCTAssertEqual(result!.fadeTicks, 1)
    }

    // MARK: - Determinism

    func testDeterministicAllocationSequence() {
        let requests = [
            VoiceAllocator.VoiceRequest(soundID: .explosionHigh, tick: 1),
            VoiceAllocator.VoiceRequest(soundID: .spellCast, tick: 2),
            VoiceAllocator.VoiceRequest(soundID: .materialContact, tick: 3),
            VoiceAllocator.VoiceRequest(soundID: .explosionHigh, tick: 4),
            VoiceAllocator.VoiceRequest(soundID: .spellCast, tick: 5),
        ]

        var alloc1 = makeAllocator()
        let indices1 = requests.compactMap { alloc1.allocate($0)?.voiceIndex }

        var alloc2 = makeAllocator()
        let indices2 = requests.compactMap { alloc2.allocate($0)?.voiceIndex }

        XCTAssertEqual(indices1, indices2, "Identical request sequence must produce identical allocation sequence")
    }

    func testDeterministicStealSequence() {
        var alloc1 = makeAllocator()
        var alloc2 = makeAllocator()

        // Fill SFX cap.
        for i in 0..<64 {
            _ = alloc1.allocate(.init(soundID: .explosionHigh, tick: UInt64(i)))
            _ = alloc2.allocate(.init(soundID: .explosionHigh, tick: UInt64(i)))
        }

        // Steal sequence — all same priority, so steals index 63, then 62, ...
        let stealRequests = (0..<10).map { VoiceAllocator.VoiceRequest(soundID: .explosionHigh, tick: UInt64(100 + $0)) }

        let indices1 = stealRequests.compactMap { alloc1.allocate($0)?.voiceIndex }
        let indices2 = stealRequests.compactMap { alloc2.allocate($0)?.voiceIndex }

        XCTAssertEqual(indices1, indices2, "Steal sequence must be deterministic")
    }

    // MARK: - Release and reuse

    func testReleaseAndReuse() {
        var alloc = makeAllocator()
        let r1 = alloc.allocate(.init(soundID: .explosionHigh, tick: 1))!
        let r2 = alloc.allocate(.init(soundID: .spellCast, tick: 2))!
        let r3 = alloc.allocate(.init(soundID: .materialContact, tick: 3))!
        XCTAssertEqual([r1.voiceIndex, r2.voiceIndex, r3.voiceIndex], [0, 1, 2])

        // Release middle one.
        alloc.release(r2.voiceIndex)

        // Next allocation should get index 1 (lowest free), not stolen.
        let r4 = alloc.allocate(.init(soundID: .explosionHigh, tick: 4))!
        XCTAssertEqual(r4.voiceIndex, 1)
        XCTAssertFalse(r4.stolen)
    }

    func testReleasedVoiceCanBeStolenLater() {
        var alloc = makeAllocator()
        // Fill SFX cap.
        for i in 0..<64 {
            _ = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 100, tick: UInt64(i)))
        }
        // Release index 0.
        alloc.release(0)
        // Index 0 is now free. Next SFX request: free slot exists, SFX at cap (64/64).
        // Wait — SFX count is still 64 (release set bus to nil, so count is 63).
        // Actually release(0) sets slot 0 to bus=nil, so SFX count is 63 < cap 64.
        // So step 1: free slot 0, SFX under cap → allocate index 0, not stolen.
        let result = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 100, tick: 100))
        XCTAssertNotNil(result)
        XCTAssertFalse(result!.stolen)
        XCTAssertEqual(result!.voiceIndex, 0)
    }

    // MARK: - Inspection API

    func testOccupiedCountAndReset() {
        var alloc = makeAllocator()
        XCTAssertEqual(alloc.occupiedCount, 0)

        _ = alloc.allocate(.init(soundID: .explosionHigh, tick: 1))
        _ = alloc.allocate(.init(soundID: .spellCast, tick: 2))
        XCTAssertEqual(alloc.occupiedCount, 2)

        alloc.reset()
        XCTAssertEqual(alloc.occupiedCount, 0)
    }

    func testSlotStatesAfterAllocation() {
        var alloc = makeAllocator()
        _ = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 100, tick: 5))
        let states = alloc.slotStates()
        XCTAssertEqual(states.count, VoiceAllocator.voiceCount)
        XCTAssertEqual(states[0].bus, .sfx)
        XCTAssertEqual(states[0].priority, 100)
        XCTAssertEqual(states[0].tick, 5)
        // Slot 1 should be empty.
        XCTAssertNil(states[1].bus)
    }

    // MARK: - Generations and scheduling mode

    /// Fills the sfx bus, then steals voice 63. Returns both allocations of that voice.
    private func stealLastSFXVoice(_ alloc: inout VoiceAllocator)
        throws -> (old: VoiceAllocator.VoiceAllocation, new: VoiceAllocator.VoiceAllocation) {
        var last: VoiceAllocator.VoiceAllocation?
        for i in 0..<64 {
            last = alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 100, tick: UInt64(i)))
        }
        let old = try XCTUnwrap(last)
        let new = try XCTUnwrap(alloc.allocate(.init(soundID: .explosionHigh, bus: .sfx, priority: 200, tick: 100)))
        XCTAssertTrue(new.stolen)
        XCTAssertEqual(old.voiceIndex, 63)
        XCTAssertEqual(new.voiceIndex, 63)
        return (old, new)
    }

    func testStaleReleaseAfterStealLeavesVoiceAllocated() throws {
        var alloc = makeAllocator()
        let (old, new) = try stealLastSFXVoice(&alloc)

        XCTAssertFalse(alloc.release(63, generation: old.generation))
        XCTAssertEqual(alloc.slotStates()[63].bus, .sfx)
        XCTAssertEqual(alloc.slotStates()[63].priority, 200)
        XCTAssertEqual(alloc.slotStates()[63].tick, 100)
        XCTAssertEqual(alloc.occupiedCount, 64)

        XCTAssertTrue(alloc.release(63, generation: new.generation))
        XCTAssertNil(alloc.slotStates()[63].bus)
        XCTAssertEqual(alloc.occupiedCount, 63)
    }

    func testStaleReleaseAfterReallocationLeavesVoiceAllocated() throws {
        var alloc = makeAllocator()
        let old = try XCTUnwrap(alloc.allocate(.init(soundID: .explosionHigh, tick: 1)))
        alloc.release(old.voiceIndex)
        let new = try XCTUnwrap(alloc.allocate(.init(soundID: .explosionHigh, tick: 2)))
        XCTAssertEqual(new.voiceIndex, old.voiceIndex)
        XCTAssertFalse(new.stolen)

        XCTAssertFalse(alloc.release(old.voiceIndex, generation: old.generation))
        XCTAssertEqual(alloc.occupiedCount, 1)
        XCTAssertTrue(alloc.release(new.voiceIndex, generation: new.generation))
        XCTAssertEqual(alloc.occupiedCount, 0)
    }

    func testGenerationSurvivesReset() throws {
        var alloc = makeAllocator()
        let old = try XCTUnwrap(alloc.allocate(.init(soundID: .explosionHigh, tick: 1)))
        alloc.reset()
        let new = try XCTUnwrap(alloc.allocate(.init(soundID: .explosionHigh, tick: 2)))
        XCTAssertEqual(new.voiceIndex, old.voiceIndex)

        XCTAssertFalse(alloc.release(old.voiceIndex, generation: old.generation))
        XCTAssertEqual(alloc.occupiedCount, 1)
        XCTAssertTrue(alloc.release(new.voiceIndex, generation: new.generation))
    }

    func testReleaseWithGenerationIgnoresFreeAndOutOfRangeVoices() throws {
        var alloc = makeAllocator()
        let allocation = try XCTUnwrap(alloc.allocate(.init(soundID: .explosionHigh, tick: 1)))

        XCTAssertFalse(alloc.release(1, generation: 0))
        XCTAssertFalse(alloc.release(-1, generation: allocation.generation))
        XCTAssertFalse(alloc.release(VoiceAllocator.voiceCount, generation: allocation.generation))
        XCTAssertEqual(alloc.occupiedCount, 1)

        XCTAssertTrue(alloc.release(0, generation: allocation.generation))
        XCTAssertFalse(alloc.release(0, generation: allocation.generation))
    }

    func testSchedulingModeInterruptsExactlyWhenStolen() throws {
        var alloc = makeAllocator()
        let free = try XCTUnwrap(alloc.allocate(.init(soundID: .explosionHigh, tick: 1)))
        XCTAssertFalse(free.stolen)
        XCTAssertEqual(free.schedulingMode, .queue)

        alloc.reset()
        let (_, busCapSteal) = try stealLastSFXVoice(&alloc)
        XCTAssertEqual(busCapSteal.schedulingMode, .interrupt)

        // The pool-exhausted steal is constructed: the bus caps sum to 92, so
        // `allocate` cannot fill all 128 voices.
        let poolExhaustedSteal = VoiceAllocator.VoiceAllocation(voiceIndex: 127, stolen: true, stolenIndex: 127,
                                                                fadeTicks: 1, generation: 1)
        XCTAssertEqual(poolExhaustedSteal.schedulingMode, .interrupt)
    }
}
