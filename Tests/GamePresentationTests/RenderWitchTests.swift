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
        XCTAssertTrue(body.forceHatOffForTesting(at: end.position, awayFrom: CellPosition(x: -40, y: 12)))
        body.isWandHeld = false

        let witch = try XCTUnwrap(makeFrame(character: end, witch: body).witch)

        XCTAssertEqual(witch.joints, body.positions)
        XCTAssertEqual(witch.joints.count, WitchRig.Joint.allCases.count)
        XCTAssertEqual(witch.facing, .left)
        XCTAssertFalse(witch.isHatWorn)
        XCTAssertFalse(witch.isWandHeld)
        XCTAssertEqual(witch.discontinuityCount, body.discontinuityCount)
        XCTAssertEqual(witch.freeHat, RenderFreeHat(joints: body.hat.positions, facing: .left,
                                                    discontinuityCount: body.hat.discontinuityCount))

        body.place(at: CellPosition(x: 100, y: 12))
        let placed = try XCTUnwrap(makeFrame(character: end, witch: body).witch)
        XCTAssertEqual(placed.joints, body.positions)
        XCTAssertEqual(placed.facing, body.facing)
        XCTAssertTrue(placed.isHatWorn)
        XCTAssertNil(placed.freeHat)
        XCTAssertFalse(placed.isWandHeld)
        XCTAssertEqual(placed.discontinuityCount, witch.discontinuityCount + 1)
    }

    /// A shared buffer would make the hat's next step allocate.
    func testThePublishedHatHasItsOwnBuffer() throws {
        let position = CellPosition(x: 10, y: 12)
        var body = WitchBody(at: position)
        XCTAssertNil(RenderWitch(body).freeHat)
        XCTAssertTrue(body.forceHatOffForTesting(at: position, awayFrom: CellPosition(x: 0, y: 12)))
        let hat = try XCTUnwrap(RenderWitch(body).freeHat)
        XCTAssertEqual(hat.joints, body.hat.positions)
        let published = hat.joints.withUnsafeBufferPointer { $0.baseAddress }
        XCTAssertNotEqual(published, body.hat.positions.withUnsafeBufferPointer { $0.baseAddress })
    }

    func testMakeWithoutABodyCarriesNoWitch() {
        XCTAssertNil(makeFrame(character: FixtureCharacter(position: CellPosition(x: 0, y: 0)), witch: nil).witch)
    }

    private func makeFrame(character: FixtureCharacter, witch: WitchBody?) -> RenderFrame {
        var tracking = CreatureAnimationTracking()
        return RenderFrameBuilder.make(snapshot: Simulation(seed: 7).snapshot, previousSnapshot: nil,
                                       character: character, witch: witch, creatures: [], blastFlash: nil,
                                       projectileSnapshots: [], debrisSnapshots: [], rigidBodySnapshots: [],
                                       animationTracking: &tracking)
    }
}
