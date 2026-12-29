/// The skeleton of one creature kind: its joints as a tree, the ragdoll rig made
/// from them, and what a cut at each joint takes off and costs.
///
/// Positions are Q8 with y up, relative to the box origin (the bottom centre of
/// the collision box), and face right. Near and far mean the viewer's side, so a
/// joint keeps its name when the creature turns.
public struct CreatureAnatomy: Sendable {
    /// A Q8 rectangle relative to the box origin, facing right.
    public struct Region: Equatable, Sendable {
        public let minX: Int32
        public let minY: Int32
        public let maxX: Int32
        public let maxY: Int32
    }

    /// A joint together with the segment that joins it to its parent. The root
    /// has no segment, only its own round mass.
    public struct Joint: Equatable, Sendable {
        public let name: String
        /// Lower than this joint's own index; nil for the root alone.
        public let parent: Int?
        public let role: CreaturePartRole
        public let referencePosition: FixedPoint
        /// Q8 radius of the flesh around the joint.
        public let radius: Int32
        /// Q8 half thickness of the segment, which is what a cut goes through.
        public let segmentRadius: Int32
        /// Whether the segment is at least half a cell thick.
        public let isThick: Bool
        /// Whether an attack ends once every such joint is gone.
        public let isWorkingEnd: Bool
        /// The part of the collision box in which a hit on a standing creature
        /// strikes this joint. Regions overlap.
        public let region: Region
        /// Corpse and bone cells that this segment leaves.
        public let bodyCells: Int
    }

    public let plan: CreatureBodyPlan
    public let strength: CreatureStrength
    /// The root first and every parent before its children. The indices are those
    /// of the rig, of poses and of `RagdollBody.positions`.
    public let joints: [Joint]
    /// One rigid rod per joint except the root, from its parent.
    public let rig: RagdollRig
    public let referencePose: [FixedPoint]

    /// What `CreatureMotion` needs to pose this kind, in joint order.
    let poseRules: [CreaturePoseRule]
    let manner: CreatureManner

    /// The anatomy of `kind`, built once.
    public static func anatomy(for kind: Creature.Kind) -> CreatureAnatomy {
        guard let anatomy = all[kind] else { preconditionFailure("no anatomy for \(kind)") }
        return anatomy
    }

    private static let all = Dictionary(uniqueKeysWithValues: Creature.Kind.allCases.map { kind in
        (kind, CreatureAnatomyBuilder.anatomy(figure: CreatureFigure.figure(for: kind),
                                              species: species(for: kind)))
    })

    /// The joints that a cut at `joint` takes off: itself and everything beyond
    /// it, in joint order.
    public func jointsBeyondCut(at joint: Int) -> [Int] {
        precondition(joints.indices.contains(joint), "no joint \(joint)")
        var isBeyond = [Bool](repeating: false, count: joints.count)
        isBeyond[joint] = true
        for index in joints.indices where index > joint {
            if let parent = joints[index].parent, isBeyond[parent] { isBeyond[index] = true }
        }
        return joints.indices.filter { isBeyond[$0] }
    }

    /// Whether a living creature can lose `joint`. The root has no segment to
    /// cut, and parting the neck or the spine kills.
    public func canBeCutAlive(_ joint: Int) -> Bool {
        precondition(joints.indices.contains(joint), "no joint \(joint)")
        return joint != 0 && !joints[joint].role.isVital
    }

    /// Basic shots that part the segment of `joint` from its parent.
    public func basicShotsToPart(_ joint: Int) -> Int {
        precondition(joints.indices.contains(joint), "no joint \(joint)")
        precondition(joint != 0, "the root has no segment to part")
        return strength.basicShots(isThick: joints[joint].isThick)
    }

    /// The bottom centre, in world Q8, of the collision box of a creature of
    /// `kind` whose lower left cell is `position`. A worm's box is its head cell.
    public static func boxOrigin(of kind: Creature.Kind, at position: CellPosition) -> FixedPoint {
        anatomy(for: kind).boxOrigin(at: position)
    }

    func boxOrigin(at position: CellPosition) -> FixedPoint {
        FixedPoint(x: Int32(256 * position.x) + manner.boxWidth / 2, y: Int32(256 * position.y))
    }
}
