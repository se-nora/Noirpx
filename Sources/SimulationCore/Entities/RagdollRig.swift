/// The way a ragdoll looks. Bend limits mirror with it.
public enum RagdollFacing: Equatable, Sendable {
    case right, left

    /// +1 for right, -1 for left.
    var sign: Int64 { self == .right ? 1 : -1 }
}

/// The side of the line upper-lower on which a limb's middle joint stays:
/// forward for a knee, backward for an elbow.
public enum RagdollBendDirection: Equatable, Sendable {
    case forward, backward

    /// +1 for forward, -1 for backward.
    var sign: Int64 { self == .forward ? 1 : -1 }
}

/// Simulation constants of one ragdoll rig. `RagdollRig.init` checks the ranges.
public struct RagdollTuning: Equatable, Sendable {
    /// Downward (-y) acceleration in Q8 per tick squared, 0...4096, divisible
    /// by `substeps` squared.
    public var gravity: Int32
    /// Sub-steps per tick, 1...16.
    public var substeps: Int
    /// Most solver passes per sub-step, 1...64.
    public var iterations: Int
    /// Q8 fraction of the speed lost per sub-step, 0...256.
    public var damping: Int32
    /// Horizontal Q8 per tick by which ground slows a joint each tick, 0...4096.
    public var friction: Int32
    /// Highest speed of a free joint in Q8 per tick, `substeps`...4096 (16 cells).
    public var speedCap: Int32

    public init(gravity: Int32 = 64, substeps: Int = 4, iterations: Int = 8,
                damping: Int32 = 1, friction: Int32 = 32, speedCap: Int32 = 4096) {
        self.gravity = gravity
        self.substeps = substeps
        self.iterations = iterations
        self.damping = damping
        self.friction = friction
        self.speedCap = speedCap
    }

    /// Farthest a joint may move per axis, in Q8, and still count as at rest.
    static let restRadius: Int32 = 8

    /// Highest speed, and largest solver correction, of one sub-step in Q8.
    var substepSpeedCap: Int64 { Int64(speedCap) / Int64(substeps) }

    /// The velocity in Q8 per sub-step that follows `velocity` for a free joint:
    /// damped, then accelerated by gravity, then held to the speed cap.
    func nextFreeVelocity(after velocity: RagdollVector) -> RagdollVector {
        let kept = 256 - Int64(damping)
        // Truncating division: any damping removes at least 1, so creep dies.
        let next = RagdollVector(
            x: velocity.x * kept / 256,
            y: velocity.y * kept / 256 - Int64(gravity) / Int64(substeps * substeps))
        return next.clampedLength(to: substepSpeedCap)
    }

    /// Q8 distance a joint falls in one tick from zero velocity.
    var fallInOneTick: Int64 {
        var velocity = RagdollVector(x: 0, y: 0)
        var fall: Int64 = 0
        for _ in 0..<substeps {
            velocity = nextFreeVelocity(after: velocity)
            fall -= velocity.y
        }
        return fall
    }

    /// Checks field ranges first, then the relations between fields.
    func validate() throws {
        guard (0...4096).contains(gravity) else {
            throw RagdollRigError.tuningOutOfRange(field: "gravity")
        }
        guard (1...16).contains(substeps) else {
            throw RagdollRigError.tuningOutOfRange(field: "substeps")
        }
        guard (1...64).contains(iterations) else {
            throw RagdollRigError.tuningOutOfRange(field: "iterations")
        }
        guard (0...256).contains(damping) else {
            throw RagdollRigError.tuningOutOfRange(field: "damping")
        }
        guard (0...4096).contains(friction) else {
            throw RagdollRigError.tuningOutOfRange(field: "friction")
        }
        guard (Int32(substeps)...4096).contains(speedCap) else {
            throw RagdollRigError.speedCapOutOfRange(speedCap)
        }
        guard gravity % Int32(substeps * substeps) == 0 else {
            throw RagdollRigError.gravityNotDivisible(gravity)
        }
        guard gravity == 0 || fallInOneTick > Int64(Self.restRadius) else {
            throw RagdollRigError.gravityTooWeak(gravity)
        }
    }
}

/// Why `RagdollRig.init` refused its data. Integer payloads named `joint`, `rod`
/// and `bendLimit` are indices into the arrays given to the initializer.
public enum RagdollRigError: Error, Equatable, Sendable {
    case noJoints
    case duplicateJointName(String)
    case rodJointMissing(rod: Int, name: String)
    case rodJoinsJointToItself(rod: Int)
    /// The reference pose puts both ends of the rod in the same place.
    case rodHasNoLength(rod: Int)
    case bendLimitJointMissing(bendLimit: Int, name: String)
    case bendLimitRepeatsJoint(bendLimit: Int)
    /// The limit's middle joint is a joint of an earlier limit. Consecutive
    /// limits along one chain, (a, b, c) with (b, c, d), are refused in either
    /// order: correcting one would disturb the other.
    case bendLimitMiddleInEarlierLimit(bendLimit: Int)
    /// The reference pose has the middle joint on the wrong side, or the upper
    /// and lower joints in one place or closer than the minimum span.
    case bendLimitBrokenByReferencePose(bendLimit: Int)
    case invalidInverseMass(joint: Int)
    case invalidGroundRadius(joint: Int)
    case invalidStiffness(rod: Int)
    case invalidMinimumSpan(bendLimit: Int)
    case referencePositionOutOfBounds(joint: Int)
    case speedCapOutOfRange(Int32)
    /// Gravity too weak, or speed cap too low, for a resting body to wake.
    case gravityTooWeak(Int32)
    /// Gravity is not a multiple of `substeps` squared.
    case gravityNotDivisible(Int32)
    case tuningOutOfRange(field: String)
}

/// The immutable, validated description of a ragdoll: joints, rods, bend limits
/// and tuning. Rod lengths are measured from the joints' reference positions.
public struct RagdollRig: Equatable, Sendable {
    public struct JointDefinition: Equatable, Sendable {
        public var name: String
        /// Q8 position in the reference pose, drawn facing right.
        public var referencePosition: FixedPoint
        /// How readily a correction moves this joint, 1...256.
        public var inverseMass: Int
        /// Q8 height the joint keeps above ground, 0...1024.
        public var groundRadius: Int32

        public init(name: String, referencePosition: FixedPoint, inverseMass: Int, groundRadius: Int32) {
            self.name = name
            self.referencePosition = referencePosition
            self.inverseMass = inverseMass
            self.groundRadius = groundRadius
        }
    }

    public struct RodDefinition: Equatable, Sendable {
        public var from: String
        public var to: String
        /// Q8 fraction of a length error corrected per solver pass, 1...256.
        public var stiffness: Int32

        public init(from: String, to: String, stiffness: Int32) {
            self.from = from
            self.to = to
            self.stiffness = stiffness
        }
    }

    /// Keeps `middle` on one side of the line from `upper` to `lower`.
    ///
    /// `middle` must not be a joint of an earlier limit; an earlier limit's
    /// middle may be an end of a later one.
    public struct BendLimitDefinition: Equatable, Sendable {
        public var upper: String
        public var middle: String
        public var lower: String
        public var direction: RagdollBendDirection
        /// Q8 distance below which `upper` and `lower` are pushed apart, so the
        /// line between them keeps a direction. At least 0.
        public var minimumSpan: Int32

        public init(upper: String, middle: String, lower: String,
                    direction: RagdollBendDirection, minimumSpan: Int32) {
            self.upper = upper
            self.middle = middle
            self.lower = lower
            self.direction = direction
            self.minimumSpan = minimumSpan
        }
    }

    struct Joint: Equatable, Sendable {
        let inverseMass: Int64
        let groundRadius: Int32
    }

    struct Rod: Equatable, Sendable {
        let from: Int
        let to: Int
        let restLength: Int64
        let stiffness: Int64
        /// From `from` to `to` in the reference pose: the direction of a rod
        /// that has collapsed to length 0.
        let referenceOffset: RagdollVector
    }

    struct BendLimit: Equatable, Sendable {
        let upper: Int
        let middle: Int
        let lower: Int
        let directionSign: Int64
        let minimumSpan: Int64
        /// From `upper` to `lower` in the reference pose.
        let referenceOffset: RagdollVector
    }

    public let jointNames: [String]
    public let tuning: RagdollTuning
    let joints: [Joint]
    let rods: [Rod]
    let bendLimits: [BendLimit]
    /// Rods of joint `i`: `rodIndices[rodStart[i]..<rodStart[i + 1]]`.
    let rodStart: [Int]
    let rodIndices: [Int]

    public var jointCount: Int { jointNames.count }

    /// Validates the tuning, then joints, rods and bend limits, each in array
    /// order, and throws the first `RagdollRigError` found.
    public init(joints: [JointDefinition], rods: [RodDefinition],
                bendLimits: [BendLimitDefinition], tuning: RagdollTuning) throws {
        try tuning.validate()
        try Self.validate(joints)
        let names = joints.map(\.name)
        let references = joints.map(\.referencePosition)
        let resolvedRods = try rods.indices.map {
            try Self.resolve(rods[$0], at: $0, names: names, references: references)
        }
        var resolvedLimits: [BendLimit] = []
        for index in bendLimits.indices {
            resolvedLimits.append(try Self.resolve(
                bendLimits[index], at: index, earlier: resolvedLimits, names: names, references: references))
        }

        var rodStart = [0]
        var rodIndices: [Int] = []
        for joint in joints.indices {
            for index in resolvedRods.indices
            where resolvedRods[index].from == joint || resolvedRods[index].to == joint {
                rodIndices.append(index)
            }
            rodStart.append(rodIndices.count)
        }

        self.jointNames = names
        self.tuning = tuning
        self.joints = joints.map {
            Joint(inverseMass: Int64($0.inverseMass), groundRadius: $0.groundRadius)
        }
        self.rods = resolvedRods
        self.bendLimits = resolvedLimits
        self.rodStart = rodStart
        self.rodIndices = rodIndices
    }

    public func jointIndex(named name: String) -> Int? {
        jointNames.firstIndex(of: name)
    }

    private static func validate(_ joints: [JointDefinition]) throws {
        guard !joints.isEmpty else { throw RagdollRigError.noJoints }
        for index in joints.indices {
            let joint = joints[index]
            guard !joints[..<index].contains(where: { $0.name == joint.name }) else {
                throw RagdollRigError.duplicateJointName(joint.name)
            }
            guard (1...256).contains(joint.inverseMass) else {
                throw RagdollRigError.invalidInverseMass(joint: index)
            }
            guard (0...1024).contains(joint.groundRadius) else {
                throw RagdollRigError.invalidGroundRadius(joint: index)
            }
            guard RagdollCollision.isInBounds(joint.referencePosition) else {
                throw RagdollRigError.referencePositionOutOfBounds(joint: index)
            }
        }
    }

    private static func resolve(_ rod: RodDefinition, at index: Int, names: [String],
                                references: [FixedPoint]) throws -> Rod {
        guard let from = names.firstIndex(of: rod.from) else {
            throw RagdollRigError.rodJointMissing(rod: index, name: rod.from)
        }
        guard let to = names.firstIndex(of: rod.to) else {
            throw RagdollRigError.rodJointMissing(rod: index, name: rod.to)
        }
        guard from != to else { throw RagdollRigError.rodJoinsJointToItself(rod: index) }
        guard (1...256).contains(rod.stiffness) else {
            throw RagdollRigError.invalidStiffness(rod: index)
        }
        let offset = RagdollVector(from: references[from], to: references[to])
        guard offset.length > 0 else { throw RagdollRigError.rodHasNoLength(rod: index) }
        return Rod(from: from, to: to, restLength: offset.length, stiffness: Int64(rod.stiffness),
                   referenceOffset: offset)
    }

    private static func resolve(_ limit: BendLimitDefinition, at index: Int, earlier: [BendLimit],
                                names: [String], references: [FixedPoint]) throws -> BendLimit {
        guard let upper = names.firstIndex(of: limit.upper) else {
            throw RagdollRigError.bendLimitJointMissing(bendLimit: index, name: limit.upper)
        }
        guard let middle = names.firstIndex(of: limit.middle) else {
            throw RagdollRigError.bendLimitJointMissing(bendLimit: index, name: limit.middle)
        }
        guard let lower = names.firstIndex(of: limit.lower) else {
            throw RagdollRigError.bendLimitJointMissing(bendLimit: index, name: limit.lower)
        }
        guard upper != middle, middle != lower, upper != lower else {
            throw RagdollRigError.bendLimitRepeatsJoint(bendLimit: index)
        }
        guard !earlier.contains(where: { [$0.upper, $0.middle, $0.lower].contains(middle) }) else {
            throw RagdollRigError.bendLimitMiddleInEarlierLimit(bendLimit: index)
        }
        guard limit.minimumSpan >= 0 else {
            throw RagdollRigError.invalidMinimumSpan(bendLimit: index)
        }
        let span = RagdollVector(from: references[upper], to: references[lower])
        let bend = RagdollVector(from: references[upper], to: references[middle])
        guard span.length > 0, span.length >= Int64(limit.minimumSpan),
              span.cross(bend) * limit.direction.sign >= 0 else {
            throw RagdollRigError.bendLimitBrokenByReferencePose(bendLimit: index)
        }
        return BendLimit(upper: upper, middle: middle, lower: lower, directionSign: limit.direction.sign,
                         minimumSpan: Int64(limit.minimumSpan), referenceOffset: span)
    }
}

/// A Q8 displacement or velocity in Int64, wide enough for the products of
/// in-bounds distances.
struct RagdollVector: Equatable, Sendable {
    var x: Int64
    var y: Int64

    init(x: Int64, y: Int64) {
        self.x = x
        self.y = y
    }

    init(from start: FixedPoint, to end: FixedPoint) {
        x = Int64(end.x) - Int64(start.x)
        y = Int64(end.y) - Int64(start.y)
    }

    private var lengthSquared: Int64 { x * x + y * y }

    /// Floor of the length.
    var length: Int64 { Int64(isqrt(UInt64(lengthSquared))) }

    /// Positive when `other` points to the left of this vector (y up).
    func cross(_ other: RagdollVector) -> Int64 { x * other.y - y * other.x }

    /// This vector shortened to at most `cap`, keeping its direction.
    func clampedLength(to cap: Int64) -> RagdollVector {
        guard lengthSquared > cap * cap else { return self }
        let divisor = length + 1
        return RagdollVector(x: x * cap / divisor, y: y * cap / divisor)
    }

    /// This vector times `numerator / denominator`, each component rounded.
    func scaled(by numerator: Int64, over denominator: Int64) -> RagdollVector {
        RagdollVector(x: roundedDivide(x * numerator, by: denominator),
                      y: roundedDivide(y * numerator, by: denominator))
    }
}

/// `dividend / divisor` rounded to nearest, halves away from zero, so negating
/// the dividend negates the result. `divisor` must be positive.
func roundedDivide(_ dividend: Int64, by divisor: Int64) -> Int64 {
    let half = divisor / 2
    return dividend >= 0 ? (dividend + half) / divisor : -((half - dividend) / divisor)
}
