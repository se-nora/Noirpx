@testable import SimulationCore

/// The geometry every witch pose must satisfy, whatever produced it.
enum WitchPoseGeometry {
    static let drivenIndices = WitchRig.drivenJoints.map(\.rawValue)

    private static let drivenRods = WitchRig.rig.rods.filter {
        drivenIndices.contains($0.from) && drivenIndices.contains($0.to)
    }
    private static let bendLimits = WitchRig.rig.bendLimits
    private static let ankles = [WitchRig.Joint.footNear.rawValue, WitchRig.Joint.footFar.rawValue]

    /// The first thing wrong with `pose`, relative to the box origin, or nil.
    /// `rootDip` is in the units of the pose tables.
    static func violation(pose: [FixedPoint], facing: RagdollFacing, rootDip: Int) -> String? {
        if !(0...320).contains(rootDip) { return "root dip \(rootDip)" }
        for index in drivenIndices {
            let position = pose[index]
            if position.x < -896 || position.x > 896 || position.y < 0 || position.y > 4096 {
                return "\(name(index)) outside the box at (\(position.x),\(position.y))"
            }
        }
        for ankle in ankles {
            let span = squared(pose[WitchRig.Joint.root.rawValue], pose[ankle])
            if span < 455 * 455 || span > 1591 * 1591 {
                return "root to \(name(ankle)) squared \(span)"
            }
        }
        for rod in drivenRods {
            let length = squared(pose[rod.from], pose[rod.to])
            // Each joint is rounded in the units of the tables and again when scaled.
            let shortest = rod.restLength - 4
            let longest = rod.restLength + 4
            if length < shortest * shortest || length > longest * longest {
                return "rod \(name(rod.from))-\(name(rod.to)) squared \(length), rest \(rod.restLength)"
            }
        }
        for limit in bendLimits {
            let line = RagdollVector(from: pose[limit.upper], to: pose[limit.lower])
            let middle = RagdollVector(from: pose[limit.upper], to: pose[limit.middle])
            if line.cross(middle) * limit.directionSign * facing.sign < 0 {
                return "\(name(limit.middle)) bent the wrong way"
            }
        }
        return nil
    }

    private static func squared(_ from: FixedPoint, _ to: FixedPoint) -> Int64 {
        let offset = RagdollVector(from: from, to: to)
        return offset.x * offset.x + offset.y * offset.y
    }

    private static func name(_ index: Int) -> String {
        WitchRig.rig.jointNames[index]
    }
}
