@testable import CaptureComparison
import GamePresentation
@testable import SandboxScenarios
import SimulationCore
import XCTest

/// The `witch-walk-step-jump` showcase: the published `witchBody` walks, steps
/// up, jumps and lands within the time box, without a slip, pop or placement anew.
final class WitchWalkStepJumpTests: XCTestCase {
    /// The character and her body after `tick` steps.
    private struct Moment {
        let tick: Int
        let character: FixtureCharacter
        let body: WitchBody
        let hasJumpInput: Bool

        var box: FixedPoint { WitchRig.boxOrigin(at: character.position) }

        func joint(_ joint: WitchRig.Joint) -> FixedPoint { body.positions[joint.rawValue] }

        /// Her joints relative to her box.
        var pose: [SIMD2<Int32>] { body.positions.map { SIMD2($0.x - box.x, $0.y - box.y) } }
    }

    /// Completed ticks at which the advertised events happen.
    private struct Events: Equatable {
        var start = 0
        var stepUp = 0
        var enterDark = 0
        /// The three-cell step, the highest she walks up.
        var highStep = 0
        var takeoff = 0
        var apex = 0
        var landing = 0
        var stop = 0
        /// The last tick on which a foot moved.
        var settled = 0
    }

    /// The events the duration rationale names.
    private static let measured = Events(start: 9, stepUp: 38, enterDark: 62, highStep: 68, takeoff: 79, apex: 89,
                                         landing: 103, stop: 111, settled: 114)
    private static let ankles: [WitchRig.Joint] = [.footNear, .footFar]
    /// World x at which the lit passage opens into the dark hall.
    private static let middle = 60
    /// Height of a planted ankle over her box.
    private static let ankleRest = WitchRig.scaled(128)

    private func play() throws -> [Moment] {
        let scenario = SandboxScenario.witchWalkStepJump
        let jumpTicks = Set(scenario.inputs.filter { $0.action == .jump }.map(\.tick))
        var runner = try SandboxRunner(scenario: scenario)
        var moments = [Moment(tick: 0, character: runner.run.character, body: runner.run.witchBody, hasJumpInput: false)]
        while !runner.isFinished {
            let hasJumpInput = jumpTicks.contains(runner.tick)
            try runner.step()
            XCTAssertEqual(runner.run.outcome, .playing, "tick \(runner.tick)")
            XCTAssertEqual(runner.run.health, runner.run.maxHealth, "tick \(runner.tick)")
            moments.append(Moment(tick: runner.tick, character: runner.run.character, body: runner.run.witchBody,
                                  hasJumpInput: hasJumpInput))
        }
        return moments
    }

    private func pairs(_ moments: [Moment]) -> [(before: Moment, after: Moment)] {
        zip(moments, moments.dropFirst()).map { ($0, $1) }
    }

    private func events(_ moments: [Moment]) -> Events {
        var events = Events()
        for (before, after) in pairs(moments) {
            let dx = after.character.position.x - before.character.position.x
            let dy = after.character.position.y - before.character.position.y
            if dx != 0, events.start == 0 { events.start = after.tick }
            if dx != 0, dy == 1, before.character.grounded, after.character.grounded { events.stepUp = after.tick }
            if dx != 0, dy == 3, before.character.grounded, after.character.grounded { events.highStep = after.tick }
            if after.character.position.x == Self.middle, dx != 0 { events.enterDark = after.tick }
            if before.character.grounded, !after.character.grounded { events.takeoff = after.tick }
            if !after.character.grounded, dy > 0 { events.apex = after.tick }
            if !before.character.grounded, after.character.grounded, events.takeoff > 0 { events.landing = after.tick }
            if dx == 0, events.landing > 0, events.stop == 0 { events.stop = after.tick }
            if Self.ankles.contains(where: { before.joint($0) != after.joint($0) }) { events.settled = after.tick }
        }
        return events
    }

    /// The largest distance along one axis between a joint of two poses.
    private func difference(_ first: Moment, _ second: Moment) -> Int32 {
        zip(first.pose, second.pose).map { max(abs($0.x - $1.x), abs($0.y - $1.y)) }.max() ?? 0
    }

    func testAdvertisedEventsHappenAtTheTicksTheRationaleNames() throws {
        let moments = try play()
        let events = events(moments)
        XCTAssertEqual(events, Self.measured)
        XCTAssertEqual(SandboxScenario.witchWalkStepJump.durationTicks, Self.measured.settled + 8, "no idle tail")

        let steps = pairs(moments).filter {
            $0.before.character.grounded && $0.after.character.grounded
                && $0.after.character.position.x == $0.before.character.position.x + 1
        }
        XCTAssertGreaterThanOrEqual(steps.filter { $0.after.character.position.x < Self.middle }.count, 40, "lit walk")
        XCTAssertGreaterThanOrEqual(steps.filter { $0.before.character.position.x >= Self.middle }.count, 12, "dark walk")

        let stepUp = moments[events.stepUp]
        XCTAssertLessThan(stepUp.character.position.x, Self.middle)
        XCTAssertFalse(moments[...events.stepUp].contains(where: \.hasJumpInput), "she climbs without a jump input")
        XCTAssertEqual(stepUp.character.position.y, moments[events.stepUp - 1].character.position.y + 1)

        XCTAssertGreaterThanOrEqual(events.stepUp - events.start, 28, "a whole gait cycle before the first step")

        let highStep = moments[events.highStep]
        XCTAssertGreaterThan(highStep.character.position.x, Self.middle)
        XCTAssertFalse(moments[...events.highStep].contains(where: \.hasJumpInput), "she climbs without a jump input")
        XCTAssertEqual(highStep.character.position.y, moments[events.highStep - 1].character.position.y + 3)

        let air = pairs(moments).filter { $0.after.tick >= events.takeoff && $0.after.tick < events.landing }
        XCTAssertTrue(air.allSatisfy { !$0.after.character.grounded && $0.before.character.position.x >= Self.middle })
        XCTAssertTrue(air.contains { $0.after.character.position.y > $0.before.character.position.y }, "rise")
        XCTAssertTrue(air.contains { $0.after.character.position.y < $0.before.character.position.y }, "fall")
    }

    func testBodyIsNeverPlacedAnewAndKeepsFacingRight() throws {
        let moments = try play()
        for moment in moments {
            XCTAssertEqual(moment.body.discontinuityCount, moments[0].body.discontinuityCount, "tick \(moment.tick)")
            XCTAssertNil(moment.body.lastError, "tick \(moment.tick)")
            XCTAssertEqual(moment.body.facing, .right, "tick \(moment.tick)")
        }
    }

    func testRiseFallAndIdlePosesDiffer() throws {
        let moments = try play()
        let events = events(moments)
        let idle = moments[events.start - 1]
        // Eight ticks after takeoff and the last tick before landing are past the
        // blend into each pose.
        let rise = moments[events.takeoff + 8]
        let fall = moments[events.landing - 1]
        XCTAssertGreaterThan(difference(rise, idle), 256)
        XCTAssertGreaterThan(difference(fall, idle), 256)
        XCTAssertGreaterThan(difference(rise, fall), 256)
    }

    func testPlantedFootDoesNotSlide() throws {
        let moments = try play()
        let events = events(moments)
        var checked: [WitchRig.Joint: Int] = [:]
        for (before, after) in pairs(moments) {
            let settling = [events.start, events.landing].contains { ($0...$0 + 6).contains(after.tick) }
            guard !settling, after.tick != events.stepUp, after.tick != events.highStep,
                  before.character.grounded, after.character.grounded, before.body.facing == after.body.facing,
                  after.character.position.x == before.character.position.x + 1 else { continue }
            for ankle in Self.ankles where before.joint(ankle).y == before.box.y + Self.ankleRest
                && after.joint(ankle).y == after.box.y + Self.ankleRest {
                let slide = abs(after.joint(ankle).x - before.joint(ankle).x)
                XCTAssertLessThanOrEqual(slide, 2, "\(ankle) at tick \(after.tick)")
                checked[ankle, default: 0] += 1
            }
        }
        XCTAssertGreaterThanOrEqual(checked.values.reduce(0, +), 20, "\(checked)")
        XCTAssertEqual(checked.count, 2, "both ankles were planted: \(checked)")
    }

    /// The knees take a one-cell step almost whole. They bend only so far, so a
    /// three-cell step lifts the root too, by at least a cell less than the box,
    /// and the feet stay with the box.
    func testStepUpDoesNotPop() throws {
        let moments = try play()
        let events = events(moments)
        let lowStep = (tick: events.stepUp, root: Int32(128), ankle: Int32(544), rootAfter: Int32(128))
        let highStep = (tick: events.highStep, root: Int32(2 * 256), ankle: Int32(3 * 256), rootAfter: WitchRig.scaled(128))
        for (step, rootLimit, ankleLimit, rootLimitAfter) in [lowStep, highStep] {
            for tick in (step - 6)...step {
                XCTAssertTrue(moments[tick - 1].character.grounded && moments[tick].character.grounded, "a landing at tick \(tick)")
            }
            for tick in step...min(step + 7, events.takeoff - 1) {
                let before = moments[tick - 1], after = moments[tick]
                let root = abs(after.joint(.root).y - before.joint(.root).y)
                XCTAssertLessThanOrEqual(root, tick == step ? rootLimit : rootLimitAfter, "root at tick \(tick)")
                let limit: Int32 = tick == step ? ankleLimit : 288
                for ankle in Self.ankles {
                    let moved = abs(after.joint(ankle).y - before.joint(ankle).y)
                    XCTAssertLessThanOrEqual(moved, limit, "\(ankle) at tick \(tick)")
                }
            }
        }
    }

    func testEmittingMaterialLightsHerInTheFirstHalfOnly() throws {
        let scenario = SandboxScenario.witchWalkStepJump
        let cave = try XCTUnwrap(scenario.cave)
        let viewport = try XCTUnwrap(ScenarioRender.caveViewport(cave, width: ScenarioCommand.defaultWidth,
                                                                 height: ScenarioCommand.defaultHeight))
        let topRow = viewport.center.y + viewport.rows / 2 - 1
        let leftColumn = viewport.center.x - viewport.columns / 2
        var runner = try SandboxRunner(scenario: scenario)
        while !runner.isFinished {
            try runner.step()
            let x = runner.run.character.position.x
            // Lit up to the end of the veins, dark from the hall on.
            guard x <= 45 || x >= Self.middle, runner.tick % 8 == 0 else { continue }
            let snapshot = runner.run.simulation.snapshot
            let sources = ScenarioRender.renderFrame(snapshot: snapshot, character: runner.run.character, witch: nil,
                                                     creatures: runner.run.creatures).lightSources
            let map = LightingPass.lightMap(lightSources: sources.filter { $0.type != .player && $0.type != .ambient },
                                            snapshot: snapshot, viewport: viewport)
            let brightest = runner.run.character.bodyCells.map { cell in
                Int(map[((topRow - cell.y) * viewport.columns + cell.x - leftColumn) * 4])
            }.max() ?? 0
            if x < Self.middle {
                XCTAssertGreaterThan(brightest, 25, "lit at tick \(runner.tick)")
            } else {
                XCTAssertEqual(brightest, 0, "dark at tick \(runner.tick)")
            }
        }
    }
}
