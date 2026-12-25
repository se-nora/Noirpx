import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// The render frame carries a copy of the run's witch body.
final class RenderWitchTests: XCTestCase {
    func testMakeCarriesTheBody() throws {
        var body = WitchBody(at: CellPosition(x: -30, y: 12))
        let start = FixtureCharacter(position: CellPosition(x: -30, y: 12))
        let end = FixtureCharacter(position: CellPosition(x: -31, y: 12))
        body.advance(before: start, after: end, horizontal: -1, isBlocked: { $0.y < 12 })
        body.isHatWorn = false
        body.isWandHeld = false

        let witch = try XCTUnwrap(makeFrame(character: end, witch: body).witch)

        XCTAssertEqual(witch.joints, body.positions)
        XCTAssertEqual(witch.joints.count, WitchRig.Joint.allCases.count)
        XCTAssertEqual(witch.facing, .left)
        XCTAssertFalse(witch.isHatWorn)
        XCTAssertFalse(witch.isWandHeld)
        XCTAssertEqual(witch.discontinuityCount, body.discontinuityCount)

        body.place(at: CellPosition(x: 100, y: 12))
        body.isHatWorn = true
        let placed = try XCTUnwrap(makeFrame(character: end, witch: body).witch)
        XCTAssertEqual(placed.joints, body.positions)
        XCTAssertEqual(placed.facing, body.facing)
        XCTAssertTrue(placed.isHatWorn)
        XCTAssertFalse(placed.isWandHeld)
        XCTAssertEqual(placed.discontinuityCount, witch.discontinuityCount + 1)
    }

    func testMakeWithoutABodyCarriesNoWitch() {
        XCTAssertNil(makeFrame(character: FixtureCharacter(position: CellPosition(x: 0, y: 0)), witch: nil).witch)
    }

    private func makeFrame(character: FixtureCharacter, witch: WitchBody?) -> RenderFrame {
        var tracking: RenderFrameBuilder.DeadCreatureTracking = [:]
        return RenderFrameBuilder.make(snapshot: Simulation(seed: 7).snapshot, previousSnapshot: nil,
                                       character: character, witch: witch, creatures: [], blastFlash: nil,
                                       projectileSnapshots: [], debrisSnapshots: [], rigidBodySnapshots: [],
                                       deadCreatureTracking: &tracking)
    }
}
