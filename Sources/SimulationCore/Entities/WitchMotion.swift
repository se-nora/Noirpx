/// The witch's procedural pose: state, gait phase, blend, root dip and facing,
/// advanced once per tick from what the character did.
///
/// The anchors (dip, feet, hands) are kept facing right and move toward the
/// state's targets; knees, elbows and the wand tip are solved when posing. All
/// of it is in the units of `WitchRig.referenceHeight`; only `put` scales.
public struct WitchMotion: Equatable, Sendable {
    public enum State: CaseIterable, Sendable {
        case idle, run, rising, falling, levitating
    }

    /// One walked cell, 256 Q8 of the world, in the units of the pose.
    private static let referencePerCell = 256 * WitchRig.referenceHeight / FixtureCharacter.height
    /// One gait cycle is 4096 of distance; the far leg is half of it ahead.
    private static let cycleMask = 4095
    private static let halfCycle = 2048
    private static let stanceEnd = 992
    /// How far ahead of the root a foot lands, and behind it leaves the ground.
    private static let halfStride = stanceEnd / 2
    /// Where the near foot of the reference pose already is.
    private static let startPhase = 400
    private static let blendTicks = 4
    /// Airborne ticks that keep the gait, so walking down steps does not fall.
    private static let graceTicks = 4
    /// The farthest a blending foot moves per tick and axis.
    private static let footStepLimit: Int32 = 288
    private static let impulseDecay = 40
    private static let impulsePerCell = referencePerCell
    private static let impulsePerImpactSpeed = 20
    private static let impulseCap = 220
    private static let maximumRootDip = 320
    private static let rootHeight = 960
    private static let chestAboveRoot: Int32 = 480
    /// A foot no higher than this below the root keeps the leg's minimum span.
    private static let footBelowRoot: Int32 = 288

    public private(set) var state = State.idle
    public private(set) var phase = WitchMotion.startPhase
    public private(set) var facing = RagdollFacing.right
    /// The part of the root dip left over from step-ups and landings.
    public internal(set) var impulseDip = 0
    private var blendRemaining = 0
    private var graceRemaining = 0
    /// Set when the gait starts from rest: the planted near foot needs no blend.
    private var isNearFootFollowing = false
    private var shown = WitchMotion.targets(for: .idle, phase: WitchMotion.startPhase)

    public var isBlending: Bool { blendRemaining > 0 }

    /// How far the root is below its standing height, in the units of the pose.
    public var rootDip: Int { Self.rootDip(baseDip: shown.baseDip, impulseDip: impulseDip) }

    public init() {}

    public mutating func reset() {
        self = WitchMotion()
    }

    public mutating func advance(_ input: WitchMotionInput) {
        precondition(input.landingImpact >= 0, "an impact speed is not negative")
        facing = input.facing ?? facing
        let next = nextState(input)
        if next != state {
            isNearFootFollowing = next == .run && state == .idle && blendRemaining == 0
            if isNearFootFollowing { phase = Self.startPhase }
            blendRemaining = Self.blendTicks
            state = next
        }
        if state == .run && input.groundedAfter {
            phase = (phase + Self.referencePerCell * min(abs(input.dx), 1)) & Self.cycleMask
        }
        impulseDip = min(Self.impulseCap, max(0, impulseDip - Self.impulseDecay)
            + Self.impulsePerCell * input.stepUpCells + Self.impulsePerImpactSpeed * input.landingImpact)
        moveAnchors(toward: Self.targets(for: state, phase: phase))
    }

    /// Writes the driven joints relative to the box origin, facing applied, into
    /// `buffer`, one position per rig joint. The free joints are left alone.
    public func writePose(into buffer: inout [FixedPoint]) {
        Self.writePose(shown, impulseDip: impulseDip, facing: facing, into: &buffer)
    }

    static func targets(for state: State, phase: Int) -> WitchPoseTargets {
        switch state {
        case .idle:
            return WitchPoseTargets(baseDip: 0,
                                    footNear: FixedPoint(x: 96, y: 128), footFar: FixedPoint(x: -96, y: 128),
                                    handNear: FixedPoint(x: 320, y: -192), handFar: FixedPoint(x: -32, y: -520))
        case .run:
            let footNear = ankle(legPhase: phase)
            let footFar = ankle(legPhase: phase + halfCycle)
            // The arms swing against the legs.
            let stride = Int64(footFar.x - footNear.x)
            let handNearX = 256 + IntegerMath.roundedDivide(stride, by: 8)
            let handFarX = -16 - IntegerMath.roundedDivide(stride, by: 3)
            return WitchPoseTargets(baseDip: gaitDip(phase: phase), footNear: footNear, footFar: footFar,
                                    handNear: FixedPoint(x: Int32(handNearX), y: -208),
                                    handFar: FixedPoint(x: Int32(handFarX), y: -400))
        case .rising:
            return WitchPoseTargets(baseDip: 0,
                                    footNear: FixedPoint(x: 176, y: 464), footFar: FixedPoint(x: -208, y: 192),
                                    handNear: FixedPoint(x: 288, y: 0), handFar: FixedPoint(x: -240, y: -400))
        case .falling:
            return WitchPoseTargets(baseDip: 0,
                                    footNear: FixedPoint(x: 224, y: 288), footFar: FixedPoint(x: -240, y: 352),
                                    handNear: FixedPoint(x: 336, y: -96), handFar: FixedPoint(x: -400, y: 64))
        case .levitating:
            return WitchPoseTargets(baseDip: 48,
                                    footNear: FixedPoint(x: 32, y: 224), footFar: FixedPoint(x: -176, y: 304),
                                    handNear: FixedPoint(x: 288, y: -272), handFar: FixedPoint(x: -352, y: -224))
        }
    }

    static func writePose(_ anchors: WitchPoseTargets, impulseDip: Int, facing: RagdollFacing,
                          into buffer: inout [FixedPoint]) {
        precondition(buffer.count == WitchRig.referencePose.count, "one position per joint")
        let dip = rootDip(baseDip: anchors.baseDip, impulseDip: impulseDip)
        let root = FixedPoint(x: 0, y: Int32(rootHeight - dip))
        let chest = root + FixedPoint(x: 0, y: chestAboveRoot)
        var footNear = anchors.footNear
        footNear.y = min(footNear.y, root.y - footBelowRoot)
        var footFar = anchors.footFar
        footFar.y = min(footFar.y, root.y - footBelowRoot)
        let handNear = chest + anchors.handNear
        let handFar = chest + anchors.handFar
        let elbowNear = WitchLimb.armNear.middle(upper: chest, lower: handNear)

        put(root, at: .root, facing: facing, into: &buffer)
        put(chest, at: .chest, facing: facing, into: &buffer)
        put(root + FixedPoint(x: 16, y: 768), at: .head, facing: facing, into: &buffer)
        put(root + FixedPoint(x: 0, y: 928), at: .hatBase, facing: facing, into: &buffer)
        put(root + FixedPoint(x: 272, y: 912), at: .hatFront, facing: facing, into: &buffer)
        put(root + FixedPoint(x: -272, y: 944), at: .hatBack, facing: facing, into: &buffer)
        put(WitchLimb.legNear.middle(upper: root, lower: footNear), at: .kneeNear, facing: facing,
            into: &buffer)
        put(footNear, at: .footNear, facing: facing, into: &buffer)
        put(WitchLimb.legFar.middle(upper: root, lower: footFar), at: .kneeFar, facing: facing,
            into: &buffer)
        put(footFar, at: .footFar, facing: facing, into: &buffer)
        put(elbowNear, at: .elbowNear, facing: facing, into: &buffer)
        put(handNear, at: .handNear, facing: facing, into: &buffer)
        put(WitchLimb.wand.middle(upper: elbowNear, lower: handNear), at: .wandTip, facing: facing,
            into: &buffer)
        put(WitchLimb.armFar.middle(upper: chest, lower: handFar), at: .elbowFar, facing: facing,
            into: &buffer)
        put(handFar, at: .handFar, facing: facing, into: &buffer)
    }

    private mutating func nextState(_ input: WitchMotionInput) -> State {
        if input.groundedAfter {
            graceRemaining = 0
            return input.dx != 0 ? .run : .idle
        }
        if input.groundedBefore { graceRemaining = Self.graceTicks }
        if input.isLevitating || input.verticalDirection > 0 {
            graceRemaining = 0
            return input.isLevitating ? .levitating : .rising
        }
        if graceRemaining > 0 && (state == .idle || state == .run) {
            graceRemaining -= 1
            return state
        }
        return .falling
    }

    /// Moves the shown anchors toward `target`, arriving when the blend ends.
    private mutating func moveAnchors(toward target: WitchPoseTargets) {
        guard blendRemaining > 0 else {
            shown = target
            return
        }
        let ticks = blendRemaining
        // A foot too far to arrive on the last tick holds the blend open.
        let isFootBehind = (!isNearFootFollowing && Self.isBeyondFootStep(shown.footNear, target.footNear))
            || Self.isBeyondFootStep(shown.footFar, target.footFar)
        shown.baseDip = Self.blended(shown.baseDip, toward: target.baseDip, over: ticks)
        shown.footNear = isNearFootFollowing
            ? target.footNear : Self.footStep(shown.footNear, toward: target.footNear, over: ticks)
        shown.footFar = Self.footStep(shown.footFar, toward: target.footFar, over: ticks)
        shown.handNear = Self.blended(shown.handNear, toward: target.handNear, over: ticks)
        shown.handFar = Self.blended(shown.handFar, toward: target.handFar, over: ticks)
        if ticks > 1 || !isFootBehind { blendRemaining -= 1 }
    }

    private static func rootDip(baseDip: Int32, impulseDip: Int) -> Int {
        min(maximumRootDip, Int(baseDip) + impulseDip)
    }

    /// The ankle of a leg in the gait: x relative to the root, y to the box origin.
    private static func ankle(legPhase: Int) -> FixedPoint {
        let cyclePhase = legPhase & cycleMask
        if cyclePhase <= stanceEnd {
            // Planted: it moves back exactly as far as the body moves forward.
            return FixedPoint(x: Int32(halfStride - cyclePhase), y: 128)
        }
        // Swing: a smoothstep forward and a parabola up, over 3104 of distance.
        let swing = Int64(cyclePhase - stanceEnd)
        let forward = IntegerMath.roundedDivide(992 * swing * swing * (9312 - 2 * swing),
                                                by: 29_906_468_864)
        let lift = IntegerMath.roundedDivide(1408 * swing * (3104 - swing), by: 9_634_816)
        return FixedPoint(x: Int32(forward) - Int32(halfStride), y: Int32(128 + lift))
    }

    /// The root dip of the gait, linear between (0, 128), (496, 192), (992, 128),
    /// (1520, 0) and (2048, 128) in each half cycle: lowest halfway through the
    /// stance, highest halfway from its end to the next one.
    private static func gaitDip(phase: Int) -> Int32 {
        let stepPhase = Int64(phase & (halfCycle - 1))
        let midStance = Int64(stanceEnd / 2)
        let toeOff = Int64(stanceEnd)
        let midFlight = Int64((stanceEnd + halfCycle) / 2)
        let dip: Int64
        switch stepPhase {
        case ...midStance:
            dip = 128 + IntegerMath.roundedDivide(64 * stepPhase, by: midStance)
        case ...toeOff:
            dip = 192 - IntegerMath.roundedDivide(64 * (stepPhase - midStance), by: toeOff - midStance)
        case ...midFlight:
            dip = 128 - IntegerMath.roundedDivide(128 * (stepPhase - toeOff), by: midFlight - toeOff)
        default:
            dip = IntegerMath.roundedDivide(128 * (stepPhase - midFlight), by: Int64(halfCycle) - midFlight)
        }
        return Int32(dip)
    }

    private static func blended(_ value: Int32, toward target: Int32, over ticks: Int) -> Int32 {
        value + Int32(IntegerMath.roundedDivide(Int64(target - value), by: Int64(ticks)))
    }

    private static func blended(_ value: FixedPoint, toward target: FixedPoint,
                                over ticks: Int) -> FixedPoint {
        FixedPoint(x: blended(value.x, toward: target.x, over: ticks),
                   y: blended(value.y, toward: target.y, over: ticks))
    }

    private static func footStep(_ value: FixedPoint, toward target: FixedPoint,
                                 over ticks: Int) -> FixedPoint {
        let next = blended(value, toward: target, over: ticks)
        return FixedPoint(x: min(max(next.x, value.x - footStepLimit), value.x + footStepLimit),
                          y: min(max(next.y, value.y - footStepLimit), value.y + footStepLimit))
    }

    private static func isBeyondFootStep(_ value: FixedPoint, _ target: FixedPoint) -> Bool {
        abs(target.x - value.x) > footStepLimit || abs(target.y - value.y) > footStepLimit
    }

    private static func put(_ position: FixedPoint, at joint: WitchRig.Joint, facing: RagdollFacing,
                            into buffer: inout [FixedPoint]) {
        let x = WitchRig.scaled(position.x)
        buffer[joint.rawValue] = FixedPoint(x: facing == .right ? x : -x, y: WitchRig.scaled(position.y))
    }
}
