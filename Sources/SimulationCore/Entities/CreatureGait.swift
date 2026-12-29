/// Where a creature is in its walk. The distance travelled drives it, so a foot
/// on the ground stays where it was put.
struct CreatureGait {
    /// Q8 distance of one cycle; each foot stands during the first half of its own.
    private let stride: Int
    private let travelled: Int
    /// How far the feet follow the walk instead of standing at rest, of 256.
    private let share: Int
    /// Whether the last step moved it. Without one no foot hangs in the air.
    private let isStepping: Bool

    init(of creature: Creature, plan: CreatureBodyPlan, manner: CreatureManner, travelled: Int) {
        stride = manner.stride
        self.travelled = travelled
        // A hopper never walks.
        isStepping = creature.velocity != .zero && plan != .hopper
        let settled = min(256, 32 * creature.stateTicks)
        switch creature.state {
        case .wander: share = isStepping ? settled : 0
        case .chase, .fleeing, .attack: share = isStepping ? 256 : 0
        case .idle, .windingUp: share = isStepping ? 256 - settled : 0
        case .dead: share = 0
        }
    }

    /// Position in the cycle in 1/256 turns.
    private var angle: Int { ((travelled % stride + stride) % stride) * IntegerAngle.fullTurn / stride }

    /// How far the walk lowers the trunk, which gives the legs room to step. It is
    /// highest over a standing foot, twice per cycle.
    func sinking(plan: CreatureBodyPlan, unit: Int) -> Int {
        let unit = Self.sinkingUnit(plan, unit)
        return (IntegerAngle.wave(2 * angle, amplitude: unit / 2) - 3 * unit / 2) * share / 256
    }

    /// A grub's belly is too close to the ground to sink as far as the others, and
    /// an upright on its long straight legs would seem to sit.
    private static func sinkingUnit(_ plan: CreatureBodyPlan, _ unit: Int) -> Int {
        switch plan {
        case .grub: unit / 4
        case .upright: unit / 2
        case .crawler, .hopper, .winged, .finned, .worm: unit
        }
    }

    /// How much of the resting motion is left while it walks, of 256.
    var restShare: Int { 256 - share }

    var armSwing: Int { IntegerAngle.wave(angle, amplitude: 18 * share / 256) }

    /// Turn of the trunk part `order` steps from the root.
    func bodyTurn(_ order: Int, plan: CreatureBodyPlan, posture: CreaturePosture) -> Int {
        Self.bodyTurn(order, plan: plan, posture: posture, angle: angle, share: share)
    }

    /// A grub ripples as it crawls, each part a quarter of a cycle after the last.
    private static func bodyTurn(_ order: Int, plan: CreatureBodyPlan, posture: CreaturePosture,
                                 angle: Int, share: Int) -> Int {
        let ripple = plan == .grub ? IntegerAngle.wave(angle - 64 * order, amplitude: 10 * share / 256) : 0
        return posture.pitch - posture.spine * order + ripple
    }

    /// The target of `leg`'s foot, relative to the box origin and facing right.
    func foot(of leg: CreatureLeg, posture: CreaturePosture) -> FixedPoint {
        if let height = posture.hopHeight {
            // The hind legs push off for as long as they reach the ground. Then all
            // are drawn up and reach forward for the landing.
            let isPushing = posture.pitch > 0 && !leg.isFront
            return leg.foot + (isPushing
                ? FixedPoint(x: -160, y: Int32(-min(height, 192)))
                : FixedPoint(x: 112, y: Int32(posture.pitch < 0 ? -min(height, 64) : 64)))
        }
        let step = step(isHalfCycleAhead: leg.isHalfCycleAhead)
        let lift = leg.isFront ? posture.frontLift : 0
        return leg.foot + FixedPoint(x: Int32((leg.stepCenter + step.x) * share / 256), y: Int32(step.y * share / 256 + lift))
    }

    /// Offset of a foot from the middle of its steps.
    private func step(isHalfCycleAhead: Bool) -> (x: Int, y: Int) {
        let half = stride / 2
        let position = ((travelled + (isHalfCycleAhead ? half : 0)) % stride + stride) % stride
        if position < half { return (half / 2 - position, 0) }
        // Swinging forward again: gently off the ground and gently down.
        let part = 256 * (position - half) / half
        let eased = part * part * (768 - 2 * part) / 65536
        let height = isStepping ? Self.lift(stride: stride) * part * (256 - part) / 16384 : 0
        return (half * eased / 256 - half / 2, height)
    }

    /// Q8 height of a foot in the middle of its swing.
    private static func lift(stride: Int) -> Int { stride / 6 }

    // MARK: - Fitting

    /// A leg and the trunk joints from the root to its hip, at rest.
    struct HungLeg {
        let leg: CreatureLeg
        let trunk: [FixedPoint]
    }

    /// The strip of ground, as Q8 distances from where the foot stands at rest,
    /// that the leg reaches in every posture it walks in.
    private static func strip(of entry: HungLeg, plan: CreatureBodyPlan, postures: [CreaturePosture],
                              unit: Int) -> ClosedRange<Int>? {
        let (leg, trunk) = (entry.leg, entry.trunk)
        guard let root = trunk.first, let restingHip = trunk.last else {
            preconditionFailure("a leg hangs from the trunk")
        }
        let sinking = sinkingUnit(plan, unit)
        var (low, high) = (Int.min, Int.max)
        for posture in postures {
            for angle in Swift.stride(from: 0, to: IntegerAngle.fullTurn, by: 8) {
                var hip = root + FixedPoint(x: Int32(posture.shiftX), y: Int32(posture.shiftY))
                for order in trunk.indices.dropFirst() {
                    let turn = bodyTurn(order, plan: plan, posture: posture, angle: angle, share: 256)
                    hip = hip + IntegerAngle.rotate(trunk[order] - trunk[order - 1], by: turn)
                }
                let hipX = Int(hip.x - leg.foot.x)
                let height = Int(hip.y - leg.foot.y)
                // A leg folds up most when its hip is level with its foot.
                guard let highest = leg.limb.sidewaysReach(height: height - sinking),
                      let lowest = leg.limb.sidewaysReach(height: max(0, height - 2 * sinking))
                else { return nil }
                // Legs too unequal to fold under the hip stay on their side of it.
                let isAhead = leg.foot.x >= restingHip.x
                low = max(low, hipX + (lowest.nearest > 0 && isAhead ? lowest.nearest : -highest.farthest))
                high = min(high, hipX + (lowest.nearest > 0 && !isAhead ? -lowest.nearest : highest.farthest))
            }
        }
        return low <= high ? low...high : nil
    }

    /// The longest stride up to `wanted` that every leg can take without its foot
    /// slipping, and the legs with their steps moved to where they reach them.
    static func fitted(_ legs: [HungLeg], plan: CreatureBodyPlan, wanted: Int,
                       postures: [CreaturePosture], unit: Int) -> (stride: Int, legs: [CreatureLeg]) {
        let strips = legs.map { entry -> ClosedRange<Int> in
            guard let strip = strip(of: entry, plan: plan, postures: postures, unit: unit) else {
                preconditionFailure("a leg does not reach the ground in every posture it walks in")
            }
            return strip
        }
        // A foot stands for half a stride, a quarter to either side of the middle.
        let quarter = strips.reduce(wanted / 4) { min($0, ($1.upperBound - $1.lowerBound) / 2) }
        let fitted = zip(legs, strips).map { entry, strip -> CreatureLeg in
            var leg = entry.leg
            leg.stepCenter = min(max(0, strip.lowerBound + quarter), strip.upperBound - quarter)
            return leg
        }
        return (4 * quarter, fitted)
    }
}
