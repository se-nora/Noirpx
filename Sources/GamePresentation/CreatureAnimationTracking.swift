import SimulationCore

extension CreatureAnimationState {
    /// The animation state `creature` shows. Death wins over a hit flash, which
    /// wins over an attack (wind-up included), which wins over movement.
    init(_ creature: Creature) {
        if !creature.alive {
            self = .death
        } else if creature.hitFlashTicksRemaining > 0 {
            self = .hurt
        } else if creature.state == .attack || creature.state == .windingUp {
            self = .attack
        } else if creature.velocity.x != 0 || creature.velocity.y != 0 {
            self = .walk
        } else {
            self = .idle
        }
    }
}

/// When each creature of a run entered its current animation state, so that
/// one-shot animations play from their first frame. Presentation-only: kept by
/// the caller across the frames of one run and passed to
/// `RenderFrameBuilder.make`, which updates it. Holds one entry per creature
/// listed in the last update.
public struct CreatureAnimationTracking: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        var state: CreatureAnimationState
        /// Tick the state began; nil for a creature that was already dead when
        /// the run started, which is never drawn.
        var entryTick: UInt64?
    }

    /// Ticks a corpse sprite is drawn, counted from the tick its death began.
    static let deathDurationTicks: UInt64 = 6

    private(set) var entries: [UInt64: Entry] = [:]
    /// Whether the next update is the first of a run, whose dead creatures
    /// died before it.
    private var isRunStart = false

    public init() {}

    /// Tracking for the start of a run. Its first update records the creatures
    /// already dead as never drawn, whatever `diedThisTick` says: a cave save
    /// stores its corpses with the flag still set.
    public static let runStart: CreatureAnimationTracking = {
        var tracking = CreatureAnimationTracking()
        tracking.isRunStart = true
        return tracking
    }()

    /// Records the animation states of `creatures` at `tick`. A creature that
    /// stays in its state keeps its entry; one that changes state, or whose
    /// entry lies after `tick`, starts a new one. A dead creature starts its
    /// death once, on the first update that sees `diedThisTick`, which stays
    /// set on a corpse. Ids missing from `creatures` lose their entry.
    mutating func update(creatures: [Creature], tick: UInt64) {
        var updated: [UInt64: Entry] = [:]
        updated.reserveCapacity(creatures.count)
        for creature in creatures {
            let state = CreatureAnimationState(creature)
            if let entry = entries[creature.id], entry.state == state {
                let startsLater = entry.entryTick.map { $0 > tick } ?? false
                updated[creature.id] = startsLater ? Entry(state: state, entryTick: tick) : entry
            } else if state != .death {
                updated[creature.id] = Entry(state: state, entryTick: tick)
            } else if isRunStart {
                updated[creature.id] = Entry(state: state, entryTick: nil)
            } else if creature.diedThisTick {
                updated[creature.id] = Entry(state: state, entryTick: tick)
            }
        }
        entries = updated
        isRunStart = false
    }

    /// The entry tick of creature `id` if it is drawn at `tick`; nil for a
    /// corpse outside its death animation and for an unknown id.
    func drawnEntryTick(id: UInt64, tick: UInt64) -> UInt64? {
        guard let entry = entries[id], let entryTick = entry.entryTick else { return nil }
        if entry.state == .death, tick >= entryTick, tick - entryTick >= Self.deathDurationTicks { return nil }
        return entryTick
    }
}
