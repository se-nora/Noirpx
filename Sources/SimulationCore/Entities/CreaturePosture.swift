/// One leg as `CreatureMotion` moves it.
struct CreatureLeg: Equatable, Sendable {
    let limb: CreatureLimb
    /// Q8, relative to the box origin, where the foot stands.
    let foot: FixedPoint
    /// Whether this leg is half a gait cycle ahead of the others.
    let isHalfCycleAhead: Bool
    /// Q8 distance from `foot` to the middle of its steps.
    var stepCenter = 0
    /// Whether the foot is lifted when the creature rears.
    let isFront: Bool
}

/// How a joint finds its place once its parent has one.
enum CreaturePoseRule: Equatable, Sendable {
    case root
    /// Turns with the trunk; `order` counts from 1 at the root.
    case spine(order: Int)
    case head, jaw, spitter
    /// Fixed to the head or to the trunk part of that order.
    case onHead
    case onBody(order: Int)
    case feeler(order: Int)
    case tail(order: Int)
    case fin(index: Int)
    /// `outward` is the side it points to: 1 forward, -1 backward.
    case wing(outward: Int, order: Int)
    case arm(outward: Int, isFar: Bool, order: Int)
    case staff(outward: Int)
    /// Solves the knee and the foot, which is the next joint.
    case knee(CreatureLeg)
    case foot
    case segment
}

/// What a creature does with its whole body on one tick, facing right. Angles
/// are 1/256 turns, distances Q8.
struct CreaturePosture {
    var shiftX = 0
    var shiftY = 0
    /// Turn of the trunk; positive raises the front.
    var pitch = 0
    /// Further turn of each spine joint against the one before.
    var spine = 0
    /// Turn of the head against the trunk; positive looks up.
    var head = 0
    /// How far the jaw hangs open.
    var jaw = 0
    var spitter = 0
    var armLift = 0
    /// Turn of the forearm on top of that.
    var elbowLift = 0
    var wingLift = 0
    var tail = 0
    var feeler = 0
    /// How far the front feet are off the ground.
    var frontLift = 0
    /// Height above the ground in the middle of a hop, when the feet hang from
    /// the body. Nil while they stand.
    var hopHeight: Int?

    /// Adds `other` at `share` of 256.
    mutating func add(_ other: CreaturePosture, share: Int = 256) {
        shiftX += other.shiftX * share / 256
        shiftY += other.shiftY * share / 256
        pitch += other.pitch * share / 256
        spine += other.spine * share / 256
        head += other.head * share / 256
        jaw += other.jaw * share / 256
        spitter += other.spitter * share / 256
        armLift += other.armLift * share / 256
        elbowLift += other.elbowLift * share / 256
        wingLift += other.wingLift * share / 256
        tail += other.tail * share / 256
        feeler += other.feeler * share / 256
        frontLift += other.frontLift * share / 256
        hopHeight = hopHeight ?? other.hopHeight
    }
}

/// The postures of the states, per body plan. `unit` is a sixteenth of the
/// height of the collision box.
extension CreaturePosture {
    /// Leaning after its prey, mouth open.
    static func chasing(_ plan: CreatureBodyPlan, _ manner: CreatureManner, unit: Int) -> CreaturePosture {
        var posture = CreaturePosture()
        posture.jaw = 14
        posture.spitter = -6
        switch plan {
        case .crawler, .grub:
            (posture.shiftX, posture.pitch, posture.head, posture.tail) = (unit, -4, 10, -10)
        case .hopper:
            (posture.shiftX, posture.pitch, posture.head) = (unit, -8, 10)
        case .winged, .finned:
            (posture.shiftX, posture.pitch, posture.head) = (unit, -12, 8)
        case .upright:
            (posture.shiftX, posture.pitch, posture.head) = (unit, -12, 8)
            (posture.armLift, posture.elbowLift) = manner.holdsArmsUp ? (-20, 10) : (18, 14)
        case .worm:
            break
        }
        return posture
    }

    /// Low and stretched out, everything trailing.
    static func fleeing(_ plan: CreatureBodyPlan, _ manner: CreatureManner, unit: Int) -> CreaturePosture {
        var posture = CreaturePosture()
        (posture.shiftX, posture.shiftY) = (2 * unit, -2 * unit)
        switch plan {
        case .crawler:
            (posture.pitch, posture.head, posture.tail) = (-4, 6, 24)
        case .grub:
            (posture.shiftY, posture.pitch, posture.head) = (0, -4, -20)
        case .hopper:
            (posture.shiftY, posture.pitch, posture.head) = (-unit, -10, 6)
        case .winged, .finned:
            (posture.pitch, posture.head, posture.wingLift, posture.tail) = (-14, 6, -12, 10)
        case .upright:
            (posture.shiftY, posture.pitch, posture.head) = (-unit, -18, 6)
            (posture.armLift, posture.elbowLift) = manner.holdsArmsUp ? (-40, -20) : (-34, -8)
        case .worm:
            break
        }
        return posture
    }

    /// Drawn back as far as it goes just before the attack.
    static func woundUp(_ plan: CreatureBodyPlan, _ manner: CreatureManner, unit: Int) -> CreaturePosture {
        var posture = CreaturePosture()
        posture.jaw = 44
        posture.spitter = 20
        posture.feeler = 56
        posture.shiftX = -2 * unit
        switch plan {
        case .crawler:
            (posture.shiftY, posture.pitch, posture.head, posture.tail) = (unit, 24, 12, -20)
            posture.frontLift = 4 * unit
        case .hopper:
            (posture.shiftY, posture.pitch, posture.head) = (-3 * unit, 14, 8)
        case .winged:
            (posture.pitch, posture.head, posture.wingLift, posture.tail) = (18, 6, 26, 14)
        case .finned:
            (posture.pitch, posture.head, posture.tail) = (22, 8, 24)
        case .upright:
            (posture.shiftY, posture.pitch, posture.head) = (-2 * unit, 14, 6)
            (posture.armLift, posture.elbowLift) = manner.holdsArmsUp ? (22, 16) : (62, 10)
        case .grub:
            // It curls up around its fuse.
            (posture.shiftX, posture.shiftY, posture.head, posture.spine) = (0, 2 * unit, 54, -30)
            posture.frontLift = 3 * unit
        case .worm:
            break
        }
        return posture
    }

    /// Thrown forward onto its prey.
    static func attacking(_ plan: CreatureBodyPlan, _ manner: CreatureManner, unit: Int) -> CreaturePosture {
        var posture = CreaturePosture()
        (posture.shiftX, posture.feeler) = (3 * unit, 40)
        posture.spitter = -10
        switch plan {
        case .crawler, .grub:
            (posture.shiftY, posture.pitch, posture.head, posture.tail) = (-unit, -10, 14, -24)
        case .hopper:
            (posture.pitch, posture.head) = (-14, 18)
        case .winged, .finned:
            (posture.pitch, posture.head, posture.wingLift, posture.tail) = (-16, 12, 26, 16)
        case .upright:
            (posture.shiftY, posture.pitch, posture.head) = (-unit, -18, 10)
            (posture.armLift, posture.elbowLift) = manner.holdsArmsUp ? (-44, 6) : (52, 4)
        case .worm:
            break
        }
        return posture
    }

    /// Knocked back by a hit.
    static func flinching(_ plan: CreatureBodyPlan, _ manner: CreatureManner, unit: Int) -> CreaturePosture {
        var posture = CreaturePosture()
        (posture.shiftX, posture.shiftY) = (-3 * unit, -2 * unit)
        (posture.pitch, posture.head, posture.jaw, posture.spitter) = (8, 26, 24, 24)
        (posture.tail, posture.feeler) = (plan == .crawler ? -14 : 10, -30)
        // A tall figure leans far enough without being thrown as far.
        if plan == .upright { posture.shiftX = -unit }
        // Thrown up, its wings stay near it.
        if plan == .winged { (posture.shiftX, posture.wingLift) = (-2 * unit, 16) }
        (posture.armLift, posture.elbowLift) = manner.holdsArmsUp ? (-30, 40) : (34, 40)
        posture.frontLift = plan == .upright ? 0 : unit
        return posture
    }
}
