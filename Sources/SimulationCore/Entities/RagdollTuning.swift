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
