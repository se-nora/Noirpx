@testable import SandboxScenarios
@testable import SimulationCore
import XCTest

/// The `witch-loose-parts` showcase: a current and then a blast that misses her
/// move the witch's hem by a cell within the time box, and no driven joint.
final class WitchLoosePartsTests: XCTestCase {
    /// The run after `tick` steps.
    private struct Moment {
        let tick: Int
        let body: WitchBody
        let character: FixtureCharacter
        let health: Int
        /// The liquid velocity at each of `looseJoints`.
        let flow: [FlowVelocity]

        func position(_ joint: WitchRig.Joint) -> FixedPoint { body.positions[joint.rawValue] }
    }

    /// Completed ticks at which the advertised events happen.
    private struct Events: Equatable {
        var flowStarts = 0
        /// The first tick the current holds her hem a cell to the left.
        var trails = 0
        var flowStops = 0
        /// The first tick from which no loose joint moves until the blast.
        var hangsStill = 0
        var blast = 0
        /// The first tick the blast holds her hem a cell to the left.
        var hit = 0
        /// The last tick on which a loose joint moved.
        var lastMoved = 0
    }

    /// The events the duration rationale names.
    private static let measured = Events(flowStarts: 11, trails: 17, flowStops: 47, hangsStill: 59,
                                         blast: 61, hit: 63, lastMoved: 78)
    private static let looseJoints: [WitchRig.Joint] = [.hatTip, .hairTip, .hemFront, .hemBack]
    private static let hem: [WitchRig.Joint] = [.hemFront, .hemBack]
    /// One cell, and the step a joint has to exceed to be seen moving, in Q8.
    private static let cell: Int64 = 256
    private static let visibleStep: Int64 = 16

    private static var blastInputTick: Int {
        SandboxScenario.witchLooseParts.inputs.first {
            if case .paintedBlast = $0.action { return true }
            return false
        }?.tick ?? 0
    }

    private func play(respondsToWorld: Bool) throws -> [Moment] {
        var runner = try SandboxRunner(scenario: .witchLooseParts)
        runner.run.witchBody.respondsToWorld = respondsToWorld
        var moments = [moment(runner)]
        while !runner.isFinished {
            try runner.step()
            XCTAssertEqual(runner.run.outcome, .playing, "tick \(runner.tick)")
            moments.append(moment(runner))
        }
        return moments
    }

    private func moment(_ runner: SandboxRunner) -> Moment {
        let body = runner.run.witchBody
        let flow = Self.looseJoints.map { joint -> FlowVelocity in
            let position = body.positions[joint.rawValue]
            return runner.run.simulation.liquidVelocity(at: CellPosition(x: Int(position.x) >> 8,
                                                                         y: Int(position.y) >> 8))
        }
        return Moment(tick: runner.tick, body: body, character: runner.run.character,
                      health: runner.run.health, flow: flow)
    }

    private func isFlowing(_ moment: Moment) -> Bool {
        moment.flow.contains { $0 != .zero }
    }

    /// Whether the response holds a corner of her hem a cell left of where it hangs without one.
    private func isHemHeldLeft(_ on: Moment, _ off: Moment) -> Bool {
        Self.hem.contains { RagdollVector(from: off.position($0), to: on.position($0)).x <= -Self.cell }
    }

    private func events(_ on: [Moment], _ off: [Moment]) throws -> Events {
        var events = Events()
        events.blast = Self.blastInputTick + 1
        let current = on.indices.filter { $0 < events.blast }
        let blast = on.indices.filter { $0 >= events.blast }
        events.flowStarts = try XCTUnwrap(current.first { isFlowing(on[$0]) })
        events.flowStops = try XCTUnwrap(current.last { isFlowing(on[$0]) })
        events.trails = try XCTUnwrap(current.first { isHemHeldLeft(on[$0], off[$0]) })
        events.hit = try XCTUnwrap(blast.first { isHemHeldLeft(on[$0], off[$0]) })
        let moving = on.indices.dropFirst().filter { index in
            Self.looseJoints.contains {
                RagdollVector(from: on[index - 1].position($0), to: on[index].position($0)).length > Self.visibleStep
            }
        }
        events.hangsStill = try XCTUnwrap(moving.last { $0 < events.blast }) + 1
        events.lastMoved = try XCTUnwrap(moving.last)
        return events
    }

    func testTheCurrentAndTheBlastMoveHerHemInTheTimeBox() throws {
        let on = try play(respondsToWorld: true), off = try play(respondsToWorld: false)
        let events = try events(on, off)
        XCTAssertEqual(events, Self.measured)
        XCTAssertEqual(SandboxScenario.witchLooseParts.durationTicks,
                       (Self.measured.lastMoved + 8 + 1) / 2 * 2, "no idle tail")

        // The blast meets her hanging where she would without the current.
        let before = on[Self.blastInputTick], undisturbed = off[Self.blastInputTick]
        XCTAssertFalse(isFlowing(before), "\(before.flow)")
        for joint in Self.looseJoints {
            let distance = RagdollVector(from: undisturbed.position(joint), to: before.position(joint)).length
            XCTAssertLessThanOrEqual(distance, 64, "\(joint)")
        }

        for (moved, held) in zip(on, off) {
            for joint in WitchRig.drivenJoints {
                XCTAssertEqual(moved.position(joint), held.position(joint), "tick \(moved.tick) \(joint)")
            }
            XCTAssertEqual(moved.character.position, held.character.position, "tick \(moved.tick)")
            XCTAssertTrue(moved.body.isHatWorn, "tick \(moved.tick)")
            XCTAssertEqual(moved.health, on[0].health, "tick \(moved.tick)")
        }
    }

    func testTheResponseLeavesTheFingerprintUnchanged() throws {
        var on = try SandboxRunner(scenario: .witchLooseParts)
        var off = try SandboxRunner(scenario: .witchLooseParts)
        off.run.witchBody.respondsToWorld = false
        while !on.isFinished {
            try on.step()
            try off.step()
        }
        XCTAssertNotEqual(on.run.witchBody.positions, off.run.witchBody.positions)
        XCTAssertEqual(on.fingerprint, off.fingerprint)
    }
}
