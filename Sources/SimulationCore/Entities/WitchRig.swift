/// The witch's ragdoll: joints, rig data, reference pose and coordinates.
///
/// Positions are Q8 with y up. The reference pose is relative to the box origin,
/// the bottom centre of the character box, and faces right. The tables here and
/// in `WitchMotion` are written for a figure 9 cells tall; `scaled` brings them
/// to the height of the box. Near and far mean the
/// viewer's side, so a joint keeps its name when she turns.
public enum WitchRig {
    /// Raw value = index in the rig, in poses and in `RagdollBody.positions`.
    public enum Joint: Int, CaseIterable, Sendable {
        case root, chest, head, hatBase, hatFront, hatBack, hatTip
        case kneeNear, footNear, kneeFar, footFar
        case elbowNear, handNear, wandTip, elbowFar, handFar
        case hairTip, hemFront, hemBack
    }

    private struct JointRow: Sendable {
        let joint: Joint
        let x: Int32
        let y: Int32
        let isDriven: Bool
        let groundRadius: Int32
    }

    /// Lower than `freeInverseMass`: the free joints are the lighter ones.
    private static let drivenInverseMass = 1
    private static let freeInverseMass = 4
    private static let rigidStiffness: Int32 = 256
    private static let softStiffness: Int32 = 8
    /// The tip of a hat that is off her head: it yields, so the hat can lie still.
    private static let detachedTipStiffness: Int32 = 64

    /// Cells of height the joint table and the pose tables are written for.
    static let referenceHeight = 9

    /// A length of the tables in Q8 of the world.
    public static func scaled(_ reference: Int32) -> Int32 {
        Int32(IntegerMath.roundedDivide(Int64(reference) * Int64(FixtureCharacter.height),
                                        by: Int64(referenceHeight)))
    }

    /// In joint order, in units of `referenceHeight`.
    private static let rows: [JointRow] = [
        JointRow(joint: .root, x: 0, y: 960, isDriven: true, groundRadius: 208),
        JointRow(joint: .chest, x: 0, y: 1440, isDriven: true, groundRadius: 184),
        JointRow(joint: .head, x: 16, y: 1728, isDriven: true, groundRadius: 216),
        JointRow(joint: .hatBase, x: 0, y: 1888, isDriven: true, groundRadius: 112),
        JointRow(joint: .hatFront, x: 272, y: 1872, isDriven: true, groundRadius: 48),
        JointRow(joint: .hatBack, x: -272, y: 1904, isDriven: true, groundRadius: 48),
        JointRow(joint: .hatTip, x: -96, y: 2256, isDriven: false, groundRadius: 48),
        JointRow(joint: .kneeNear, x: 206, y: 562, isDriven: true, groundRadius: 88),
        JointRow(joint: .footNear, x: 96, y: 128, isDriven: true, groundRadius: 128),
        JointRow(joint: .kneeFar, x: 111, y: 525, isDriven: true, groundRadius: 88),
        JointRow(joint: .footFar, x: -96, y: 128, isDriven: true, groundRadius: 128),
        JointRow(joint: .elbowNear, x: 80, y: 1160, isDriven: true, groundRadius: 80),
        JointRow(joint: .handNear, x: 320, y: 1248, isDriven: true, groundRadius: 80),
        JointRow(joint: .wandTip, x: 400, y: 1531, isDriven: true, groundRadius: 48),
        JointRow(joint: .elbowFar, x: -96, y: 1168, isDriven: true, groundRadius: 80),
        JointRow(joint: .handFar, x: -32, y: 920, isDriven: true, groundRadius: 80),
        JointRow(joint: .hairTip, x: -224, y: 1424, isDriven: false, groundRadius: 80),
        JointRow(joint: .hemFront, x: 224, y: 512, isDriven: false, groundRadius: 48),
        JointRow(joint: .hemBack, x: -256, y: 512, isDriven: false, groundRadius: 48),
    ]

    public static let rig: RagdollRig = {
        do {
            return try RagdollRig(
                joints: rows.map { row in
                    RagdollRig.JointDefinition(
                        name: name(row.joint), referencePosition: referencePose[row.joint.rawValue],
                        inverseMass: row.isDriven ? drivenInverseMass : freeInverseMass,
                        groundRadius: scaled(row.groundRadius))
                },
                // The soft rods come first, so the rigid rods correct after them
                // in every solver pass.
                rods: [
                    soft(.hatFront, .hatTip),
                    soft(.hatBack, .hatTip),
                    soft(.chest, .hairTip),
                    soft(.hemFront, .hemBack),
                    rigid(.root, .chest),
                    rigid(.chest, .head),
                    rigid(.head, .hatBase),
                    rigid(.head, .hatFront),
                    rigid(.hatBase, .hatFront),
                    rigid(.head, .hatBack),
                    rigid(.hatBase, .hatBack),
                    rigid(.hatFront, .hatBack),
                    rigid(.hatBase, .hatTip),
                    rigid(.root, .kneeNear),
                    rigid(.kneeNear, .footNear),
                    rigid(.root, .kneeFar),
                    rigid(.kneeFar, .footFar),
                    rigid(.chest, .elbowNear),
                    rigid(.elbowNear, .handNear),
                    rigid(.handNear, .wandTip),
                    rigid(.elbowNear, .wandTip),
                    rigid(.chest, .elbowFar),
                    rigid(.elbowFar, .handFar),
                    rigid(.head, .hairTip),
                    rigid(.root, .hemFront),
                    rigid(.root, .hemBack),
                ],
                bendLimits: [
                    bendLimit(.root, .kneeNear, .footNear, .forward, minimumSpan: 256),
                    bendLimit(.root, .kneeFar, .footFar, .forward, minimumSpan: 256),
                    bendLimit(.chest, .elbowNear, .handNear, .backward, minimumSpan: 128),
                    bendLimit(.chest, .elbowFar, .handFar, .backward, minimumSpan: 128),
                ],
                tuning: RagdollTuning(
                    gravity: 64, substeps: 4, iterations: 8, damping: 4, friction: 32, speedCap: 4096))
        } catch {
            preconditionFailure("WitchRig data is invalid: \(error)")
        }
    }()

    /// Q8, relative to the box origin, facing right, in joint order.
    public static let referencePose: [FixedPoint] = rows.map {
        FixedPoint(x: scaled($0.x), y: scaled($0.y))
    }

    /// Joints that follow a pose while she lives, in joint order. The others are free.
    public static let drivenJoints: [Joint] = rows.filter(\.isDriven).map(\.joint)

    /// The joints of the hat, in the joint order of `hatRig`.
    public static let hatJoints: [Joint] = [.hatBase, .hatFront, .hatBack, .hatTip]

    /// The hat on its own, off her head: her joints and tuning, with a rod between
    /// every two joints. The brim is rigid and the tip yields.
    static let hatRig: RagdollRig = {
        do {
            return try RagdollRig(
                joints: hatJoints.map { joint in
                    RagdollRig.JointDefinition(
                        name: name(joint), referencePosition: referencePose[joint.rawValue],
                        inverseMass: Int(rig.joints[joint.rawValue].inverseMass),
                        groundRadius: rig.joints[joint.rawValue].groundRadius)
                },
                rods: [
                    detachedTip(.hatBase, .hatTip),
                    detachedTip(.hatFront, .hatTip),
                    detachedTip(.hatBack, .hatTip),
                    rigid(.hatBase, .hatFront),
                    rigid(.hatBase, .hatBack),
                    rigid(.hatFront, .hatBack),
                ],
                bendLimits: [], tuning: rig.tuning)
        } catch {
            preconditionFailure("WitchRig's hat data is invalid: \(error)")
        }
    }()

    /// The box origin of a character at `position`, the lower left cell of its box.
    public static func boxOrigin(at position: CellPosition) -> FixedPoint {
        FixedPoint(x: Int32(256 * position.x + 128 * FixtureCharacter.width), y: Int32(256 * position.y))
    }

    /// Writes `pose`, drawn facing `drawnFacing`, into `buffer` as it looks facing
    /// `facing`: a turn mirrors x about the pose's own root. Both arrays hold one
    /// position per joint.
    public static func writePose(_ pose: [FixedPoint], from drawnFacing: RagdollFacing,
                                 to facing: RagdollFacing, into buffer: inout [FixedPoint]) {
        precondition(pose.count == referencePose.count && buffer.count == referencePose.count)
        let isMirrored = drawnFacing != facing
        let doubledRootX = 2 &* pose[Joint.root.rawValue].x
        var index = 0
        while index < pose.count {
            var position = pose[index]
            if isMirrored { position.x = doubledRootX &- position.x }
            buffer[index] = position
            index += 1
        }
    }

    /// Writes the rig-relative `pose` into `buffer` in world coordinates. It does
    /// not mirror: apply the facing with `writePose` first. Both arrays hold one
    /// position per joint.
    public static func writeWorldPose(_ pose: [FixedPoint], boxOrigin: FixedPoint,
                                      into buffer: inout [FixedPoint]) {
        precondition(pose.count == referencePose.count && buffer.count == referencePose.count)
        var index = 0
        while index < pose.count {
            buffer[index] = pose[index] + boxOrigin
            index += 1
        }
    }

    private static func name(_ joint: Joint) -> String {
        String(describing: joint)
    }

    private static func rigid(_ from: Joint, _ to: Joint) -> RagdollRig.RodDefinition {
        RagdollRig.RodDefinition(from: name(from), to: name(to), stiffness: rigidStiffness)
    }

    private static func soft(_ from: Joint, _ to: Joint) -> RagdollRig.RodDefinition {
        RagdollRig.RodDefinition(from: name(from), to: name(to), stiffness: softStiffness)
    }

    private static func detachedTip(_ from: Joint, _ to: Joint) -> RagdollRig.RodDefinition {
        RagdollRig.RodDefinition(from: name(from), to: name(to), stiffness: detachedTipStiffness)
    }

    private static func bendLimit(_ upper: Joint, _ middle: Joint, _ lower: Joint,
                                  _ direction: RagdollBendDirection,
                                  minimumSpan: Int32) -> RagdollRig.BendLimitDefinition {
        RagdollRig.BendLimitDefinition(upper: name(upper), middle: name(middle), lower: name(lower),
                                       direction: direction, minimumSpan: scaled(minimumSpan))
    }
}
