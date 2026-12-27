import XCTest
@testable import SimulationCore

/// A piece on its own, in hand-made cells and without a run. The character box
/// is at `box` with its lowest row on the floor.
final class DetachedPieceTests: XCTestCase {
    private typealias Sample = (CellPosition) -> DetachedPieceCell

    private let box = CellPosition(x: 0, y: 0)
    /// An owner that never meets the piece.
    private let farBox = CellPosition(x: 10_000, y: 0)
    private let blastLeft = CellPosition(x: -4, y: 2)
    private let blastRight = CellPosition(x: 8, y: 2)
    private let floor: Sample = { $0.y < 0 ? .blocked : .open }

    private func hat(at box: CellPosition, blastAt center: CellPosition, sample: Sample,
                     file: StaticString = #filePath, line: UInt = #line) -> DetachedPiece {
        var piece = DetachedPiece(.hat)
        XCTAssertTrue(piece.detach(from: WitchBody(at: box).positions, facing: .right, box: box,
                                   awayFrom: center, sample: sample), file: file, line: line)
        return piece
    }

    private func cells(of piece: DetachedPiece) -> [CellPosition] {
        piece.positions.map(RagdollGeometry.cell)
    }

    private func isInBox(_ cell: CellPosition, _ box: CellPosition) -> Bool {
        (box.x..<(box.x + FixtureCharacter.width)).contains(cell.x)
            && (box.y..<(box.y + FixtureCharacter.height)).contains(cell.y)
    }

    /// Steps until the joints were equal for 60 ticks, and returns the tick the
    /// stillness began on.
    private func settle(_ piece: inout DetachedPiece, sample: Sample,
                        file: StaticString = #filePath, line: UInt = #line) -> Int? {
        var still = 0
        for tick in 1...600 {
            let before = piece.positions
            piece.advance(box: farBox, sample: sample)
            still = piece.positions == before ? still + 1 : 0
            if still == 60 { return tick - 60 }
        }
        XCTFail("the piece never rests: \(piece.positions)", file: file, line: line)
        return nil
    }

    // MARK: - Coming off

    func testANewPieceIsWorn() {
        let piece = DetachedPiece(.hat)
        XCTAssertFalse(piece.isFree)
        XCTAssertEqual(piece.ticksFree, 0)
        XCTAssertEqual(piece.discontinuityCount, 0)
        XCTAssertEqual(piece.positions.count, WitchRig.hatJoints.count)
    }

    func testItStartsFromTheOwnersJoints() {
        let owner = WitchBody(at: box).positions
        let piece = hat(at: box, blastAt: blastLeft, sample: { _ in .open })

        XCTAssertEqual(piece.positions, WitchRig.hatJoints.map { owner[$0.rawValue] })
        XCTAssertTrue(piece.isFree)
        XCTAssertEqual(piece.ticksFree, 0)
        XCTAssertEqual(piece.discontinuityCount, 1)
    }

    func testItFliesUpAndAwayFromTheBlast() {
        for (center, direction) in [(blastLeft, 1), (blastRight, -1)] {
            var piece = hat(at: box, blastAt: center, sample: floor)
            let start = piece.positions
            piece.advance(box: farBox, sample: floor)
            for (from, to) in zip(start, piece.positions) {
                XCTAssertEqual(Int(to.x - from.x).signum(), direction)
                XCTAssertGreaterThan(to.y, from.y)
            }
        }
    }

    func testABlastRightBelowBlowsItBackwards() {
        let owner = WitchBody(at: box).positions
        let below = CellPosition(x: box.x + FixtureCharacter.width / 2, y: -2)
        for (facing, direction) in [(RagdollFacing.right, -1), (.left, 1)] {
            var piece = DetachedPiece(.hat)
            XCTAssertTrue(piece.detach(from: owner, facing: facing, box: box, awayFrom: below, sample: floor))
            XCTAssertEqual(piece.facing, facing)
            let start = piece.positions
            piece.advance(box: farBox, sample: floor)
            XCTAssertEqual(Int(piece.positions[0].x - start[0].x).signum(), direction)
        }
    }

    func testItStaysWornWithoutAnOpenCellInTheMiddleColumn() {
        let owner = WitchBody(at: box).positions
        let middle = box.x + FixtureCharacter.width / 2
        for closed in [DetachedPieceCell.blocked, .unavailable] {
            var piece = DetachedPiece(.hat)
            let before = piece
            XCTAssertFalse(piece.detach(from: owner, facing: .right, box: box, awayFrom: blastLeft,
                                        sample: { $0.x == middle ? closed : .open }))
            XCTAssertEqual(piece, before)
        }
    }

    func testItStaysWornWithAJointOutOfBounds() {
        var owner = WitchBody(at: box).positions
        owner[WitchRig.Joint.hatTip.rawValue] = FixedPoint(x: .max, y: 0)
        var piece = DetachedPiece(.hat)
        let before = piece
        XCTAssertFalse(piece.detach(from: owner, facing: .right, box: box, awayFrom: blastLeft, sample: floor))
        XCTAssertEqual(piece, before)
    }

    func testAFreePieceDoesNotComeOffAgain() {
        var piece = hat(at: box, blastAt: blastLeft, sample: floor)
        for _ in 0..<5 { piece.advance(box: farBox, sample: floor) }
        let before = piece
        XCTAssertFalse(piece.detach(from: WitchBody(at: box).positions, facing: .left, box: box,
                                    awayFrom: blastRight, sample: floor))
        XCTAssertEqual(piece, before)
    }

    func testTheSecondTimeItInheritsNothingFromTheFirst() {
        var used = hat(at: box, blastAt: blastRight, sample: floor)
        for _ in 0..<20 { used.advance(box: farBox, sample: floor) }
        used.reattach()
        XCTAssertTrue(used.detach(from: WitchBody(at: box).positions, facing: .right, box: box,
                                  awayFrom: blastLeft, sample: floor))
        var fresh = hat(at: box, blastAt: blastLeft, sample: floor)

        XCTAssertEqual(used.positions, fresh.positions)
        for tick in 1...120 {
            used.advance(box: farBox, sample: floor)
            fresh.advance(box: farBox, sample: floor)
            XCTAssertEqual(used.positions, fresh.positions, "tick \(tick)")
            XCTAssertEqual(used.ticksFree, tick)
        }
        XCTAssertEqual(used.discontinuityCount, 3)
    }

    // MARK: - Flight and rest

    func testItComesToRestOutsideTheBoxItLeft() {
        for center in [blastLeft, blastRight] {
            var piece = hat(at: box, blastAt: center, sample: floor)
            XCTAssertNotNil(settle(&piece, sample: floor))
            XCTAssertTrue(piece.isFree)
            for cell in cells(of: piece) {
                XCTAssertFalse(isInBox(cell, box), "\(cell)")
                XCTAssertTrue((0...4).contains(cell.y), "\(cell) is not on the floor")
            }
        }
    }

    func testItFallsWhenTheFloorIsTakenAway() {
        var piece = hat(at: box, blastAt: blastLeft, sample: floor)
        XCTAssertNotNil(settle(&piece, sample: floor))
        let lying = piece.positions
        let lowerFloor: Sample = { $0.y < -20 ? .blocked : .open }

        XCTAssertNotNil(settle(&piece, sample: lowerFloor))

        for (from, to) in zip(lying, piece.positions) { XCTAssertLessThan(to.y, from.y - 15 * 256) }
    }

    func testItNeverEntersABlockedCell() {
        let width = FixtureCharacter.width
        let height = FixtureCharacter.height
        let surroundings: [(String, (CellPosition) -> Bool)] = [
            ("low ceiling", { $0.y < 0 || $0.y >= height }),
            ("ceiling through the hat", { $0.y < 0 || $0.y >= height - 1 }),
            ("wall on the right", { $0.y < 0 || $0.x >= width }),
            ("wall on the left", { $0.y < 0 || $0.x < 0 }),
            ("corner on the right", { $0.y < 0 || $0.x >= width || $0.y >= height }),
            ("corner on the left", { $0.y < 0 || $0.x < 0 || $0.y >= height }),
            ("ledge ahead", { $0.y < 0 || ($0.x >= width + 2 && $0.y < height + 1) }),
        ]
        for (name, isBlocked) in surroundings {
            let sample: Sample = { isBlocked($0) ? .blocked : .open }
            for center in [blastLeft, blastRight] {
                var piece = hat(at: box, blastAt: center, sample: sample)
                for tick in 0...200 {
                    if tick > 0 { piece.advance(box: farBox, sample: sample) }
                    for cell in cells(of: piece) {
                        XCTAssertFalse(isBlocked(cell), "\(name), blast at \(center), tick \(tick): \(cell)")
                    }
                }
            }
        }
    }

    func testNegativeCoordinatesGiveTheSameFlight() {
        let offset = CellPosition(x: -300, y: -200)
        let shifted: Sample = { $0.y < offset.y ? .blocked : .open }
        var piece = hat(at: box, blastAt: blastLeft, sample: floor)
        var moved = hat(at: offset, blastAt: CellPosition(x: blastLeft.x + offset.x, y: blastLeft.y + offset.y),
                        sample: shifted)
        let shift = FixedPoint(x: Int32(offset.x * 256), y: Int32(offset.y * 256))
        for tick in 1...150 {
            piece.advance(box: farBox, sample: floor)
            moved.advance(box: farBox, sample: shifted)
            XCTAssertEqual(moved.positions, piece.positions.map { $0 + shift }, "tick \(tick)")
        }
    }

    // MARK: - Returning

    /// Walls all around the box, so the hat is in it from the first tick.
    func testMeetingTheOwnerReturnsItFromTheThirtiethTickOn() {
        let cage: Sample = { self.isInBox($0, self.box) ? .open : .blocked }
        var piece = hat(at: box, blastAt: blastLeft, sample: cage)
        for tick in 1...29 {
            piece.advance(box: box, sample: cage)
            XCTAssertTrue(cells(of: piece).contains { isInBox($0, box) }, "tick \(tick)")
            XCTAssertTrue(piece.isFree, "tick \(tick)")
        }
        XCTAssertEqual(piece.ticksFree, 29)
        XCTAssertEqual(piece.discontinuityCount, 1)

        piece.advance(box: box, sample: cage)

        XCTAssertFalse(piece.isFree)
        XCTAssertEqual(piece.ticksFree, 0)
        XCTAssertEqual(piece.discontinuityCount, 2)
    }

    func testWalkingIntoALyingPieceReturnsIt() throws {
        var piece = hat(at: box, blastAt: blastLeft, sample: floor)
        XCTAssertNotNil(settle(&piece, sample: floor))
        let nearest = try XCTUnwrap(cells(of: piece).map(\.x).min())
        piece.advance(box: CellPosition(x: nearest - FixtureCharacter.width, y: 0), sample: floor)
        XCTAssertTrue(piece.isFree)
        piece.advance(box: CellPosition(x: nearest - FixtureCharacter.width + 1, y: 0), sample: floor)
        XCTAssertFalse(piece.isFree)
    }

    func testAPieceNobodyMeetsReturnsAfterEighteenHundredTicks() {
        var piece = hat(at: box, blastAt: blastLeft, sample: floor)
        for _ in 1...1799 { piece.advance(box: farBox, sample: floor) }
        XCTAssertTrue(piece.isFree)
        XCTAssertEqual(piece.ticksFree, 1799)
        piece.advance(box: farBox, sample: floor)
        XCTAssertFalse(piece.isFree)
        XCTAssertEqual(piece.discontinuityCount, 2)
    }

    func testAnUnavailableCellReturnsItInTheSameTick() {
        var flying = hat(at: box, blastAt: blastLeft, sample: floor)
        for _ in 0..<5 { flying.advance(box: farBox, sample: floor) }
        var lying = flying
        XCTAssertNotNil(settle(&lying, sample: floor))
        for var piece in [flying, lying] {
            XCTAssertTrue(piece.isFree)
            piece.advance(box: farBox, sample: { _ in .unavailable })
            XCTAssertFalse(piece.isFree)
            XCTAssertEqual(piece.discontinuityCount, 2)
        }
    }

    func testAWornPieceIgnoresAdvanceAndReattach() {
        var piece = DetachedPiece(.hat)
        let before = piece
        piece.advance(box: box, sample: { _ in .unavailable })
        piece.reattach()
        XCTAssertEqual(piece, before)
    }

    // MARK: - Other pieces

    /// The same type carries a piece with other joints: the wand and its hand.
    func testATwoJointPieceFliesRestsAndReturns() throws {
        let joints: [WitchRig.Joint] = [.handNear, .wandTip]
        let wand = DetachedPieceDefinition(
            rig: try RagdollRig(
                joints: joints.map {
                    RagdollRig.JointDefinition(name: "\($0)", referencePosition: WitchRig.referencePose[$0.rawValue],
                                               inverseMass: 1, groundRadius: 48)
                },
                rods: [.init(from: "handNear", to: "wandTip", stiffness: 256)], bendLimits: [],
                tuning: WitchRig.rig.tuning),
            sourceJoints: joints)
        let owner = WitchBody(at: box).positions
        var piece = DetachedPiece(wand)
        XCTAssertTrue(piece.detach(from: owner, facing: .right, box: box, awayFrom: blastLeft, sample: floor))
        XCTAssertEqual(piece.positions, joints.map { owner[$0.rawValue] })

        XCTAssertNotNil(settle(&piece, sample: floor))
        for cell in cells(of: piece) { XCTAssertFalse(isInBox(cell, box), "\(cell)") }
        piece.advance(box: CellPosition(x: cells(of: piece)[0].x, y: 0), sample: floor)
        XCTAssertFalse(piece.isFree)
    }
}
