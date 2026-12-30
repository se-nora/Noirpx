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
/// one-shot animations play from their first frame, and the figure it was last
/// published with, so that an attack grows out of it. Presentation-only: kept by
/// the caller across the frames of one run and passed to
/// `RenderFrameBuilder.make`, which updates it. Holds one entry per creature
/// listed in the last update, and one figure per creature drawn after it.
public struct CreatureAnimationTracking: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        var state: CreatureAnimationState
        /// Tick the state began; nil for a creature that was already dead when
        /// the run started, which is never drawn.
        var entryTick: UInt64?
    }

    /// What a creature is published with: its pose, eased into an attack.
    struct Figure: Equatable, Sendable {
        let kind: Creature.Kind
        /// Tick of the update that made it.
        let tick: UInt64
        /// -1 left, +1 right, as `CreatureMotion` poses it.
        let facing: Int
        let isAttacking: Bool
        let ease: AttackEase?
        /// World Q8, in the order of `CreatureAnatomy.joints`.
        let joints: [FixedPoint]
    }

    /// The way from the last figure before an attack into the attack's pose,
    /// which the simulation takes in a single tick.
    struct AttackEase: Equatable, Sendable {
        /// Ticks after the entry at which nothing is left of the offsets.
        static let durationTicks: UInt64 = 3

        let entryTick: UInt64
        /// Per joint, from the attack's pose at `entryTick` to the figure
        /// published before it.
        let offsets: [FixedPoint]

        /// Adds what is left at `tick`: 3/4 of every offset at the entry, then
        /// 2/4, 1/4 and nothing.
        func apply(to joints: inout [FixedPoint], at tick: UInt64) {
            let age = tick - entryTick
            guard age < Self.durationTicks else { return }
            let share = Int32(Self.durationTicks - age)
            let whole = Int32(Self.durationTicks + 1)
            for index in joints.indices {
                let offset = offsets[index]
                joints[index] = joints[index] + FixedPoint(x: offset.x * share / whole, y: offset.y * share / whole)
            }
        }
    }

    /// Ticks a corpse is drawn, counted from the tick its death began.
    static let deathDurationTicks: UInt64 = 6

    private(set) var entries: [UInt64: Entry] = [:]
    private(set) var figures: [UInt64: Figure] = [:]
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
    /// set on a corpse. Ids missing from `creatures` lose their entry. Then poses
    /// the figure of every creature drawn at `tick` and forgets all others.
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
        updateFigures(creatures: creatures, tick: tick)
    }

    private mutating func updateFigures(creatures: [Creature], tick: UInt64) {
        var updated: [UInt64: Figure] = [:]
        updated.reserveCapacity(creatures.count)
        for creature in creatures where drawnEntryTick(id: creature.id, tick: tick) != nil {
            updated[creature.id] = Self.figure(of: creature, tick: tick, after: figures[creature.id])
        }
        figures = updated
    }

    /// The figure of `creature` at `tick`, eased out of `last`, the one it was
    /// published with before; nil when there is none.
    static func figure(of creature: Creature, tick: UInt64, after last: Figure?) -> Figure {
        let anatomy = CreatureAnatomy.anatomy(for: creature.kind)
        var joints = [FixedPoint](repeating: .zero, count: anatomy.joints.count)
        CreatureMotion.writeWorldPose(of: creature, into: &joints)
        let facing = creature.direction < 0 ? -1 : 1
        let isAttacking = creature.state == .attack
        var ease: AttackEase?
        // Turned around, every joint is mirrored: nothing of the last figure fits.
        if isAttacking, anatomy.plan != .worm, let last, last.kind == creature.kind,
           last.facing == facing, last.tick <= tick {
            ease = last.isAttacking ? last.ease : attackEase(from: last, to: joints, tick: tick)
        }
        ease?.apply(to: &joints, at: tick)
        return Figure(kind: creature.kind, tick: tick, facing: facing, isAttacking: isAttacking,
                      ease: ease, joints: joints)
    }

    /// The ease from the figure `last` into the attack pose `joints`; nil when
    /// the root is further away than an attack can throw it, so the creature was
    /// moved by something else: its longest move, a cell for the tail of the step
    /// before it and a box height for the change of posture.
    private static func attackEase(from last: Figure, to joints: [FixedPoint], tick: UInt64) -> AttackEase? {
        let longest = Creature.longestMove(of: last.kind)
        let height = species(for: last.kind).height
        guard abs(Int(last.joints[0].x) - Int(joints[0].x)) <= 256 * (longest.columns + 1 + height),
              abs(Int(last.joints[0].y) - Int(joints[0].y)) <= 256 * (longest.rows + 1 + height) else { return nil }
        let offsets = zip(last.joints, joints).map { FixedPoint(x: $0.x - $1.x, y: $0.y - $1.y) }
        return AttackEase(entryTick: tick, offsets: offsets)
    }

    /// The entry tick of creature `id` if it is drawn at `tick`; nil for a
    /// corpse outside its death animation and for an unknown id.
    func drawnEntryTick(id: UInt64, tick: UInt64) -> UInt64? {
        guard let entry = entries[id], let entryTick = entry.entryTick else { return nil }
        if entry.state == .death, tick >= entryTick, tick - entryTick >= Self.deathDurationTicks { return nil }
        return entryTick
    }
}
