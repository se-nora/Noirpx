import GamePresentation
import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// Following a character creates no array while nothing else holds the body.
final class WitchBodyAllocationTests: XCTestCase {
    private static func character(_ x: Int, _ y: Int, grounded: Bool, verticalVelocity: Int) -> FixtureCharacter {
        FixtureCharacter(position: CellPosition(x: x, y: y), grounded: grounded,
                         verticalVelocity: verticalVelocity, verticalRemainder: 0)
    }

    /// Walks right, turns, walks left and jumps, twice.
    private static func script() -> [FixtureCharacter] {
        var states = [character(0, 40, grounded: true, verticalVelocity: 0)]
        for _ in 0..<2 {
            for x in 1...60 { states.append(character(x, 40, grounded: true, verticalVelocity: 0)) }
            for x in (0..<60).reversed() { states.append(character(x, 40, grounded: true, verticalVelocity: 0)) }
            for y in 41...50 { states.append(character(0, y, grounded: false, verticalVelocity: 4)) }
            for y in (41..<50).reversed() { states.append(character(0, y, grounded: false, verticalVelocity: -4)) }
            states.append(character(0, 40, grounded: true, verticalVelocity: 0))
        }
        return states
    }

    /// The measured calls, returning how often the body turned. `while` rather
    /// than `for ... in`, which can allocate per iteration in Debug.
    private static func run(_ body: inout WitchBody, states: [FixtureCharacter]) -> Int {
        var turns = 0
        var index = 1
        while index < states.count {
            let facing = body.facing
            body.advance(before: states[index - 1], after: states[index],
                         horizontal: states[index].position.x - states[index - 1].position.x,
                         isBlocked: { $0.y < 40 })
            if body.facing != facing { turns += 1 }
            index += 1
        }
        return turns
    }

    func testAdvanceAllocatesNothing() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let states = Self.script()

        var warmUp = WitchBody(at: states[0].position)
        _ = Self.run(&warmUp, states: states)

        var body = WitchBody(at: states[0].position)
        var turns = 0
        let count = try meter.count { turns = Self.run(&body, states: states) }

        XCTAssertEqual(count.callingThread, 0)
        XCTAssertEqual(turns, 3)
        XCTAssertEqual(body.discontinuityCount, 1)
        XCTAssertEqual(body, warmUp)
    }

    func testAResponseToBlastsAndACurrentAllocatesNothing() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let states = Self.script()
        let blasts = [ExplosionDamageEvent(center: CellPosition(x: 20, y: 44), power: 1, radius: 8, tick: 0),
                      ExplosionDamageEvent(center: CellPosition(x: 40, y: 44), power: 1, radius: 8, tick: 0)]
        func respond(_ body: inout WitchBody) {
            var index = 1
            while index < states.count {
                body.advance(before: states[index - 1], after: states[index],
                             horizontal: states[index].position.x - states[index - 1].position.x,
                             isBlocked: { $0.y < 40 })
                body.respond(toBlasts: blasts, flow: { _ in FlowVelocity(dx: 512, dy: -256) })
                index += 1
            }
        }

        var warmUp = WitchBody(at: states[0].position)
        respond(&warmUp)
        var body = WitchBody(at: states[0].position)
        let count = try meter.count { respond(&body) }

        XCTAssertEqual(count.callingThread, 0)
        XCTAssertEqual(body, warmUp)
    }

    /// The renderer holds the last frames while the run steps on.
    func testHoldingAPublishedFrameDoesNotMakeTheNextStepAllocate() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let states = Self.script()
        let step = [states[0], states[1]]
        var body = WitchBody(at: states[0].position)
        _ = Self.run(&body, states: step)
        body.place(at: states[0].position)

        var tracking = CreatureAnimationTracking()
        let frame = RenderFrameBuilder.make(
            snapshot: Simulation(seed: 7).snapshot, character: states[0], witch: body,
            creatures: [], blastFlash: nil, projectileSnapshots: [], debrisSnapshots: [], rigidBodySnapshots: [],
            animationTracking: &tracking)
        let held = try withExtendedLifetime(frame) { try meter.count { _ = Self.run(&body, states: step) } }
        XCTAssertEqual(held.callingThread, 0)
        XCTAssertEqual(frame.witch, RenderWitch(Self.placedTwice(at: states[0].position)))
        XCTAssertNotEqual(frame.witch, RenderWitch(body))

        // Control: the body's own array held the same way is copied by the step.
        body.place(at: states[0].position)
        let shared = body.positions
        let copied = try withExtendedLifetime(shared) { try meter.count { _ = Self.run(&body, states: step) } }
        XCTAssertGreaterThan(copied.callingThread, 0)
    }

    private static func placedTwice(at position: CellPosition) -> WitchBody {
        var body = WitchBody(at: position)
        body.place(at: position)
        return body
    }
}
