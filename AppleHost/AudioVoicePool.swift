import Foundation

/// Pure Foundation voice allocator for the 128-voice pool with priority stealing.
/// No AVFoundation dependencies — deterministic and testable without audio hardware.
public struct VoiceAllocator: Sendable {

    /// Total voices in the pool.
    public static let voiceCount = 128

    /// Per-bus voice caps. Sum = 92; remaining 36 are overflow reserve.
    public static let busCaps: [AudioRouter.Bus: Int] = [
        .sfx: 64,
        .ambient: 8,
        .music: 4,
        .voice: 16
    ]

    /// Request for a voice allocation.
    public struct VoiceRequest: Sendable, Equatable {
        public let soundID: AudioRouter.SoundID
        public let bus: AudioRouter.Bus
        public let priority: UInt8
        /// Simulation tick at which the request was made. Tertiary tie-breaker
        /// when priority and voiceIndex are equal (oldest tick stolen first).
        public let tick: UInt64

        public init(soundID: AudioRouter.SoundID, bus: AudioRouter.Bus, priority: UInt8, tick: UInt64) {
            self.soundID = soundID
            self.bus = bus
            self.priority = priority
            self.tick = tick
        }
    }

    /// How a voice's player takes the new buffer.
    public enum SchedulingMode: Sendable, Equatable { case queue, interrupt }

    /// Result of a voice allocation attempt.
    public struct VoiceAllocation: Sendable, Equatable {
        public let voiceIndex: Int          // 0..127
        public let stolen: Bool             // true if this allocation stole a voice
        public let stolenIndex: Int?        // index of the stolen voice, if stolen
        public let fadeTicks: Int           // fade envelope in ticks (1 tick ≈ 16.7ms @ 60Hz)
        public let generation: UInt64       // which allocation of the voice this is

        public var schedulingMode: SchedulingMode { stolen ? .interrupt : .queue }

        public init(voiceIndex: Int, stolen: Bool, stolenIndex: Int?, fadeTicks: Int, generation: UInt64) {
            self.voiceIndex = voiceIndex
            self.stolen = stolen
            self.stolenIndex = stolenIndex
            self.fadeTicks = fadeTicks
            self.generation = generation
        }
    }

    /// Internal slot state.
    private struct Slot: Sendable {
        var bus: AudioRouter.Bus?
        var priority: UInt8
        var tick: UInt64
    }

    // 128 fixed slots.
    private var slots: [Slot]
    // Allocations of each voice so far. Kept apart from Slot, which release(_:)
    // and reset() replace; neither touches the generations.
    private var generations: [UInt64]
    // Bus-local free lists (indices of slots assigned to each bus that are currently free).
    // We track occupancy per bus via slot.bus.
    // Global free list: slots with bus == nil.

    public init() {
        // All slots start as globally free (bus = nil, priority = 0, tick = 0).
        // The tick is used for tie-breaking: oldest tick = lowest priority for stealing.
        // When a slot is allocated, we set its bus, priority, tick.
        // When freed (not modeled here; real engine manages lifetime), the slot becomes free.
        // For the pure allocator, we only allocate; freeing is handled by the engine
        // by calling allocate with a special "free" request or by the engine tracking
        // voice lifetimes externally. The pure allocator is stateless across calls
        // if the engine passes the full current state each time.
        //
        // Design: The allocator is called with the current pool state (which slots are
        // occupied by which bus/priority/tick) and a list of new requests. It returns
        // allocations for those requests, updating the pool state.
        //
        // But the goal says "Identical request order → identical allocation sequence",
        // implying the allocator is stateful and called sequentially per request.
        // Let's make it stateful with an explicit allocate(request:) method.
        self.slots = Array(repeating: Slot(bus: nil, priority: 0, tick: 0), count: Self.voiceCount)
        self.generations = Array(repeating: 0, count: Self.voiceCount)
    }

    /// Allocate a voice for the request, mutating internal state.
    /// Returns nil if the request is dropped (pool exhausted and steal would drop).
    public mutating func allocate(_ request: VoiceRequest) -> VoiceAllocation? {
        // Step 1: Free slot available AND bus under cap → allocate free slot.
        let busCap = Self.busCaps[request.bus] ?? Self.voiceCount
        let currentBusCount = slots.filter { $0.bus == request.bus }.count

        if let freeIndex = slots.firstIndex(where: { $0.bus == nil }) {
            if currentBusCount < busCap {
                let generation = occupy(freeIndex, for: request)
                return VoiceAllocation(voiceIndex: freeIndex, stolen: false, stolenIndex: nil, fadeTicks: 0,
                                       generation: generation)
            }
            // Bus at cap but global free exists → fall through to bus steal (Step 3).
        }

        // Step 2: Global pool exhausted (no free slots anywhere) → steal globally lowest.
        // This takes priority over bus-steal: a globally-evicted victim is the
        // lowest (priority, voiceIndex, oldest tick) across ALL buses, not just
        // the requesting bus. Only steal if the victim's priority is <= request
        // priority — never displace a more important voice for a less important one.
        let occupiedIndices = slots.indices.filter { slots[$0].bus != nil }
        if occupiedIndices.count == Self.voiceCount {
            if let victimIndex = occupiedIndices.min(by: { a, b in
                let pa = slots[a].priority
                let pb = slots[b].priority
                if pa != pb { return pa < pb }
                if a != b { return a > b }
                return slots[a].tick > slots[b].tick
            }), slots[victimIndex].priority <= request.priority {
                let generation = occupy(victimIndex, for: request)
                return VoiceAllocation(voiceIndex: victimIndex, stolen: true, stolenIndex: victimIndex, fadeTicks: 1,
                                       generation: generation)
            }
            return nil
        }

        // Step 3: Bus at cap (but global free slots exist) → steal lowest within bus.
        // Only steal if the victim's priority is <= request priority.
        let busIndices = slots.indices.filter { slots[$0].bus == request.bus }
        if !busIndices.isEmpty {
            if let victimIndex = busIndices.min(by: { a, b in
                let pa = slots[a].priority
                let pb = slots[b].priority
                if pa != pb { return pa < pb }
                if a != b { return a > b }
                return slots[a].tick > slots[b].tick
            }), slots[victimIndex].priority <= request.priority {
                let generation = occupy(victimIndex, for: request)
                return VoiceAllocation(voiceIndex: victimIndex, stolen: true, stolenIndex: victimIndex, fadeTicks: 1,
                                       generation: generation)
            }
            return nil
        }

        // Step 4: Drop (no free slot, no eligible steal victim).
        return nil
    }

    /// Writes the request into the slot and returns the voice's new generation.
    private mutating func occupy(_ index: Int, for request: VoiceRequest) -> UInt64 {
        generations[index] &+= 1
        slots[index] = Slot(bus: request.bus, priority: request.priority, tick: request.tick)
        return generations[index]
    }

    /// Reset the allocator to empty state (for testing).
    public mutating func reset() {
        slots = Array(repeating: Slot(bus: nil, priority: 0, tick: 0), count: Self.voiceCount)
    }

    /// Release a voice by index back to the free pool.
    public mutating func release(_ voiceIndex: Int) {
        guard voiceIndex >= 0, voiceIndex < Self.voiceCount else { return }
        slots[voiceIndex] = Slot(bus: nil, priority: 0, tick: 0)
    }

    /// Frees the voice only while `generation` is its latest allocation. True if it freed it.
    @discardableResult
    public mutating func release(_ voiceIndex: Int, generation: UInt64) -> Bool {
        guard voiceIndex >= 0, voiceIndex < Self.voiceCount,
              slots[voiceIndex].bus != nil,
              generations[voiceIndex] == generation else { return false }
        release(voiceIndex)
        return true
    }

    /// Get current slot states (for testing/inspection).
    public func slotStates() -> [(bus: AudioRouter.Bus?, priority: UInt8, tick: UInt64)] {
        slots.map { ($0.bus, $0.priority, $0.tick) }
    }

    /// Count of slots assigned to a bus.
    public func count(for bus: AudioRouter.Bus) -> Int {
        slots.filter { $0.bus == bus }.count
    }

    /// Total occupied slots.
    public var occupiedCount: Int {
        slots.filter { $0.bus != nil }.count
    }
}

/// Extension to create VoiceRequest from AudioRouter.SoundID and tick.
extension VoiceAllocator.VoiceRequest {
    public init(soundID: AudioRouter.SoundID, tick: UInt64) {
        self.init(soundID: soundID, bus: soundID.bus, priority: soundID.priority, tick: tick)
    }
}