import XCTest
@testable import SimulationCore

/// `CreatureMotion.settle` raises a figure by another rule while its feet hold
/// the ground than in a hit or a hop. The body must not pop where the rule changes.
final class CreatureSettleStepTests: XCTestCase {
    private typealias Support = CreaturePoseSupport

    /// The most a hit may move the root on one tick, in Q8: half a cell, two
    /// picture pixels. The feet are on the ground with the hit and without it, so
    /// a larger move shows as the body popping up or down.
    private static let hitBound = 128

    /// The same for a hop that comes down, between two ticks: one picture pixel.
    private static let landingBound = 64

    private struct Worst {
        var step = 0
        var label = ""

        mutating func record(_ before: Creature, _ after: Creature) {
            let from = Int(Support.localPose(before)[0].y), to = Int(Support.localPose(after)[0].y)
            guard abs(to - from) > step else { return }
            step = abs(to - from)
            label = "\(before.state) state tick \(before.stateTicks) phase \(before.phase) "
                + "movement phase \(before.movementPhase) velocity \(before.velocity.x) x \(before.position.x) "
                + "facing \(before.direction) wind-up \(before.windUpRemaining): \(from) to \(to)"
        }
    }

    /// Only a coward flees. The worms lie on their trail and are not raised.
    private func states(of entry: CreatureSpecies) -> [Creature.State] {
        Creature.State.allCases.filter { state in
            switch state {
            case .idle, .wander, .chase, .attack: true
            case .windingUp: entry.windUpTicks > 0
            case .fleeing: entry.attackMode == .cowardFlee
            case .dead: false
            }
        }
    }

    /// `kind` in every state it can be in: early and late in it, at every phase,
    /// across one stride of the walk, standing or with the velocity of its last
    /// step, which stays through a change of state.
    private func forEachCreature(_ kind: Creature.Kind, _ body: (Creature) -> Void) {
        let entry = species(for: kind)
        let cells = (Support.anatomy(kind).manner.stride + 255) / 256
        for state in states(of: entry) {
            // A wind-up counts down as the state ticks count up.
            var times = [0, 1, 3, 4, 7, 40].map { (state: $0, windUp: 0) }
            if state == .windingUp {
                let length = entry.windUpTicks
                times = (0..<length).map { (state: $0, windUp: length - $0) }
            }
            for direction in [1, -1] {
                for x in 40..<(40 + cells) {
                    var creature = Support.creature(kind, state, direction: direction,
                                                    at: CellPosition(x: x, y: 10))
                    for (stateTicks, windUp) in times {
                        for velocity in [0, Int32(direction)] {
                            for phase in 0..<256 {
                                (creature.stateTicks, creature.phase) = (stateTicks, phase)
                                (creature.windUpRemaining, creature.velocity) = (windUp, SIMD2(velocity, 0))
                                body(creature)
                            }
                        }
                    }
                }
            }
        }
    }

    /// The same hopper on the tick its hop comes down: the last step of the arc
    /// carries it a column on and leaves its height as it was.
    private func landing(of airborne: Creature) -> Creature {
        var landed = airborne
        landed.phase += 1
        landed.stateTicks += 1
        landed.position = CellPosition(x: landed.position.x + landed.direction, y: landed.position.y)
        (landed.velocity, landed.movementPhase) = (SIMD2(Int32(landed.direction), 0), 0)
        return landed
    }

    private func kinds(_ isIncluded: (CreatureBodyPlan) -> Bool) -> [Creature.Kind] {
        Creature.Kind.allCases.filter { isIncluded(Support.anatomy($0).plan) }
    }

    /// Both sides are one creature on one tick, so nothing but the hit differs:
    /// neither the animation's own progress nor a step.
    func testTheEndOfAHitMovesTheBodyByABoundedHeight() {
        for kind in kinds({ $0 != .worm }) {
            let entry = species(for: kind)
            let isHopper = Support.anatomy(kind).plan == .hopper
            var worst = Worst()
            forEachCreature(kind) { creature in
                for movementPhase in isHopper ? 0..<entry.moveInterval : 0..<1 {
                    var hit = creature
                    (hit.movementPhase, hit.hitFlashTicksRemaining) = (movementPhase, 1)
                    var after = hit
                    after.hitFlashTicksRemaining = 0
                    worst.record(hit, after)
                }
            }
            XCTAssertLessThanOrEqual(worst.step, Self.hitBound, "\(kind) \(worst.label)")
        }
    }

    func testALandingMovesTheBodyByABoundedHeight() {
        let hoppers = kinds { $0 == .hopper }
        XCTAssertFalse(hoppers.isEmpty)
        for kind in hoppers {
            let interval = species(for: kind).moveInterval
            var worst = Worst()
            forEachCreature(kind) { creature in
                // A hop comes down only in a state that moves, on a tick of the
                // species' cadence.
                guard CreatureMotion.isMoving(creature.state), (creature.phase + 1) % interval == 0 else { return }
                var airborne = creature
                airborne.movementPhase = -1
                // The step before it was on the way down.
                airborne.velocity = SIMD2(Int32(airborne.direction), -1)
                worst.record(airborne, landing(of: airborne))
            }
            XCTAssertLessThanOrEqual(worst.step, Self.landingBound, "\(kind) \(worst.label)")
        }
    }
}
