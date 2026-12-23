/// The immutable, validated description of a ragdoll: joints, rods, bend limits
/// and tuning. Rod lengths are measured from the joints' reference positions.
public struct RagdollRig: Equatable, Sendable {
    public struct JointDefinition: Equatable, Sendable {
        public var name: String
        /// Q8 position in the reference pose, drawn facing right.
        public var referencePosition: FixedPoint
        /// How readily a correction moves this joint, 1...256.
        public var inverseMass: Int
        /// Q8 height above ground at which a falling joint stops, and to which one
        /// that holds still lower down is raised, 0...1024.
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
