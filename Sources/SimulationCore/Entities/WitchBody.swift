/// The witch's body in a run: her ragdoll, posed by `WitchMotion` and stepped
/// once per character tick, and released from the pose to collapse when she dies.
///
/// Cosmetic: it reads the character, the tick's blasts and the liquid flow, and
/// nothing here changes a tick result, a digest or a save. It never throws; an
/// error places the body anew and is kept in `lastError`.
public struct WitchBody: Equatable, Sendable {
    /// The farthest one tick moves a character: a walk and a liquid push across,
    /// a step up, a jump and a liquid push along y.
    private static let maximumCellsAcross = 1 + 1
    private static let maximumCellsVertical = FixtureCharacter.maximumStepHeight + 3 + 1
    /// The most steps a collapse takes.
    public static let maximumCollapseSteps = 180
    /// Q8 per tick and cell of height, backwards: topples a body that dies
    /// standing still.
    static let collapseTipPerCell: Int32 = 24
    /// A blast pushes a free joint out to this many times its radius.
    static let blastReachPerRadius: Int64 = 2
    /// The most one blast adds to a free joint's velocity, Q8 per tick.
    static let blastPush: Int64 = 512
    /// A current adds this fraction of its flow to a free joint's velocity each
    /// tick, as it does for the character.
    static let currentDragDivisor: Int64 = 4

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
    /// Steps of the collapse so far, 0 until the first one.
    public private(set) var collapseSteps = 0
    /// Whether the collapse is over: nothing moves until the body is placed anew.
    public private(set) var isCollapseFinished = false
    /// Test-only: thrown and cleared by the next `advance`.
    var errorForTesting: RagdollBodyError?
    /// Test-only: false leaves blasts and currents out.
    var respondsToWorld = true

    /// World positions in Q8, in `WitchRig.Joint` order.
    public var positions: [FixedPoint] { body.positions }
    public var facing: RagdollFacing { body.facing }
    /// Whether the body holds a pose the collapse can release. A body that was
    /// only placed holds none.
    var hasPoseToRelease: Bool { body.hasDrivenJoint }
    var isBuried: Bool { body.isBuried }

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
        collapseSteps = 0
        isCollapseFinished = false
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

    /// Pushes her loose joints with the tick's `blasts` and the liquid `flow` at
    /// each, after the tick's `advance` and `advanceHat`, so they move from the
    /// next step on. Changes velocities only, and nothing of a body that was only
    /// placed, whose joints are all free.
    mutating func respond(toBlasts blasts: [ExplosionDamageEvent], flow: (CellPosition) -> FlowVelocity) {
        guard hasPoseToRelease else { return }
        push(blasts: blasts, flow: flow)
    }

    /// The push of one blast on a joint, Q8 per tick: away from the middle of the
    /// blast's centre cell, `blastPush` within its radius and fading to nothing at
    /// `blastReachPerRadius` radii, straight up from that middle itself. Zero out
    /// of reach and for a radius of 0 or less.
    static func blastPushVelocity(at joint: FixedPoint, from blast: ExplosionDamageEvent) -> RagdollVector {
        let none = RagdollVector(x: 0, y: 0)
        guard blast.radius > 0 else { return none }
        let offset = RagdollVector(x: Int64(joint.x) - (Int64(blast.center.x) * 256 + 128),
                                   y: Int64(joint.y) - (Int64(blast.center.y) * 256 + 128))
        let reach = blastReachPerRadius * Int64(blast.radius) * 256
        // Before any square, which keeps it within Int64.
        guard abs(offset.x) < reach, abs(offset.y) < reach else { return none }
        let distance = offset.length
        guard distance < reach else { return none }
        let push = min(blastPush, 2 * blastPush * (reach - distance) / reach)
        guard distance > 0 else { return RagdollVector(x: 0, y: push) }
        return offset.scaled(by: push, over: distance)
    }

    /// What a current of `flow` adds to a joint moving at `velocity`, on one axis:
    /// never past the flow's own speed, and nothing that brakes a faster joint.
    private static func currentPush(flow: Int64, velocity: Int64) -> Int64 {
        let drag = flow / currentDragDivisor
        if flow > 0 { return max(0, min(drag, flow - velocity)) }
        if flow < 0 { return min(0, max(drag, flow - velocity)) }
        return 0
    }

    /// Blasts restart the body's rest watch; a current does not, so a body it
    /// cannot move still comes to rest. Driven and buried joints take neither.
    private mutating func push(blasts: [ExplosionDamageEvent], flow: (CellPosition) -> FlowVelocity) {
        guard respondsToWorld else { return }
        var joint = 0
        while joint < body.positions.count {
            let position = body.positions[joint]
            var blasted = RagdollVector(x: 0, y: 0)
            var index = 0
            while index < blasts.count {
                let pushed = Self.blastPushVelocity(at: position, from: blasts[index])
                blasted.x += pushed.x
                blasted.y += pushed.y
                index += 1
            }
            body.addVelocity(blasted, to: joint, restartsRest: true)

            let current = flow(CellPosition(x: RagdollCollision.cell(position.x),
                                            y: RagdollCollision.cell(position.y)))
            if current != .zero {
                let velocity = body.velocity(of: joint)
                body.addVelocity(
                    RagdollVector(x: Self.currentPush(flow: Int64(current.dx), velocity: velocity.x),
                                  y: Self.currentPush(flow: Int64(current.dy), velocity: velocity.y)),
                    to: joint, restartsRest: false)
            }
            joint += 1
        }
    }

    /// One tick of the collapse of a dead witch. The first step releases the body
    /// from the pose of her last tick, with the motion it had and a small tip
    /// backwards; a hat that is off is stepped along and no longer returns.
    /// `blasts` and `flow` push the body before the step, as in `respond`.
    ///
    /// The collapse finishes when the body rests, is buried, has no pose to
    /// release, falls below the row `floorY` or has taken `maximumCollapseSteps`.
    /// `isBlocked` is `RagdollBody.step`'s.
    mutating func collapse(floorY: Int, blasts: [ExplosionDamageEvent] = [],
                           flow: (CellPosition) -> FlowVelocity = { _ in .zero },
                           isBlocked: (CellPosition) -> Bool) {
        guard !isCollapseFinished else { return }
        collapseSteps += 1
        if collapseSteps == 1, !release(isBlocked: isBlocked) {
            isCollapseFinished = true
            return
        }
        push(blasts: blasts, flow: flow)
        body.step(isBlocked: isBlocked)
        hat.stepWithoutReturning(isBlocked: isBlocked)
        isCollapseFinished = body.isResting || body.isBuried
            || RagdollCollision.cell(body.positions[WitchRig.Joint.root.rawValue].y) < floorY
            || collapseSteps >= Self.maximumCollapseSteps
    }

    /// Frees the driven joints for the collapse. Returns false where there is no
    /// pose to release or no open cell to release it from.
    private mutating func release(isBlocked: (CellPosition) -> Bool) -> Bool {
        guard hasPoseToRelease else { return false }
        let root = body.positions[WitchRig.Joint.root.rawValue]
        let rootCell = CellPosition(x: RagdollCollision.cell(root.x), y: RagdollCollision.cell(root.y))
        let isRootOpen = !RagdollCollision.blocked(at: root, isBlocked: isBlocked)
        guard let anchor = isRootOpen ? rootCell : DetachedPiece.anchor(in: followedPosition, isBlocked: isBlocked)
        else { return false }
        do {
            try body.release(from: anchor, impulse: .zero,
                             tipPerCell: -Int32(facing.sign) * Self.collapseTipPerCell, isBlocked: isBlocked)
            return true
        } catch {
            record(error)
            return false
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
