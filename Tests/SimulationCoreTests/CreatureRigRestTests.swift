import XCTest
@testable import SimulationCore

/// A creature of every kind, let go above flat ground, falls and comes to a
/// complete stop with its bones whole.
final class CreatureRigRestTests: XCTestCase {
    private static func floor(_ cell: CellPosition) -> Bool { cell.y < 0 }

    private func assertComesToRest(_ start: [FixedPoint], _ anatomy: CreatureAnatomy, impulse: FixedPoint,
                                   _ label: String) throws {
        var body = try RagdollBody(rig: anatomy.rig, pose: start, facing: .right)
        try body.launch(from: start, impulse: impulse, isBlocked: Self.floor)
        var restTick: Int?
        for tick in 1...600 where restTick == nil {
            body.step(isBlocked: Self.floor)
            guard assertJointsAreFree(body, "\(label), tick \(tick)", isBlocked: Self.floor) else { return }
            if body.isResting { restTick = tick }
        }
        guard restTick != nil else { return XCTFail("\(label): still awake after 600 ticks") }
        XCTAssertFalse(body.isBuried, label)
        XCTAssertLessThan(try XCTUnwrap(body.positions.map(\.y).min()), 512, "\(label) has landed")
        // On the ground the solver leaves a rod up to a quarter of a cell off, the
        // width of one drawn pixel.
        XCTAssertEqual(CreaturePoseSupport.stretchedSegments(body.positions, anatomy, tolerance: 64), [], label)
        let rest = body.positions
        for _ in 0..<60 { body.step(isBlocked: Self.floor) }
        XCTAssertEqual(body.positions, rest, "\(label) moves again")
    }

    func testFallsFromItsReferencePose() throws {
        for kind in Creature.Kind.allCases {
            let anatomy = CreatureAnatomy.anatomy(for: kind)
            let start = anatomy.referencePose.map { $0 + FixedPoint.fromCells(x: 0, y: 6) }
            try assertComesToRest(start, anatomy, impulse: .zero, "\(kind) standing")
        }
    }

    func testFallsOutOfAMovingPose() throws {
        for kind in Creature.Kind.allCases {
            let anatomy = CreatureAnatomy.anatomy(for: kind)
            var creature = CreaturePoseSupport.creature(kind, .chase, at: CellPosition(x: 0, y: 6))
            (creature.velocity, creature.phase) = (SIMD2(1, 0), 101)
            try assertComesToRest(CreaturePoseSupport.pose(creature), anatomy, impulse: FixedPoint(x: 700, y: 500),
                                  "\(kind) chasing")
        }
    }
}
