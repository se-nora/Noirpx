/// The pose of a living creature, computed from its state alone: the same
/// creature always gives the same pose, and nothing is remembered between ticks.
public enum CreatureMotion {
    /// Writes the world Q8 position of every joint of `creature` into `buffer`,
    /// in the order of `CreatureAnatomy.joints`. The buffer has one element per
    /// joint; nothing is allocated.
    public static func writeWorldPose(of creature: Creature, into buffer: inout [FixedPoint]) {
        let anatomy = CreatureAnatomy.anatomy(for: creature.kind)
        precondition(buffer.count == anatomy.joints.count, "one position per joint")
        if anatomy.plan == .worm {
            writeSegments(of: creature, into: &buffer)
            return
        }
        let manner = anatomy.manner
        let facing: Int32 = creature.direction < 0 ? -1 : 1
        let origin = anatomy.boxOrigin(at: creature.position) + CreatureGlide.shift(of: creature, manner: manner)
        if creature.state == .dead {
            for index in buffer.indices {
                let position = anatomy.referencePose[index]
                buffer[index] = origin + FixedPoint(x: facing * position.x, y: position.y)
            }
            return
        }
        let gait = CreatureGait(of: creature, plan: anatomy.plan, manner: manner,
                                travelled: travelled(origin, facing, manner))
        var posture = posture(of: creature, plan: anatomy.plan, manner: manner, gait: gait)
        placeAll(anatomy, posture, gait, phase: creature.phase, into: &buffer)
        // Crouching, bowing and flinching add up: a body comes to rest on the ground, not in it.
        // The knees come second, because those of a body still in the ground point anywhere.
        // Feet that stand hold it back. A hop, a lunge, a hit and a grub curling up take them off their places anyway.
        let isCurlingUp = anatomy.plan == .grub && creature.state == .windingUp
        let isHeldByFeet = posture.hopHeight == nil && creature.state != .attack && !isCurlingUp
            && creature.hitFlashTicksRemaining == 0
        settle(&posture, anatomy, gait, onKnees: false, isHeldByFeet: isHeldByFeet, phase: creature.phase,
               into: &buffer)
        settle(&posture, anatomy, gait, onKnees: true, isHeldByFeet: isHeldByFeet, phase: creature.phase,
               into: &buffer)
        for index in buffer.indices {
            buffer[index] = origin + FixedPoint(x: facing * buffer[index].x, y: buffer[index].y)
        }
    }

    /// Q8 distance that drives the gait: along the ground and, for a climber,
    /// up the wall.
    private static func travelled(_ origin: FixedPoint, _ facing: Int32, _ manner: CreatureManner) -> Int {
        Int(facing * origin.x) + (manner.isClimber ? Int(origin.y) : 0)
    }

    /// A worm is where its segments are. One that lost segments keeps the
    /// remaining joints on its last one.
    private static func writeSegments(of creature: Creature, into buffer: inout [FixedPoint]) {
        guard let segments = creature.segmentedBody?.segments, !segments.isEmpty else {
            preconditionFailure("a worm has at least one segment")
        }
        precondition(segments.count <= buffer.count, "a worm has no more segments than its species")
        for index in buffer.indices {
            let cell = segments[min(index, segments.count - 1)].position
            buffer[index] = FixedPoint(x: Int32(256 * cell.x + 128), y: Int32(256 * cell.y + 128))
        }
    }

    // MARK: - Posture

    private static func posture(of creature: Creature, plan: CreatureBodyPlan, manner: CreatureManner,
                                gait: CreatureGait) -> CreaturePosture {
        let unit = Int(manner.boxHeight) / 16
        var posture = CreaturePosture()
        switch creature.state {
        case .idle, .wander:
            break
        case .chase:
            posture = .chasing(plan, manner, unit: unit)
        case .fleeing:
            posture = .fleeing(plan, manner, unit: unit)
        case .windingUp:
            posture.add(.woundUp(plan, manner, unit: unit), share: creature.windUpProgress)
        case .attack:
            posture = .attacking(plan, manner, unit: unit)
            // Contact lasts for as long as it lasts, so the bites keep coming.
            posture.jaw += 28 + IntegerAngle.wave(creature.phase * 20, amplitude: 24)
            posture.armLift += IntegerAngle.wave(creature.phase * 20, amplitude: 14)
        case .dead:
            preconditionFailure("a dead creature has no posture")
        }
        posture.shiftY += breath(creature.phase, plan: plan, unit: unit) * (hasLegs(plan) ? gait.restShare : 256) / 256
        if hasLegs(plan) { posture.shiftY += gait.sinking(plan: plan, unit: unit) }
        posture.head += IntegerAngle.wave(creature.phase * 3 - 40, amplitude: 3)
        posture.armLift += IntegerAngle.wave(creature.phase * 3, amplitude: 4)
        if plan == .hopper { posture.add(hop(creature, manner: manner, unit: unit)) }
        if creature.hitFlashTicksRemaining > 0 {
            let share = min(256, 256 * creature.hitFlashTicksRemaining / Creature.hitFlashDurationTicks)
            posture.add(.flinching(plan, manner, unit: unit), share: share)
            // Already leaning back, a tall one neither drops further nor bends over backwards.
            if plan == .upright {
                posture.shiftY = max(posture.shiftY, -3 * unit)
                (posture.pitch, posture.head) = (min(posture.pitch, 12), min(posture.head, 14))
            }
            // An arm that is already raised does not swing on over the back.
            (posture.armLift, posture.elbowLift) = (min(posture.armLift, 66), min(posture.elbowLift, 40))
        }
        return posture
    }

    private static func hasLegs(_ plan: CreatureBodyPlan) -> Bool {
        switch plan {
        case .crawler, .hopper, .upright, .grub: true
        case .winged, .finned, .worm: false
        }
    }

    /// Standing creatures breathe; those that hover rise and sink.
    private static func breath(_ phase: Int, plan: CreatureBodyPlan, unit: Int) -> Int {
        switch plan {
        case .winged, .finned: IntegerAngle.wave(phase * 4, amplitude: unit)
        // Never above the resting height, where the feet of a tall one lose the ground.
        case .crawler, .hopper, .grub: IntegerAngle.wave(phase * 3, amplitude: unit / 2) - unit / 2
        case .upright: IntegerAngle.wave(phase * 3, amplitude: unit / 4) - unit / 4
        case .worm: 0
        }
    }

    /// Crouches while the next hop builds up, points along the arc in the air and
    /// folds up on landing.
    private static func hop(_ creature: Creature, manner: CreatureManner, unit: Int) -> CreaturePosture {
        var posture = CreaturePosture()
        let step = creature.movementPhase
        // How far it is towards the next step.
        let covered = 256 * (creature.phase % manner.moveInterval) / manner.moveInterval
        if step < 0 {
            // Counting up to -1: two steps up, one at the top, two down.
            switch step {
            case ..<(-3):
                (posture.pitch, posture.hopHeight) = (18, 256 * max(step + 5, 0) + covered)
                // It leaves the ground out of its crouch.
                if step < -4 { posture.shiftY = -4 * unit * (256 - covered) / 256 }
            case -3: (posture.pitch, posture.hopHeight) = (0, 512)
            default: (posture.pitch, posture.hopHeight) = (-14, 256 * -step - covered)
            }
        } else if creature.velocity != .zero, step == 0, isMoving(creature.state) {
            posture.shiftY = -4 * unit * covered / 256
            posture.pitch = -14 + 8 * covered / 256
        } else if isMoving(creature.state) || creature.state == .idle {
            // It straightens up again when it comes to rest.
            let rested = creature.state == .idle ? min(256, 32 * creature.stateTicks) : 0
            // A step of 0 with a velocity is the crouch of the landing just done.
            let crouch = step == 0 && creature.velocity != .zero
                ? 256 : min(256, 256 * step / max(1, manner.moveInterval - 1))
            let share = crouch * (256 - rested) / 256
            posture.shiftY = -4 * unit * share / 256
            posture.pitch = 8 * share / 256
        }
        return posture
    }

    static func isMoving(_ state: Creature.State) -> Bool {
        switch state {
        case .wander, .chase, .fleeing: true
        case .idle, .windingUp, .attack, .dead: false
        }
    }

    // MARK: - Joints

    /// Q8 thickness of the flesh round a joint beyond its radius: half a picture pixel.
    private static let fleshMargin: Int32 = 32

    /// Raises the body until nothing of it is below the box: with `onKnees` the
    /// knees, without it every other joint. The feet do not count: they stand on the
    /// ground, and the legs bend to keep them there.
    private static func settle(_ posture: inout CreaturePosture, _ anatomy: CreatureAnatomy, _ gait: CreatureGait,
                               onKnees: Bool, isHeldByFeet: Bool, phase: Int, into buffer: inout [FixedPoint]) {
        var lowest: Int32 = 0
        for index in buffer.indices {
            let isKnee: Bool
            switch anatomy.poseRules[index] {
            case .foot: continue
            case .knee: isKnee = true
            default: isKnee = false
            }
            guard isKnee == onKnees else { continue }
            lowest = min(lowest, buffer[index].y - anatomy.joints[index].radius - fleshMargin)
        }
        guard lowest < 0 else { return }
        let depth = Int(-lowest)
        let lift = isHeldByFeet ? min(depth, legRoom(buffer, anatomy: anatomy, posture: posture, gait: gait)) : depth
        guard lift > 0 else { return }
        posture.shiftY += lift
        placeAll(anatomy, posture, gait, phase: phase, into: &buffer)
    }

    /// How far the body can rise before a foot comes off its place.
    private static func legRoom(_ pose: [FixedPoint], anatomy: CreatureAnatomy, posture: CreaturePosture,
                                gait: CreatureGait) -> Int {
        var room = Int.max
        for index in pose.indices {
            guard case .knee(let leg) = anatomy.poseRules[index],
                  let hip = anatomy.joints[index].parent else { continue }
            room = min(room, leg.limb.room(above: pose[hip], target: gait.foot(of: leg, posture: posture)))
        }
        return room
    }

    /// Writes every joint relative to the box origin and facing right.
    private static func placeAll(_ anatomy: CreatureAnatomy, _ posture: CreaturePosture, _ gait: CreatureGait,
                                 phase: Int, into buffer: inout [FixedPoint]) {
        for index in buffer.indices {
            place(index, anatomy: anatomy, posture: posture, gait: gait, phase: phase, into: &buffer)
        }
    }

    /// Writes joint `index`, and the foot beyond a knee, relative to the box
    /// origin and facing right. Its parent is already written.
    private static func place(_ index: Int, anatomy: CreatureAnatomy, posture: CreaturePosture, gait: CreatureGait,
                              phase: Int, into buffer: inout [FixedPoint]) {
        let angle: Int
        switch anatomy.poseRules[index] {
        case .root:
            buffer[index] = anatomy.referencePose[index]
                + FixedPoint(x: Int32(posture.shiftX), y: Int32(posture.shiftY))
            return
        case .knee(let leg):
            guard let hip = anatomy.joints[index].parent else {
                preconditionFailure("only the root has no parent")
            }
            let solved = leg.limb.solve(upper: buffer[hip], target: gait.foot(of: leg, posture: posture))
            buffer[index] = solved.middle
            buffer[index + 1] = solved.lower
            return
        case .foot:
            return
        case .segment:
            preconditionFailure("a worm takes its joints from its segments")
        case .spine(let order), .onBody(let order):
            angle = gait.bodyTurn(order, plan: anatomy.plan, posture: posture)
        case .head, .onHead:
            angle = posture.pitch + posture.head
        case .jaw:
            angle = posture.pitch + posture.head - posture.jaw
        case .spitter:
            angle = posture.pitch + posture.head + posture.spitter
        case .feeler(let order):
            angle = posture.pitch + posture.feeler + IntegerAngle.wave(phase * 5 - 48 * order, amplitude: 9)
        case .tail(let order):
            let beat = max(anatomy.manner.beatReach / 2, 5)
            let rate = max(anatomy.manner.beatRate, 4)
            angle = posture.pitch - posture.tail * (order + 1)
                + IntegerAngle.wave(phase * rate - 48 * order, amplitude: beat * (order + 1))
        case .fin(let fin):
            angle = posture.pitch
                + IntegerAngle.wave(phase * anatomy.manner.beatRate + 128 * fin, amplitude: anatomy.manner.beatReach)
        case .wing(let outward, let order):
            // The tip follows the wing's root by an eighth of a beat.
            let beat = IntegerAngle.wave(phase * anatomy.manner.beatRate - 32 * order,
                                         amplitude: anatomy.manner.beatReach * (order + 2) / 2)
            angle = posture.pitch + outward * (posture.wingLift + beat)
        case .arm(let outward, let isFar, let order):
            angle = posture.pitch + outward * (posture.armLift + order * posture.elbowLift)
                + (isFar ? -1 : 1) * gait.armSwing
        case .staff(let outward):
            angle = posture.pitch + outward * posture.armLift / 2
        }
        guard let parent = anatomy.joints[index].parent else {
            preconditionFailure("only the root has no parent")
        }
        let offset = anatomy.referencePose[index] - anatomy.referencePose[parent]
        buffer[index] = buffer[parent] + IntegerAngle.rotate(offset, by: angle)
    }
}
