import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// The drawn figure eases into an attack over three ticks, from the last
/// published pose, while the simulation's pose changes at once.
final class CreatureAttackEaseTests: XCTestCase {
    private typealias Tracking = CreatureAnimationTracking
    private static let entry: UInt64 = 100
    /// A walker and a hopper.
    private static let kinds: [Creature.Kind] = [.crawler, .bounder]

    // MARK: - Weights

    func testAnAttackOutOfAnUnfinishedStepEasesEveryJoint() {
        for kind in Self.kinds {
            let before = chasing(kind, stepAge: 2)
            let unfinished = CreatureFigureFixture.pose(before)[0].x
                - CreatureFigureFixture.pose(attacking(after: before))[0].x
            XCTAssertLessThan(unfinished, -64, "\(kind): the attack covers the rest of the step at once")
            assertEases(from: before, to: attacking(after: before))
        }
    }

    func testAnAttackOnTheTickOfAStepEasesEveryJoint() {
        for kind in Self.kinds {
            let before = chasing(kind, stepAge: species(for: kind).moveInterval - 1)
            var attack = attacking(after: before)
            attack.position = CellPosition(x: before.position.x + 1, y: before.position.y)
            assertEases(from: before, to: attack)
        }
    }

    func testARepeatedTickChangesNothing() {
        let before = chasing(.crawler, stepAge: 2)
        let attack = attacking(after: before)
        var tracking = Tracking()
        _ = joints(before, Self.entry - 1, &tracking)
        for tick in Self.entry...Self.entry + 3 {
            let first = joints(attack, tick, &tracking)
            let once = tracking
            for _ in 0..<5 { XCTAssertEqual(joints(attack, tick, &tracking), first, "tick \(tick)") }
            XCTAssertEqual(tracking, once)
        }
    }

    /// A tick that was never built is not made up for.
    func testTheTickDecidesTheWeightAndNotTheNumberOfUpdates() {
        let before = chasing(.crawler, stepAge: 2)
        let attack = attacking(after: before)
        var tracking = Tracking()
        let last = joints(before, Self.entry - 1, &tracking)
        _ = joints(attack, Self.entry, &tracking)
        XCTAssertEqual(joints(attack, Self.entry + 2, &tracking),
                       eased(from: last, to: CreatureFigureFixture.pose(attack), quarters: 1))
    }

    func testHalfwayIsTheMidpointOfTwoPublishedPoses() {
        for kind in Self.kinds {
            let before = chasing(kind, stepAge: 2)
            let attack = attacking(after: before)
            var tracking = Tracking()
            var previous = CreatureFigureFixture.frame([before], tick: Self.entry - 1, tracking: &tracking)
            for tick in Self.entry...Self.entry + 3 {
                let current = CreatureFigureFixture.frame([attack], tick: tick, tracking: &tracking)
                let drawn = current.drawnCreatures(previous: previous, alpha: 0.5)[0].joints
                for (index, joint) in drawn.enumerated() {
                    let from = previous.creatures[0].joints[index], to = current.creatures[0].joints[index]
                    XCTAssertLessThanOrEqual(abs(2 * joint.x - from.x - to.x), 1, "\(kind) joint \(index)")
                    XCTAssertLessThanOrEqual(abs(2 * joint.y - from.y - to.y), 1, "\(kind) joint \(index)")
                }
                previous = current
            }
        }
    }

    // MARK: - No ease

    func testARootOffsetOverTheCapDrawsTheCurrentPose() {
        for kind in Self.kinds {
            let box = species(for: kind)
            let before = chasing(kind, stepAge: 0, velocity: .zero)
            let shift = CreatureFigureFixture.pose(attacking(after: before))[0] - CreatureFigureFixture.pose(before)[0]
            let limits = (x: 256 * (box.width + 1 + box.height), y: 256 * (2 + box.height))
            // The furthest whole cells at which the root is still within the cap.
            let columns = (limits.x - Int(shift.x)) / 256, rows = (limits.y - Int(shift.y)) / 256
            for (x, y, isEased) in [(columns, 0, true), (columns + 1, 0, false), (0, rows, true), (0, rows + 1, false)] {
                var attack = attacking(after: before)
                attack.position = CellPosition(x: before.position.x + x, y: before.position.y + y)
                var tracking = Tracking()
                let last = joints(before, Self.entry - 1, &tracking)
                let pose = CreatureFigureFixture.pose(attack)
                XCTAssertEqual(joints(attack, Self.entry, &tracking),
                               isEased ? eased(from: last, to: pose, quarters: 3) : pose, "\(kind) by \(x), \(y)")
            }
        }
    }

    func testATurnAtTheEntryDrawsTheCurrentPose() {
        for kind in Self.kinds {
            let before = chasing(kind, stepAge: 2)
            var attack = attacking(after: before)
            attack.direction = -1
            var tracking = Tracking()
            _ = joints(before, Self.entry - 1, &tracking)
            for tick in Self.entry...Self.entry + 1 {
                XCTAssertEqual(joints(attack, tick, &tracking), CreatureFigureFixture.pose(attack), "\(kind)")
            }
        }
    }

    func testATurnDuringTheEaseDropsTheRestOfIt() {
        let before = chasing(.hexmage, stepAge: 2)
        var attack = attacking(after: before)
        var tracking = Tracking()
        _ = joints(before, Self.entry - 1, &tracking)
        XCTAssertNotEqual(joints(attack, Self.entry, &tracking), CreatureFigureFixture.pose(attack))
        for (tick, direction) in [(Self.entry + 1, -1), (Self.entry + 2, 1)] {
            attack.direction = direction
            XCTAssertEqual(joints(attack, tick, &tracking), CreatureFigureFixture.pose(attack), "tick \(tick)")
        }
    }

    func testLeavingTheAttackEndsTheEase() {
        let before = chasing(.crawler, stepAge: 2)
        let attack = attacking(after: before)
        var tracking = Tracking()
        _ = joints(before, Self.entry - 1, &tracking)
        _ = joints(attack, Self.entry, &tracking)
        let last = joints(before, Self.entry + 1, &tracking)
        XCTAssertEqual(last, CreatureFigureFixture.pose(before))
        XCTAssertEqual(joints(attack, Self.entry + 2, &tracking),
                       eased(from: last, to: CreatureFigureFixture.pose(attack), quarters: 3), "a new attack")
    }

    func testAWormAndANewcomerAreNotEased() {
        let worm = Creature(id: 1, kind: .smallWorm, position: CellPosition(x: 40, y: 10))
        var biting = Creature(id: 1, kind: .smallWorm, position: CellPosition(x: 41, y: 10))
        biting.state = .attack
        var tracking = Tracking()
        _ = joints(worm, Self.entry - 1, &tracking)
        XCTAssertEqual(joints(biting, Self.entry, &tracking), CreatureFigureFixture.pose(biting))

        let attack = attacking(after: chasing(.crawler, stepAge: 2))
        var empty = Tracking()
        for tick in Self.entry...Self.entry + 1 {
            XCTAssertEqual(joints(attack, tick, &empty), CreatureFigureFixture.pose(attack))
        }
    }

    func testAWoundUpAttackerEasesOutOfItsWindUp() {
        var before = chasing(.crawler, stepAge: 0, velocity: .zero)
        before.state = .windingUp
        assertEases(from: before, to: attacking(after: before))
    }

    func testDepartedCreaturesAreForgotten() {
        let before = chasing(.crawler, stepAge: 2)
        let attack = attacking(after: before)
        var tracking = Tracking()
        _ = joints(before, Self.entry - 2, &tracking)
        XCTAssertEqual(Array(tracking.figures.keys), [1])
        _ = CreatureFigureFixture.frame([], tick: Self.entry - 1, tracking: &tracking)
        XCTAssertTrue(tracking.figures.isEmpty)
        XCTAssertEqual(joints(attack, Self.entry, &tracking), CreatureFigureFixture.pose(attack))
    }

    // MARK: - Helpers

    /// A creature that took a step to the right `stepAge` ticks ago.
    private func chasing(_ kind: Creature.Kind, stepAge: Int, velocity: SIMD2<Int32> = SIMD2(1, 0)) -> Creature {
        var creature = Creature(id: 1, kind: kind, position: CellPosition(x: 40, y: 10), direction: 1)
        creature.state = .chase
        creature.stateTicks = 40
        creature.velocity = velocity
        creature.phase = 20 * species(for: kind).moveInterval + stepAge
        return creature
    }

    /// `creature` a tick later, in body contact.
    private func attacking(after creature: Creature) -> Creature {
        var attack = creature
        attack.state = .attack
        attack.stateTicks = 0
        attack.phase += 1
        return attack
    }

    private func joints(_ creature: Creature, _ tick: UInt64, _ tracking: inout Tracking) -> [FixedPoint] {
        CreatureFigureFixture.frame([creature], tick: tick, tracking: &tracking).creatures[0].joints
    }

    /// `pose` with `quarters` quarters of the way back to `last`, joint by joint.
    private func eased(from last: [FixedPoint], to pose: [FixedPoint], quarters: Int32) -> [FixedPoint] {
        zip(last, pose).map {
            FixedPoint(x: $1.x + ($0.x - $1.x) * quarters / 4, y: $1.y + ($0.y - $1.y) * quarters / 4)
        }
    }

    /// The attack goes on and its pose with it; the offsets stay those of the entry.
    private func assertEases(from before: Creature, to entry: Creature, line: UInt = #line) {
        var tracking = Tracking()
        let last = joints(before, Self.entry - 1, &tracking)
        XCTAssertEqual(last, CreatureFigureFixture.pose(before), "\(before.kind)", line: line)
        let entryPose = CreatureFigureFixture.pose(entry)
        XCTAssertNotEqual(last[0], entryPose[0], "\(before.kind): the root moves too", line: line)
        var attack = entry
        for (age, quarters) in [Int32(3), 2, 1, 0, 0].enumerated() {
            let pose = CreatureFigureFixture.pose(attack)
            let expected = zip(pose, zip(last, entryPose)).map { joint, ends in
                FixedPoint(x: joint.x + (ends.0.x - ends.1.x) * quarters / 4,
                           y: joint.y + (ends.0.y - ends.1.y) * quarters / 4)
            }
            XCTAssertEqual(joints(attack, Self.entry + UInt64(age), &tracking), expected,
                           "\(before.kind), \(age) ticks after the entry", line: line)
            attack.phase += 1
            attack.stateTicks += 1
        }
    }
}
