@testable import GamePresentation
@testable import SimulationCore

/// A real character and her `WitchBody` on a level floor whose top is y 0, as a
/// run steps them.
struct WitchWalk {
    /// Her joints at one moment, to draw.
    struct Figure {
        let name: String
        let facing: RagdollFacing
        let joints: [FixedPoint]
        let position: CellPosition
        let isOnFloor: Bool
    }

    /// The pose asked for was not reached in the time given.
    struct PoseNotReached: Error {
        let name: String
    }

    private(set) var character = FixtureCharacter(position: CellPosition(x: 0, y: 0))
    private(set) var body = WitchBody(at: CellPosition(x: 0, y: 0))
    /// The same motion as the one inside `body`, for its state and phase.
    private(set) var motion = WitchMotion()
    private let world: SimulationSnapshot

    init() throws {
        var simulation = Simulation(seed: 42)
        for x in -64...64 {
            try simulation.enqueue(.init(tick: 1, position: CellPosition(x: x, y: -1), material: .solid))
        }
        try simulation.advance(activeChunks: ChunkRegion(x: 100...100, y: 100...100))
        world = simulation.snapshot
    }

    /// Standing still after a short walk toward `facing`.
    static func standing(_ facing: RagdollFacing) throws -> WitchWalk {
        var walk = try WitchWalk()
        for _ in 0..<8 { try walk.tick(horizontal: facing == .right ? 1 : -1) }
        for _ in 0..<60 { try walk.tick() }
        return walk
    }

    mutating func tick(horizontal: Int = 0, jump: Bool = false, heldJump: Bool = false) throws {
        let before = character
        try character.advance(snapshot: world, horizontal: horizontal, jump: jump, heldJump: heldJump)
        motion.advance(WitchMotionInput(before: before, after: character, horizontal: horizontal))
        body.advance(before: before, after: character, horizontal: horizontal, isBlocked: Self.isFloor)
    }

    func figure(_ name: String) -> Figure {
        Figure(name: name, facing: body.facing, joints: body.positions, position: character.position,
               isOnFloor: character.grounded)
    }

    /// The sixteen poses of a run's cycle, in order, after one whole cycle.
    static func runCycle(_ facing: RagdollFacing) throws -> [(phase: Int, figure: Figure)] {
        var walk = try standing(facing)
        return try (1...32).compactMap { tick in
            try walk.tick(horizontal: facing == .right ? 1 : -1)
            return tick > 16 ? (walk.motion.phase, walk.figure("run \(walk.motion.phase)")) : nil
        }
    }

    /// In the air in `state`, past the blend into it.
    static func airborne(_ state: WitchMotion.State, facing: RagdollFacing) throws -> Figure {
        var walk = try standing(facing)
        try walk.tick(jump: true)
        // A jump leaves the ground again long before this many ticks.
        for _ in 0..<120 where walk.motion.state != state || walk.motion.isBlending {
            try walk.tick(heldJump: state == .levitating)
        }
        guard walk.motion.state == state, !walk.motion.isBlending else { throw PoseNotReached(name: "\(state)") }
        return walk.figure("\(state)")
    }

    /// The ragdoll at rest after it was let go from standing with a push backward.
    static func lying(_ facing: RagdollFacing) throws -> Figure {
        let walk = try standing(facing)
        var ragdoll = try RagdollBody(rig: WitchRig.rig, pose: walk.body.positions, facing: facing)
        for joint in WitchRig.drivenJoints {
            try ragdoll.drive(joint: joint.rawValue, to: ragdoll.positions[joint.rawValue])
        }
        let root = ragdoll.positions[WitchRig.Joint.root.rawValue]
        try ragdoll.release(from: CellPosition(x: Int(root.x >> 8), y: Int(root.y >> 8)),
                            impulse: FixedPoint(x: facing == .right ? -768 : 768, y: 768), isBlocked: isFloor)
        for _ in 0..<600 where !ragdoll.isResting { ragdoll.step(isBlocked: isFloor) }
        guard ragdoll.isResting else { throw PoseNotReached(name: "lying") }
        return Figure(name: "lying", facing: facing, joints: ragdoll.positions,
                      position: walk.character.position, isOnFloor: true)
    }

    private static func isFloor(_ cell: CellPosition) -> Bool { cell.y < 0 }
}

extension WitchRasterizerFixtures.Picture {
    /// The first row below world height `y`, in cells.
    func firstRow(below y: Int) -> Int { WitchRasterizer.height - 4 * (y - origin.y) }
}
