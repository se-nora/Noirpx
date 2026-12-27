/// The witch's body in a run: her ragdoll, posed by `WitchMotion` and stepped
/// once per character tick.
///
/// Cosmetic: it only reads the character, and nothing here changes a tick
/// result, a digest or a save. It never throws; an error places the body anew
/// and is kept in `lastError`.
public struct WitchBody: Equatable, Sendable {
    /// The farthest one tick moves a character: a walk and a liquid push across,
    /// a step up, a jump and a liquid push along y.
    private static let maximumCellsAcross = 1 + 1
    private static let maximumCellsVertical = FixtureCharacter.maximumStepHeight + 3 + 1

    private var body: RagdollBody
    private var motion = WitchMotion()
    /// Reused every tick, so posing allocates nothing.
    private var pose: [FixedPoint]
    /// Where the character was when the body last followed it.
    private var followedPosition: CellPosition

    /// Raised every time the body is placed anew instead of moved. Only whether
    /// two counts differ means anything.
    public private(set) var discontinuityCount: UInt64 = 0
    /// The last error of the ragdoll, kept until the next one.
    public private(set) var lastError: RagdollBodyError?
    /// Her hat: on her head, or off and on its own. Her hat joints follow her
    /// pose either way.
    public private(set) var hat = DetachedPiece(.hat)
    public var isHatWorn: Bool { !hat.isFree }
    public internal(set) var isWandHeld = true
    /// Test-only: thrown and cleared by the next `advance`.
    var errorForTesting: RagdollBodyError?

    /// World positions in Q8, in `WitchRig.Joint` order.
    public var positions: [FixedPoint] { body.positions }
    public var facing: RagdollFacing { body.facing }

    /// A body in the idle pose, facing right, for a character at `position`.
    public init(at position: CellPosition) {
        // Element by element: a shared buffer would be copied by the first write.
        pose = WitchRig.referencePose.map { $0 }
        followedPosition = position
        do {
            body = try RagdollBody(rig: WitchRig.rig, pose: pose, facing: .right)
        } catch {
            preconditionFailure("the witch's reference pose is invalid: \(error)")
        }
        place(at: position)
    }

    /// Puts the body in the idle pose, facing right and without velocity, for a
    /// character at `position`, and raises `discontinuityCount`. Where the pose
    /// does not fit in `Simulation.coordinateBounds` the joints stay where they are.
    /// A hat that is off returns.
    public mutating func place(at position: CellPosition) {
        placeBody(at: position)
        hat.reattach()
    }

    /// `place(at:)` without the hat: a body that lost its character for a tick is
    /// no reason for a hat on the ground to return.
    private mutating func placeBody(at position: CellPosition) {
        followedPosition = position
        discontinuityCount &+= 1
        motion.reset()
        var index = 0
        while index < pose.count {
            pose[index] = WitchRig.referencePose[index]
            index += 1
        }
        motion.writePose(into: &pose)
        do {
            let origin = try Self.boxOrigin(at: position)
            index = 0
            while index < pose.count {
                pose[index] = pose[index] + origin
                index += 1
            }
            try body.place(pose, facing: motion.facing)
        } catch {
            record(error)
        }
    }

    /// Follows one `FixtureCharacter.advance` from `before` to `after`, which was
    /// given `horizontal`. A character that is not where the body last saw it, or
    /// moved farther than one tick can, gets the body placed anew. `isBlocked` is
    /// `RagdollBody.step`'s.
    public mutating func advance(before: FixtureCharacter, after: FixtureCharacter, horizontal: Int,
                                 isBlocked: (CellPosition) -> Bool) {
        guard before.position == followedPosition,
              abs(after.position.x - before.position.x) <= Self.maximumCellsAcross,
              abs(after.position.y - before.position.y) <= Self.maximumCellsVertical else {
            placeBody(at: after.position)
            return
        }
        do {
            try follow(WitchMotionInput(before: before, after: after, horizontal: horizontal),
                       to: after.position, isBlocked: isBlocked)
        } catch {
            record(error)
            placeBody(at: after.position)
        }
    }

    /// Steps the hat after `advance`, for a character at `position`, and lets the
    /// first of the tick's `blasts` that reaches her body blow it off. A hat that
    /// returned in this tick can come off again in it.
    mutating func advanceHat(at position: CellPosition, blasts: [ExplosionDamageEvent],
                             sample: (CellPosition) -> DetachedPieceCell) {
        hat.advance(box: position, sample: sample)
        guard isHatWorn else { return }
        var index = 0
        while index < blasts.count {
            let blast = blasts[index]
            if CreatureTick.blastReachesBody(center: blast.center, radius: blast.radius,
                                             characterPosition: position) {
                hat.detach(from: body.positions, facing: body.facing, box: position, awayFrom: blast.center,
                           sample: sample)
                return
            }
            index += 1
        }
    }

    /// Puts a hat that is off back on her head.
    mutating func returnHat() {
        hat.reattach()
    }

    /// Test-only: the hat comes off as by a blast at `center`, in open space.
    @discardableResult
    mutating func forceHatOffForTesting(at position: CellPosition, awayFrom center: CellPosition) -> Bool {
        hat.detach(from: body.positions, facing: body.facing, box: position, awayFrom: center,
                   sample: { _ in .open })
    }

    /// Continues the count of the body this one replaces, whose last count was
    /// `count`: the first count here is one it never had.
    mutating func continueCounting(after count: UInt64) {
        discontinuityCount = count &+ 1
    }

    private mutating func follow(_ input: WitchMotionInput, to position: CellPosition,
                                 isBlocked: (CellPosition) -> Bool) throws {
        if let error = errorForTesting {
            errorForTesting = nil
            throw error
        }
        let origin = try Self.boxOrigin(at: position)
        motion.advance(input)
        if motion.facing != body.facing {
            WitchRig.writePose(body.positions, from: body.facing, to: motion.facing, into: &pose)
            try body.place(pose, facing: motion.facing)
        }
        motion.writePose(into: &pose)
        var index = 0
        while index < WitchRig.drivenJoints.count {
            let joint = WitchRig.drivenJoints[index].rawValue
            try body.drive(joint: joint, to: pose[joint] + origin)
            index += 1
        }
        body.step(isBlocked: isBlocked)
        followedPosition = position
    }

    /// The ragdoll throws nothing but `RagdollBodyError`.
    private mutating func record(_ error: any Error) {
        lastError = error as? RagdollBodyError
    }

    /// `WitchRig.boxOrigin`, which traps far outside the world, for a cell in it.
    private static func boxOrigin(at position: CellPosition) throws -> FixedPoint {
        guard RagdollCollision.isInBounds(x: position.x, y: position.y) else {
            throw RagdollBodyError.positionOutOfBounds(joint: WitchRig.Joint.root.rawValue)
        }
        return WitchRig.boxOrigin(at: position)
    }
}
