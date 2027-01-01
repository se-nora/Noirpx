/// A deterministic ragdoll: joints joined by rods, moved by integer Verlet steps
/// and stopped by blocked cells.
///
/// All positions are Q8 with y up. A joint is either driven (it follows its
/// target and ignores cells) or free. `docs/interfaces/ragdoll.md` holds the call
/// contract.
///
/// Free joints change position only through swept moves (`commit`,
/// `pushOutTrappedJoints`), so no correction can carry one through a cell; `place`,
/// driving, the anchor of a release and the restored pose of a resting body are the
/// only direct writes.
public struct RagdollBody: Equatable, Sendable {
    private struct JointState: Equatable, Sendable {
        /// Position one sub-step ago: `position - previous` is the velocity.
        var previous: FixedPoint
        /// The last two targets of a driven joint.
        var drivenFrom: FixedPoint
        var drivenTo: FixedPoint
        var tickStart: FixedPoint
        /// Where the joint was when it last started to hold still.
        var restReference: FixedPoint
        /// Ticks the joint has held still since then.
        var stillTicks = 0
        /// How far `raiseLowJoints` has raised the joint since `restartRaises`, not
        /// counting raises on level ground.
        var raisedDistance: Int32 = 0
        var isDriven = false
        /// Driven since the last step.
        var isDrivePending = false
        /// Ground stopped the joint on its way down in this step.
        var isGrounded = false
        /// In a blocked cell with no free cell in reach.
        var isBuried = false

        init(at position: FixedPoint) {
            previous = position
            drivenFrom = position
            drivenTo = position
            tickStart = position
            restReference = position
        }

        /// Whether solver, gravity and push-out leave the joint alone.
        var isFixed: Bool { isDriven || isBuried }
    }

    /// Ticks a body holds still before each step tests whether it rests.
    private static let restTrialTicks = 30

    /// Farthest a joint may shift per axis, in Q8, during those ticks. Wider than
    /// `RagdollTuning.restRadius`, which decides the test itself: a pose on cell
    /// corners can keep shifting by more than that without going anywhere.
    private static let restWatchRadius: Int32 = 16

    /// Farthest a step raises a joint that is below its ground radius, in Q8.
    private static let raisePerTick: Int32 = 8

    public let rig: RagdollRig
    /// Q8 joint positions in the rig's joint order.
    public private(set) var positions: [FixedPoint]
    /// Mirrors the bend limits; a change applies from the next step.
    public var facing: RagdollFacing
    /// True after a step that proved the body stays where it is.
    public private(set) var isResting = false
    private var joints: [JointState]

    /// True while any joint is trapped in blocked cells.
    public var isBuried: Bool { joints.contains { $0.isBuried } }

    /// A body in `pose` (Q8, in rig joint order) with every joint free and at a
    /// standstill. Throws `poseJointCountMismatch` or `positionOutOfBounds`.
    public init(rig: RagdollRig, pose: [FixedPoint], facing: RagdollFacing) throws {
        try Self.validate(pose, for: rig)
        self.rig = rig
        self.facing = facing
        // Element by element: sharing the caller's buffer would make the first
        // step copy it.
        positions = []
        positions.reserveCapacity(pose.count)
        joints = []
        joints.reserveCapacity(pose.count)
        for position in pose {
            positions.append(position)
            joints.append(JointState(at: position))
        }
    }

    /// Teleports the body into `pose` with no velocity; every joint becomes free.
    /// Throws like `init`.
    public mutating func place(_ pose: [FixedPoint], facing: RagdollFacing) throws {
        try Self.validate(pose, for: rig)
        self.facing = facing
        var index = 0
        while index < positions.count {
            positions[index] = pose[index]
            joints[index] = JointState(at: pose[index])
            index += 1
        }
        restartRest()
    }

    /// Moves a joint to `target` and keeps it there until the next `drive` or
    /// `release`. Driving a body without driven joints first clears its velocity,
    /// rest and buried state. Throws `unknownJoint` or `positionOutOfBounds`.
    public mutating func drive(joint: Int, to target: FixedPoint) throws {
        guard positions.indices.contains(joint) else { throw RagdollBodyError.unknownJoint(joint) }
        guard RagdollCollision.isInBounds(target) else {
            throw RagdollBodyError.positionOutOfBounds(joint: joint)
        }
        let startsDriving = !hasDrivenJoint
        positions[joint] = target
        if startsDriving {
            var index = 0
            while index < joints.count {
                joints[index] = JointState(at: positions[index])
                index += 1
            }
            restartRest()
        }
        if !joints[joint].isDriven {
            joints[joint].isDriven = true
            joints[joint].isBuried = false
            joints[joint].drivenFrom = target
        } else if !joints[joint].isDrivePending {
            joints[joint].drivenFrom = joints[joint].drivenTo
        }
        joints[joint].drivenTo = target
        joints[joint].isDrivePending = true
        joints[joint].previous = target
    }

    /// Frees every driven joint. Each keeps the motion between its last two
    /// targets plus `impulse` (Q8 per tick), up to the speed cap, and is swept
    /// from the centre of `anchorCell` to its place, stopping at walls.
    ///
    /// `tipPerCell` topples the body about its lowest driven joint: a joint gets
    /// that much more motion along x (Q8 per tick) for each cell its last target
    /// is above the lowest one.
    ///
    /// Throws `noDrivenJoint`, `anchorOutOfBounds` or `anchorBlocked`, in that
    /// order.
    public mutating func release(from anchorCell: CellPosition, impulse: FixedPoint, tipPerCell: Int32 = 0,
                                 isBlocked: (CellPosition) -> Bool) throws {
        guard hasDrivenJoint else { throw RagdollBodyError.noDrivenJoint }
        guard RagdollCollision.isInBounds(x: anchorCell.x, y: anchorCell.y) else {
            throw RagdollBodyError.anchorOutOfBounds(anchorCell)
        }
        guard !RagdollCollision.blocked(x: anchorCell.x, y: anchorCell.y, isBlocked: isBlocked) else {
            throw RagdollBodyError.anchorBlocked(anchorCell)
        }
        let anchor = FixedPoint(x: Int32(anchorCell.x * 256 + 128), y: Int32(anchorCell.y * 256 + 128))
        var index = 0
        while index < joints.count {
            if joints[index].isDriven { positions[index] = anchor }
            index += 1
        }
        // The second pass lets a joint through whose rod was blocked while the
        // rod's other end was still at the anchor.
        var pass = 0
        while pass < 2 {
            index = 0
            while index < joints.count {
                if joints[index].isDriven {
                    let wanted = RagdollVector(from: positions[index], to: joints[index].drivenTo)
                    let sweep = RagdollCollision.sweep(from: positions[index], by: wanted, isBlocked: isBlocked)
                    commit(index, at: sweep.position, isBlocked: isBlocked)
                }
                index += 1
            }
            pass += 1
        }
        let lowest = lowestDrivenTarget
        index = 0
        while index < joints.count {
            if joints[index].isDriven {
                let height = Int64(joints[index].drivenTo.y) - Int64(lowest)
                setReleasedVelocity(index, impulse: RagdollVector(
                    x: Int64(impulse.x) + Int64(tipPerCell) * height / 256, y: Int64(impulse.y)))
                joints[index].isDriven = false
                joints[index].isDrivePending = false
            }
            index += 1
        }
        restartRest()
        restartRaises()
    }

    /// Q8 per tick; zero for a driven or buried joint.
    func velocity(of joint: Int) -> RagdollVector {
        guard !joints[joint].isFixed else { return RagdollVector(x: 0, y: 0) }
        let perSubstep = RagdollVector(from: joints[joint].previous, to: positions[joint])
        let substeps = Int64(rig.tuning.substeps)
        return RagdollVector(x: perSubstep.x * substeps, y: perSubstep.y * substeps)
    }

    /// Adds to a free joint's velocity, up to the speed cap. No-op for a driven or
    /// buried joint and for a zero vector. Writes no position.
    mutating func addVelocity(_ velocity: RagdollVector, to joint: Int, restartsRest: Bool) {
        guard !joints[joint].isFixed, velocity.x != 0 || velocity.y != 0 else { return }
        let current = self.velocity(of: joint)
        setVelocity(RagdollVector(x: current.x + velocity.x, y: current.y + velocity.y), of: joint)
        if restartsRest {
            restartRest(of: joint)
            isResting = false
        }
    }

    /// Advances the body by one tick. `isBlocked` tells whether a cell stops
    /// joints; it is asked only about cells inside `Simulation.coordinateBounds`
    /// and must not change its answers during the call.
    public mutating func step(isBlocked: (CellPosition) -> Bool) {
        let isRestTrial = joints.allSatisfy { !$0.isDriven && $0.stillTicks >= Self.restTrialTicks }
        beginTick(isRestTrial: isRestTrial)
        let pushedOut = pushOutTrappedJoints(isBlocked: isBlocked)
        let raised = raiseLowJoints(isBlocked: isBlocked)
        var substep = 1
        while substep <= rig.tuning.substeps {
            moveDrivenJoints(substep: substep)
            moveFreeJoints(isBlocked: isBlocked)
            var iteration = 0
            while iteration < rig.tuning.iterations, solveOnce(isBlocked: isBlocked) {
                iteration += 1
            }
            straightenMiddleJoints(isBlocked: isBlocked)
            substep += 1
        }
        applyFriction(isBlocked: isBlocked)
        updateRest(isRestTrial: isRestTrial, pushedOut: pushedOut, raised: raised)
    }

    // MARK: - Calls between steps

    /// Checks a pose without allocating.
    private static func validate(_ pose: [FixedPoint], for rig: RagdollRig) throws {
        guard pose.count == rig.jointCount else {
            throw RagdollBodyError.poseJointCountMismatch(expected: rig.jointCount, actual: pose.count)
        }
        var index = 0
        while index < pose.count {
            guard RagdollCollision.isInBounds(pose[index]) else {
                throw RagdollBodyError.positionOutOfBounds(joint: index)
            }
            index += 1
        }
    }

    var hasDrivenJoint: Bool { joints.contains { $0.isDriven } }

    /// The y of the lowest target among the driven joints.
    private var lowestDrivenTarget: Int32 {
        var lowest = Int32.max
        var index = 0
        while index < joints.count {
            if joints[index].isDriven { lowest = min(lowest, joints[index].drivenTo.y) }
            index += 1
        }
        return lowest
    }

    private mutating func setReleasedVelocity(_ index: Int, impulse: RagdollVector) {
        let driven = RagdollVector(from: joints[index].drivenFrom, to: joints[index].drivenTo)
        setVelocity(RagdollVector(x: driven.x + impulse.x, y: driven.y + impulse.y), of: index)
    }

    /// Moves a joint's Verlet point so that it moves at `velocity` (Q8 per tick),
    /// up to the speed cap, from where it stands.
    private mutating func setVelocity(_ velocity: RagdollVector, of index: Int) {
        // Keeps the squares of `clampedLength` within Int64 for any velocity.
        let limit: Int64 = 1 << 30
        let capped = RagdollVector(
            x: min(max(velocity.x, -limit), limit),
            y: min(max(velocity.y, -limit), limit)
        ).clampedLength(to: Int64(rig.tuning.speedCap))
        let perSubstep = capped.scaled(by: 1, over: Int64(rig.tuning.substeps))
        joints[index].previous = FixedPoint(
            x: positions[index].x - Int32(perSubstep.x), y: positions[index].y - Int32(perSubstep.y))
    }

    // MARK: - Swept moves

    /// Moves a free joint by `displacement`, sliding along blocked cells. When a
    /// rod refuses the move, tries it along x alone, then along y alone. Returns
    /// whether the joint changed position.
    @discardableResult
    private mutating func move(_ index: Int, by displacement: RagdollVector,
                               isBlocked: (CellPosition) -> Bool) -> Bool {
        let start = positions[index]
        if !attempt(index, by: displacement, isBlocked: isBlocked) {
            // An attempt equal to the refused full move is skipped.
            let movedAlongX = displacement.y != 0
                && attempt(index, by: RagdollVector(x: displacement.x, y: 0), isBlocked: isBlocked)
            if !movedAlongX, displacement.x != 0 {
                attempt(index, by: RagdollVector(x: 0, y: displacement.y), isBlocked: isBlocked)
            }
        }
        if displacement.y < 0, Int64(positions[index].y) > Int64(start.y) + displacement.y {
            joints[index].isGrounded = true
        }
        return positions[index] != start
    }

    @discardableResult
    private mutating func attempt(_ index: Int, by displacement: RagdollVector,
                                  isBlocked: (CellPosition) -> Bool) -> Bool {
        let candidate = RagdollCollision.slide(from: positions[index], by: displacement, isBlocked: isBlocked)
        // Ground only holds a joint up here; `raiseLowJoints` lifts it slowly. A full
        // lift would kick it each time it crosses a column edge, and the body would
        // never rest.
        return commit(index, at: candidate, liftLimit: positions[index].y, isBlocked: isBlocked)
    }

    /// Writes a swept position, raised to the joint's ground radius but not above
    /// `liftLimit`, unless that would lay a clear rod across a blocked cell. A
    /// refused position changes nothing. Raising adds no speed.
    @discardableResult
    private mutating func commit(_ index: Int, at candidate: FixedPoint, liftLimit: Int32 = .max,
                                 isBlocked: (CellPosition) -> Bool) -> Bool {
        var target = candidate
        if candidate.y < liftLimit {
            let cleared = RagdollCollision.clearGround(
                at: candidate, radius: rig.joints[index].groundRadius, isBlocked: isBlocked)
            target.y = min(cleared.y, liftLimit)
        }
        guard rodsAllow(index, at: target, isBlocked: isBlocked) else { return false }
        positions[index] = target
        if target.y > candidate.y { joints[index].previous.y = target.y }
        return true
    }

    /// Whether every rod of the joint is clear with the joint at `candidate`, or
    /// already lies across a blocked cell now.
    private func rodsAllow(_ index: Int, at candidate: FixedPoint,
                           isBlocked: (CellPosition) -> Bool) -> Bool {
        let current = positions[index]
        guard candidate != current else { return true }
        var entry = rig.rodStart[index]
        let end = rig.rodStart[index + 1]
        while entry < end {
            let rod = rig.rods[rig.rodIndices[entry]]
            let other = positions[rod.from == index ? rod.to : rod.from]
            if !RagdollCollision.isClear(from: candidate, to: other, isBlocked: isBlocked),
               RagdollCollision.isClear(from: current, to: other, isBlocked: isBlocked) {
                return false
            }
            entry += 1
        }
        return true
    }

    // MARK: - Step phases

    private mutating func beginTick(isRestTrial: Bool) {
        var index = 0
        while index < joints.count {
            if isRestTrial { joints[index].previous = positions[index] }
            joints[index].tickStart = positions[index]
            joints[index].isGrounded = false
            if joints[index].isDriven, !joints[index].isDrivePending {
                joints[index].drivenFrom = joints[index].drivenTo
            }
            joints[index].isDrivePending = false
            index += 1
        }
    }

    /// Frees joints whose cell is blocked, or marks them buried. Returns whether
    /// a joint was moved.
    private mutating func pushOutTrappedJoints(isBlocked: (CellPosition) -> Bool) -> Bool {
        var pushedOut = false
        var index = 0
        while index < joints.count {
            if !joints[index].isDriven {
                if !RagdollCollision.blocked(at: positions[index], isBlocked: isBlocked) {
                    if joints[index].isBuried {
                        joints[index].isBuried = false
                        joints[index].previous = positions[index]
                    }
                } else if let exit = RagdollCollision.pushOut(from: positions[index], isBlocked: isBlocked) {
                    positions[index] = RagdollCollision.clearGround(
                        at: exit, radius: rig.joints[index].groundRadius, isBlocked: isBlocked)
                    joints[index].isBuried = false
                    joints[index].previous = positions[index]
                    pushedOut = true
                } else {
                    joints[index].isBuried = true
                    joints[index].previous = positions[index]
                }
            }
            index += 1
        }
        return pushedOut
    }

    /// Raises each free joint that holds still below its ground radius by a small
    /// step and keeps its velocity. A pose, a move in from the side, or a release
    /// that left the joint at the anchor puts it there. Joints on the move are left
    /// alone: raising them at every column edge can keep a body awake for good.
    ///
    /// So can a joint on the lip of a column, which can slip back after every
    /// raise. Raises there therefore end at the joint's ground radius in all. Raises
    /// on level ground do not count and have no such end: a joint cannot slip off it,
    /// and it reaches its ground radius even after it used up its raises elsewhere.
    /// Returns whether a joint was raised.
    private mutating func raiseLowJoints(isBlocked: (CellPosition) -> Bool) -> Bool {
        var raised = false
        var index = 0
        while index < joints.count {
            if !joints[index].isFixed, joints[index].stillTicks >= Self.restTrialTicks {
                let startY = positions[index].y
                let previousY = joints[index].previous.y
                let groundRadius = rig.joints[index].groundRadius
                let isOnLevelGround = RagdollCollision.isGroundLevel(
                    below: positions[index], within: groundRadius, isBlocked: isBlocked)
                let raiseLimit = isOnLevelGround
                    ? Self.raisePerTick
                    : min(Self.raisePerTick, groundRadius - joints[index].raisedDistance)
                commit(index, at: positions[index], liftLimit: startY + raiseLimit, isBlocked: isBlocked)
                let raise = positions[index].y - startY
                if raise > 0 {
                    joints[index].previous.y = previousY + raise
                    joints[index].restReference.y += raise
                    if !isOnLevelGround { joints[index].raisedDistance += raise }
                    raised = true
                }
            }
            index += 1
        }
        return raised
    }

    /// Interpolates driven joints between their last two targets; the last
    /// sub-step is exactly the target.
    private mutating func moveDrivenJoints(substep: Int) {
        var index = 0
        while index < joints.count {
            if joints[index].isDriven {
                let from = joints[index].drivenFrom
                let travelled = RagdollVector(from: from, to: joints[index].drivenTo)
                    .scaled(by: Int64(substep), over: Int64(rig.tuning.substeps))
                positions[index] = FixedPoint(x: from.x + Int32(travelled.x), y: from.y + Int32(travelled.y))
            }
            index += 1
        }
    }

    private mutating func moveFreeJoints(isBlocked: (CellPosition) -> Bool) {
        var index = 0
        while index < joints.count {
            if !joints[index].isFixed {
                let velocity = rig.tuning.nextFreeVelocity(
                    after: RagdollVector(from: joints[index].previous, to: positions[index]))
                joints[index].previous = positions[index]
                move(index, by: velocity, isBlocked: isBlocked)
            }
            index += 1
        }
    }

    /// Ground slows a joint once per tick, after the solver, which also holds the
    /// creep that rounding causes.
    private mutating func applyFriction(isBlocked: (CellPosition) -> Bool) {
        let friction = Int64(rig.tuning.friction)
        let substeps = Int64(rig.tuning.substeps)
        let loss = (friction + substeps - 1) / substeps
        var index = 0
        while index < joints.count {
            if joints[index].isGrounded, !joints[index].isFixed {
                let speed = Int64(positions[index].x) - Int64(joints[index].previous.x)
                let back = Int64(joints[index].tickStart.x) - Int64(positions[index].x)
                move(index, by: RagdollVector(x: min(max(back, -friction), friction), y: 0), isBlocked: isBlocked)
                let kept = speed > 0 ? max(speed - loss, 0) : min(speed + loss, 0)
                joints[index].previous.x = positions[index].x - Int32(kept)
            }
            index += 1
        }
    }

    // MARK: - Solver

    /// One pass over rods, then bend limits, in rig order. Returns whether a
    /// joint changed position.
    private mutating func solveOnce(isBlocked: (CellPosition) -> Bool) -> Bool {
        var changed = false
        var index = 0
        while index < rig.rods.count {
            let rod = rig.rods[index]
            if correctDistance(rod.from, rod.to, to: rod.restLength, stiffness: rod.stiffness,
                               referenceOffset: rod.referenceOffset, isBlocked: isBlocked) {
                changed = true
            }
            index += 1
        }
        index = 0
        while index < rig.bendLimits.count {
            if correctBend(rig.bendLimits[index], isBlocked: isBlocked) { changed = true }
            index += 1
        }
        return changed
    }

    /// 0 for a joint the solver may not move.
    private func weight(_ index: Int) -> Int64 {
        joints[index].isFixed ? 0 : rig.joints[index].inverseMass
    }

    /// Moves two joints along their line toward the given distance, shared by
    /// inverse mass. An error of 1 Q8 is left alone.
    private mutating func correctDistance(_ from: Int, _ to: Int, to distance: Int64, stiffness: Int64,
                                          referenceOffset: RagdollVector,
                                          isBlocked: (CellPosition) -> Bool) -> Bool {
        let fromWeight = weight(from)
        let toWeight = weight(to)
        guard fromWeight + toWeight > 0 else { return false }
        var line = RagdollVector(from: positions[from], to: positions[to])
        var length = line.length
        let excess = length - distance
        guard abs(excess) > 1 else { return false }
        if length == 0 {
            line = RagdollVector(x: referenceOffset.x * facing.sign, y: referenceOffset.y)
            length = line.length
        }
        let cap = rig.tuning.substepSpeedCap
        let pull = min(max(IntegerMath.roundedDivide(excess * stiffness, by: 256), -cap), cap)
        let correction = line.scaled(by: pull, over: length)
        let fromShare = correction.scaled(by: fromWeight, over: fromWeight + toWeight)
        let toShare = RagdollVector(x: fromShare.x - correction.x, y: fromShare.y - correction.y)
        let fromMoved = push(from, by: fromShare, isBlocked: isBlocked)
        let toMoved = push(to, by: toShare, isBlocked: isBlocked)
        return fromMoved || toMoved
    }

    /// A solver correction: no-op for a zero displacement, which every fixed
    /// joint gets.
    private mutating func push(_ index: Int, by displacement: RagdollVector,
                               isBlocked: (CellPosition) -> Bool) -> Bool {
        guard displacement.x != 0 || displacement.y != 0 else { return false }
        return move(index, by: displacement, isBlocked: isBlocked)
    }

    private struct BendViolation {
        /// Perpendicular to the line upper-lower, toward the allowed side, and as
        /// long as that line.
        let normal: RagdollVector
        let length: Int64
        /// Q8 distance of the middle joint from the line, on the wrong side.
        let depth: Int64
    }

    /// Nil when the middle joint is on the allowed side, within 1 Q8, or the line
    /// has no direction.
    private func bendViolation(_ limit: RagdollRig.BendLimit) -> BendViolation? {
        let line = RagdollVector(from: positions[limit.upper], to: positions[limit.lower])
        let length = line.length
        guard length > 0 else { return nil }
        let sign = limit.directionSign * facing.sign
        let middle = RagdollVector(from: positions[limit.upper], to: positions[limit.middle])
        let depth = -IntegerMath.roundedDivide(line.cross(middle) * sign, by: length)
        guard depth > 1 else { return nil }
        return BendViolation(normal: RagdollVector(x: -line.y * sign, y: line.x * sign), length: length,
                             depth: min(depth, rig.tuning.substepSpeedCap))
    }

    private mutating func correctBend(_ limit: RagdollRig.BendLimit,
                                      isBlocked: (CellPosition) -> Bool) -> Bool {
        var changed = false
        if RagdollVector(from: positions[limit.upper], to: positions[limit.lower]).length < limit.minimumSpan {
            changed = correctDistance(limit.upper, limit.lower, to: limit.minimumSpan, stiffness: 256,
                                      referenceOffset: limit.referenceOffset, isBlocked: isBlocked)
        }
        guard let violation = bendViolation(limit) else { return changed }
        let upperWeight = weight(limit.upper)
        let middleWeight = weight(limit.middle)
        let lowerWeight = weight(limit.lower)
        let total = 4 * middleWeight + upperWeight + lowerWeight
        guard total > 0 else { return changed }
        let divisor = violation.length * total
        let middleShare = violation.normal.scaled(by: 4 * middleWeight * violation.depth, over: divisor)
        let upperShare = violation.normal.scaled(by: -2 * upperWeight * violation.depth, over: divisor)
        let lowerShare = violation.normal.scaled(by: -2 * lowerWeight * violation.depth, over: divisor)
        if push(limit.middle, by: middleShare, isBlocked: isBlocked) { changed = true }
        if push(limit.upper, by: upperShare, isBlocked: isBlocked) { changed = true }
        if push(limit.lower, by: lowerShare, isBlocked: isBlocked) { changed = true }
        return changed
    }

    /// Ends a sub-step by moving only middle joints back to their side. No middle
    /// joint belongs to an earlier limit, so no move here breaks a limit already
    /// corrected.
    private mutating func straightenMiddleJoints(isBlocked: (CellPosition) -> Bool) {
        var index = 0
        while index < rig.bendLimits.count {
            let limit = rig.bendLimits[index]
            if !joints[limit.middle].isFixed, let violation = bendViolation(limit) {
                let displacement = violation.normal.scaled(by: violation.depth, over: violation.length)
                _ = push(limit.middle, by: displacement, isBlocked: isBlocked)
            }
            index += 1
        }
    }

    // MARK: - Rest

    /// Ends a tick. A body that has held still for a while is tested each tick:
    /// from zero velocity, does the step leave it where it was? The answer
    /// depends only on pose and cells, so a body at rest keeps exactly its pose
    /// until a cell changes, and falls as soon as its support is gone. A body with
    /// a joint still being raised is not tested yet.
    private mutating func updateRest(isRestTrial: Bool, pushedOut: Bool, raised: Bool) {
        let wasResting = isResting
        let isTested = isRestTrial && !raised
        isResting = isTested && !pushedOut && keptPose()
        guard !isResting else {
            var index = 0
            while index < joints.count {
                positions[index] = joints[index].tickStart
                joints[index].previous = joints[index].tickStart
                index += 1
            }
            return
        }
        if wasResting { restartRaises() }
        if isTested { restartRest() } else { watchForStillness() }
    }

    /// Whether the tick left every joint within the rest radius of where it was.
    private func keptPose() -> Bool {
        var index = 0
        while index < joints.count {
            if !isJoint(index, within: RagdollTuning.restRadius, of: joints[index].tickStart) { return false }
            index += 1
        }
        return true
    }

    private mutating func watchForStillness() {
        var index = 0
        while index < joints.count {
            if isJoint(index, within: Self.restWatchRadius, of: joints[index].restReference) {
                joints[index].stillTicks += 1
            } else {
                restartRest(of: index)
            }
            index += 1
        }
    }

    private func isJoint(_ index: Int, within radius: Int32, of point: FixedPoint) -> Bool {
        let moved = RagdollVector(from: point, to: positions[index])
        return max(abs(moved.x), abs(moved.y)) <= Int64(radius)
    }

    /// Starts to watch for rest anew, from the current positions.
    private mutating func restartRest() {
        isResting = false
        var index = 0
        while index < joints.count {
            restartRest(of: index)
            index += 1
        }
    }

    private mutating func restartRest(of index: Int) {
        joints[index].stillTicks = 0
        joints[index].restReference = positions[index]
    }

    /// Lets `raiseLowJoints` raise every joint by its full ground radius again where
    /// the ground is not level.
    private mutating func restartRaises() {
        var index = 0
        while index < joints.count {
            joints[index].raisedDistance = 0
            index += 1
        }
    }
}
