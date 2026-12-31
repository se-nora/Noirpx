import XCTest
@testable import SimulationCore

/// The pose of a creature follows from its state alone, keeps its bones, moves
/// smoothly between the steps and shows what the creature is doing.
final class CreatureMotionTests: XCTestCase {
    private typealias Support = CreaturePoseSupport

    private static let jointedKinds = Creature.Kind.allCases.filter { CreatureAnatomy.anatomy(for: $0).plan != .worm }
    private static let wormKinds = Creature.Kind.allCases.filter { CreatureAnatomy.anatomy(for: $0).plan == .worm }
    private static let walkingKinds = jointedKinds.filter {
        let plan = CreatureAnatomy.anatomy(for: $0).plan
        return plan != .hopper && CreatureAnatomy.anatomy(for: $0).joints.contains { $0.role == .leg }
    }

    /// `kind` in `state`, facing `direction`, over the values its pose depends on.
    private func situations(_ kind: Creature.Kind, _ state: Creature.State, direction: Int) -> [Creature] {
        let entry = species(for: kind)
        var base = Support.creature(kind, state, direction: direction)
        let windUps = state == .windingUp ? [entry.windUpTicks, entry.windUpTicks / 2, 1] : [0]
        // Counting up to a hop, then through the air.
        let hops = CreatureAnatomy.anatomy(for: kind).plan == .hopper ? Array(-5...4) : [0]
        var situations: [Creature] = []
        // Resting, walking, climbing, and the longest hop over a ledge, up and down.
        let ledgeHop = Int32(direction * entry.width)
        let velocities: [(cells: SIMD2<Int32>, phaseStep: Int)] = [
            (SIMD2(0, 0), 3), (SIMD2(Int32(direction), 0), 3), (SIMD2(0, 1), 3),
            (SIMD2(ledgeHop, 1), 7), (SIMD2(ledgeHop, -1), 7)]
        for (velocity, phaseStep) in velocities {
            for windUp in windUps {
                for hop in hops {
                    for hitFlash in [0, 1, Creature.hitFlashDurationTicks] {
                        for phase in stride(from: 0, to: 256, by: phaseStep) {
                            (base.velocity, base.windUpRemaining, base.movementPhase) = (velocity, windUp, hop)
                            (base.hitFlashTicksRemaining, base.phase, base.stateTicks) = (hitFlash, phase, phase / 5)
                            situations.append(base)
                        }
                    }
                }
            }
        }
        return situations
    }

    // MARK: - Every pose

    func testEveryPoseKeepsItsBonesNearTheBox() {
        for kind in Creature.Kind.allCases {
            let anatomy = CreatureAnatomy.anatomy(for: kind)
            let entry = species(for: kind)
            // A worm's box is its head cell; the others trail behind it.
            let length = anatomy.plan == .worm ? entry.segmentCount : entry.width
            states: for state in Creature.State.allCases {
                for direction in [1, -1] {
                    for creature in situations(kind, state, direction: direction) {
                        let pose = Support.pose(creature)
                        // The limit moves along with the glide, which has its own.
                        let origin = anatomy.plan == .worm
                            ? anatomy.boxOrigin(at: creature.position) : Support.figureOrigin(creature)
                        let label = "\(kind) \(state) \(direction) phase \(creature.phase) hop \(creature.movementPhase)"
                        let reach = Int32(anatomy.plan == .worm ? 256 * length : 128 * length + 512)
                        let strays = pose.indices.filter {
                            let offset = pose[$0] - origin
                            return abs(offset.x) > reach || !(-512...Int32(256 * entry.height + 512)).contains(offset.y)
                        }.map { "\(anatomy.joints[$0].name) at \(pose[$0] - origin)" }
                        let stretched = Support.stretchedSegments(pose, anatomy)
                        guard strays.isEmpty, stretched.isEmpty else {
                            XCTFail("\(label): \(strays) \(stretched)")
                            continue states
                        }
                    }
                }
            }
        }
    }

    func testFacingLeftMirrorsFacingRight() {
        for kind in Self.jointedKinds {
            for state in Creature.State.allCases {
                for right in situations(kind, state, direction: 1) {
                    var left = right
                    left.direction = -1
                    left.velocity.x = -right.velocity.x
                    left.position = CellPosition(x: -right.position.x - species(for: kind).width, y: right.position.y)
                    let mirrored = Support.pose(right).map { FixedPoint(x: -$0.x, y: $0.y) }
                    guard Support.pose(left) == mirrored else {
                        XCTFail("\(kind) \(state) phase \(right.phase)")
                        return
                    }
                }
            }
        }
    }

    func testSameCreatureGivesTheSamePoseWhateverTheBufferHeld() {
        for kind in Creature.Kind.allCases {
            for state in Creature.State.allCases {
                let creature = Support.creature(kind, state)
                var dirty = [FixedPoint](repeating: FixedPoint(x: 12_345, y: -999),
                                         count: CreatureAnatomy.anatomy(for: kind).joints.count)
                CreatureMotion.writeWorldPose(of: creature, into: &dirty)
                XCTAssertEqual(dirty, Support.pose(creature), "\(kind) \(state)")
            }
        }
    }

    func testDeadCreatureStandsInItsReferencePose() {
        for kind in Self.jointedKinds {
            var creature = Support.creature(kind, .dead)
            (creature.phase, creature.velocity) = (37, SIMD2(1, 0))
            creature.hitFlashTicksRemaining = Creature.hitFlashDurationTicks
            XCTAssertEqual(Support.localPose(creature), CreatureAnatomy.anatomy(for: kind).referencePose, "\(kind)")
        }
    }

    // MARK: - Gait

    /// `kind` after `tick` ticks of walking to the right, one cell per move interval.
    private func walking(_ kind: Creature.Kind, _ state: Creature.State, tick: Int) -> Creature {
        let interval = species(for: kind).moveInterval
        var creature = Support.creature(kind, state, at: CellPosition(x: 40 + tick / interval, y: 10))
        creature.velocity = SIMD2(1, 0)
        creature.phase = 100 * interval + tick
        return creature
    }

    func testPlantedFeetStayWhereTheyWerePut() {
        for kind in Self.walkingKinds {
            let anatomy = CreatureAnatomy.anatomy(for: kind)
            let ticksPerCycle = anatomy.manner.stride * species(for: kind).moveInterval / 256
            let feet = anatomy.joints.indices.filter { anatomy.joints[$0].name.hasPrefix("foot") }
            for state in [Creature.State.wander, .chase, .fleeing] {
                for foot in feet {
                    let track = (0..<(3 * ticksPerCycle)).map { tick in
                        Support.pose(walking(kind, state, tick: tick))[foot]
                    }
                    let ground = 10 * 256 + anatomy.referencePose[foot].y
                    var planted = 0
                    var farthestSlide: Int32 = 0
                    for (before, after) in zip(track, track.dropFirst()) where before.y <= ground && after.y <= ground {
                        planted += 1
                        farthestSlide = max(farthestSlide, abs(after.x - before.x))
                    }
                    let label = "\(kind) \(state) \(anatomy.joints[foot].name)"
                    XCTAssertLessThanOrEqual(farthestSlide, 4, label)
                    XCTAssertGreaterThan(5 * planted, track.count, "\(label) hardly stands")
                    XCTAssertTrue(track.contains { $0.y > ground + 8 }, "\(label) never lifts")
                }
            }
        }
    }

    // MARK: - Glide

    /// One creature on `ground` for `ticks` ticks, with the states before and
    /// after each of them.
    private func run(_ kind: Creature.Kind, ticks: Int, target: CellPosition,
                     ground: (CellPosition) -> Material = Support.flatGround,
                     visit: (_ before: Creature, _ after: Creature) -> Void) {
        var creature = Creature(id: 1, kind: kind, position: CellPosition(x: 0, y: 0))
        let body = BodyShape.box(CellRect(minX: target.x, minY: target.y,
                                          maxX: target.x + 4, maxY: target.y + 8))
        for _ in 0..<ticks {
            let before = creature
            creature.advance(bounds: -500...500, materialAt: ground, characterPosition: target,
                             characterBody: body)
            guard creature.state != .dead else { return }
            visit(before, creature)
        }
    }

    func testTheFigureGlidesBetweenSteps() {
        for kind in Self.jointedKinds {
            let entry = species(for: kind)
            // Room for the glide of one tick and the movement of the body itself.
            let step = 256 / entry.moveInterval
            for distance in [400, min(entry.detectionRadius - 6, 24)] {
                var cellsMoved = 0
                run(kind, ticks: 1200, target: CellPosition(x: distance, y: 0)) { before, after in
                    if before.position != after.position { cellsMoved += 1 }
                    // An attack throws the figure onto its prey at once, and a turn mirrors it.
                    let isAttack = before.state != after.state
                        && [before.state, after.state].contains { $0 == .attack || $0 == .windingUp }
                    guard !isAttack else { return }
                    let origins = (Support.figureOrigin(before), Support.figureOrigin(after))
                    let glide = max(abs(origins.1.x - origins.0.x), abs(origins.1.y - origins.0.y))
                    XCTAssertLessThanOrEqual(Int(glide), step + 2, "\(kind) \(before.state) to \(after.state)")
                    guard before.direction == after.direction else { return }
                    let roots = (Support.pose(before)[0], Support.pose(after)[0])
                    let movement = max(abs(roots.1.x - roots.0.x), abs(roots.1.y - roots.0.y))
                    XCTAssertLessThanOrEqual(Int(movement), 160, "\(kind) \(before.state) to \(after.state)")
                }
                if distance == 400, entry.moveInterval > 1, kind != .healmender {
                    XCTAssertGreaterThan(cellsMoved, 10, "\(kind) hardly moved, so this proves nothing")
                }
            }
        }
    }

    /// The figure trails its box by a part of the last step, never by more and
    /// never ahead of it.
    func testTheGlideStaysWithinTheLastStep() {
        for kind in Self.jointedKinds {
            for state in Creature.State.allCases {
                for creature in situations(kind, state, direction: 1) + situations(kind, state, direction: -1) {
                    let shift = Support.figureOrigin(creature) - CreatureAnatomy.boxOrigin(of: kind, at: creature.position)
                    for (offset, step) in [(shift.x, -256 * creature.velocity.x), (shift.y, -256 * creature.velocity.y)] {
                        guard (min(0, step)...max(0, step)).contains(offset) else {
                            XCTFail("\(kind) \(state) phase \(creature.phase): \(offset) for a step of \(step)")
                            return
                        }
                    }
                }
            }
        }
    }

    /// `velocity` outlives its step, so starting to chase from rest, thawing and
    /// breaking off a cast can show an old step again, but never more than it.
    func testAChangeOfStateShiftsTheFigureByAtMostTheLastStep() {
        for kind in Self.jointedKinds {
            let entry = species(for: kind)
            for velocity in [SIMD2<Int32>(1, 0), SIMD2(-1, 0), SIMD2(Int32(entry.width), 1), SIMD2(Int32(-entry.width), -1)] {
                for phase in 0..<2 * entry.moveInterval {
                    var before = Support.creature(kind, .idle)
                    (before.velocity, before.phase, before.stateTicks) = (velocity, phase, 100)
                    var after = before
                    (after.state, after.stateTicks, after.phase) = (.chase, 0, phase + 1)
                    var frozen = after
                    frozen.statuses.apply(StatusEffect(status: .frozen, remainingTicks: 1, source: .materialIce, potency: 0))
                    var windingUp = before
                    (windingUp.state, windingUp.windUpRemaining) = (.windingUp, 1)
                    for (label, earlier) in [("rested", before), ("thawed", frozen), ("broke off a cast", windingUp)] {
                        let shift = Support.figureOrigin(after) - Support.figureOrigin(earlier)
                        XCTAssertLessThanOrEqual(abs(shift.x), 256 * abs(velocity.x), "\(kind) \(label) phase \(phase)")
                        XCTAssertLessThanOrEqual(abs(shift.y), 256 * abs(velocity.y), "\(kind) \(label) phase \(phase)")
                    }
                }
            }
        }
    }

    /// Flat ground that is one cell higher from x = 64 on.
    private static func ledge(_ cell: CellPosition) -> Material {
        cell.y < (cell.x >= 64 ? 1 : 0) ? .solid : .empty
    }

    /// Advances `creature` over the ledge and on until the hop is glided out,
    /// with the target always `lead` cells from it. Returns the hop's width.
    private func crossTheLedge(_ creature: Creature, lead: Int) -> Int {
        var creature = creature
        let kind = creature.kind
        var hopWidth = 0
        var ticksLeft = 1200
        while ticksLeft > 0 {
            ticksLeft -= 1
            let before = creature
            creature.advance(bounds: -500...500, materialAt: Self.ledge,
                             characterPosition: CellPosition(x: creature.position.x + lead, y: creature.position.y),
                             characterBody: .empty)
            if creature.position.y != before.position.y {
                hopWidth = abs(creature.position.x - before.position.x)
                ticksLeft = 2 * creature.moveInterval
            }
            let origins = (Support.figureOrigin(before), Support.figureOrigin(creature))
            let glide = max(abs(origins.1.x - origins.0.x), abs(origins.1.y - origins.0.y))
            let step = 256 * max(1, Int(abs(creature.velocity.x)), Int(abs(before.velocity.x)))
            // A change of state may show or drop the rest of the last step at once.
            let limit = before.state == creature.state ? step / creature.moveInterval + 2 : step
            XCTAssertLessThanOrEqual(Int(glide), limit, "\(kind) \(before.state) to \(creature.state)")
        }
        return hopWidth
    }

    /// Chasing along a path, a walker crosses a ledge in one hop as wide as itself.
    func testTheFigureGlidesOverALedgeOnAPath() {
        for kind in Creature.Kind.allCases where Creature.followsPaths(kind) {
            for isClimbing in [true, false] {
                let (start, goal) = isClimbing ? (CellPosition(x: 50, y: 0), CellPosition(x: 90, y: 1))
                    : (CellPosition(x: 76, y: 1), CellPosition(x: 30, y: 0))
                var creature = Creature(id: 1, kind: kind, position: start)
                creature.state = .chase
                _ = creature.requestPath(to: goal, worldTick: 1)
                creature.receivePath(PathResult(requesterId: 1, status: .found,
                                                path: [CellPosition(x: start.x, y: 4), CellPosition(x: goal.x, y: 4)],
                                                totalCost: 0, expandedNodes: 0))
                XCTAssertEqual(crossTheLedge(creature, lead: isClimbing ? 12 : -12), species(for: kind).width,
                               "\(kind) \(isClimbing ? "up" : "down")")
            }
        }
    }

    /// A caster backs away from its target over a ledge in the same way.
    func testACasterGlidesOverALedgeWhileBackingAway() {
        for kind in Creature.Kind.allCases where species(for: kind).attackMode == .caster {
            for isClimbing in [true, false] {
                var creature = Creature(id: 1, kind: kind, position: CellPosition(x: isClimbing ? 50 : 76, y: isClimbing ? 0 : 1))
                creature.state = .chase
                XCTAssertEqual(crossTheLedge(creature, lead: isClimbing ? -6 : 6), species(for: kind).width,
                               "\(kind) \(isClimbing ? "up" : "down")")
            }
        }
    }

    /// Attacking does not glide, except for casters: a strike out of a step just
    /// begun covers the rest of that step at once, on top of the lunge.
    func testAStrikeOutOfAStepJumpsByThatStepAndTheLunge() {
        for kind in Self.jointedKinds {
            let entry = species(for: kind)
            for velocity in [SIMD2<Int32>(1, 0), SIMD2(Int32(entry.width), 1)] {
                for step in 0..<256 {
                    var chasing = Support.creature(kind, .chase, at: CellPosition(x: step, y: 10))
                    (chasing.velocity, chasing.phase) = (velocity, step * entry.moveInterval)
                    var striking = chasing
                    (striking.state, striking.stateTicks, striking.phase) = (.attack, 0, chasing.phase + 1)
                    let origin = Support.figureOrigin(striking)
                    if entry.attackMode != .caster {
                        XCTAssertEqual(origin, CreatureAnatomy.boxOrigin(of: kind, at: striking.position), "\(kind)")
                    }
                    let glide = origin - Support.figureOrigin(chasing)
                    let moves = zip(Support.pose(chasing), Support.pose(striking)).map { $1 - $0 - glide }
                        .map { max(abs($0.x), abs($0.y)) }
                    XCTAssertLessThanOrEqual(moves[0], 192, "\(kind) body, step \(step) of \(velocity)")
                    XCTAssertLessThanOrEqual(moves.max() ?? 0, 832, "\(kind) limbs, step \(step) of \(velocity)")
                }
            }
        }
    }

    /// `velocity` outlives the step it describes; the figure must not take it twice.
    func testAnOldStepIsNotShownAgain() {
        for kind in Self.jointedKinds {
            var creature = Support.creature(kind, .idle)
            (creature.velocity, creature.phase) = (SIMD2(1, 0), 1)
            XCTAssertEqual(Support.figureOrigin(creature), CreatureAnatomy.boxOrigin(of: kind, at: creature.position),
                           "\(kind) resting")
            creature.state = .chase
            creature.statuses.apply(StatusEffect(status: .frozen, remainingTicks: 50, source: .materialIce, potency: 0))
            XCTAssertEqual(Support.figureOrigin(creature), CreatureAnatomy.boxOrigin(of: kind, at: creature.position),
                           "\(kind) frozen")
        }
    }

    // MARK: - States

    func testStatesLookDifferent() {
        for kind in Self.jointedKinds {
            let anatomy = CreatureAnatomy.anatomy(for: kind)
            var windingUp = Support.creature(kind, .windingUp)
            windingUp.windUpRemaining = 1
            var flinching = Support.creature(kind)
            flinching.hitFlashTicksRemaining = Creature.hitFlashDurationTicks
            let figures = [("idle", Support.creature(kind)), ("winding up", windingUp),
                           ("attacking", Support.creature(kind, .attack)), ("flinching", flinching),
                           ("fleeing", Support.creature(kind, .fleeing))]
                .map { ($0.0, CreatureSilhouette(Support.localPose($0.1), anatomy)) }
            for first in figures.indices {
                for second in figures.indices where second > first {
                    let overlap = figures[first].1.overlap(with: figures[second].1)
                    XCTAssertLessThan(overlap, 0.85, "\(kind): \(figures[first].0) and \(figures[second].0)")
                }
            }
        }
    }

    func testWindUpBuildsUntilTheAttack() {
        for kind in Self.jointedKinds where species(for: kind).windUpTicks > 2 {
            let ticks = species(for: kind).windUpTicks
            var creature = Support.creature(kind, .windingUp)
            func distanceFromRest(_ remaining: Int) -> Double {
                creature.windUpRemaining = remaining
                return zip(Support.localPose(creature), Support.localPose(Support.creature(kind)))
                    .map { RagdollGeometry.distance($0, $1) }.reduce(0, +)
            }
            let (early, middle, late) = (distanceFromRest(ticks), distanceFromRest((ticks + 1) / 2), distanceFromRest(1))
            XCTAssertLessThan(early, middle, "\(kind)")
            XCTAssertLessThan(middle, late, "\(kind)")
        }
    }

    // MARK: - Worms

    func testAWormFollowsItsSegments() {
        for kind in Self.wormKinds {
            var moved = false
            run(kind, ticks: 600, target: CellPosition(x: 20, y: 0), ground: { _ in .sand }) { before, after in
                moved = moved || before.position != after.position
                guard let segments = after.segmentedBody?.segments else { return XCTFail("\(kind) has no segments") }
                let centers = segments.map { FixedPoint(x: Int32(256 * $0.position.x + 128), y: Int32(256 * $0.position.y + 128)) }
                XCTAssertEqual(Support.pose(after), centers, "\(kind)")
            }
            XCTAssertTrue(moved, "\(kind) never moved")
        }
    }

    func testAShortenedWormKeepsItsSpareJointsOnItsLastSegment() throws {
        for kind in Self.wormKinds {
            var creature = Support.creature(kind)
            let segments = try XCTUnwrap(creature.segmentedBody).segments
            creature.segmentedBody = Creature.SegmentedBody(segments: Array(segments.prefix(2)))
            let pose = Support.pose(creature)
            XCTAssertNotEqual(pose[0], pose[1], "\(kind)")
            XCTAssertTrue(pose.dropFirst().allSatisfy { $0 == pose[1] }, "\(kind)")
        }
    }
}
