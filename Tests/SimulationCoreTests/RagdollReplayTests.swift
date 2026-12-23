import XCTest
@testable import SimulationCore

/// Equal calls and equal cell answers give equal bodies on every tick.
final class RagdollReplayTests: XCTestCase {

    private static let releaseTick = 240
    private static let wallCell = 10
    private static let postCell = 6

    /// A floor with a post on it, and a wall on the right.
    private static func isBlocked(_ cell: CellPosition) -> Bool {
        cell.y < 0 || cell.x >= wallCell || (cell.x == postCell && cell.y < 2)
    }

    /// Swings the crown for 240 ticks, then throws the figure at the wall.
    private func advance(_ body: inout RagdollBody, tick: Int, start: FixedPoint,
                         isBlocked: (CellPosition) -> Bool = isBlocked) throws {
        if tick < Self.releaseTick {
            let phase = tick % 40
            let swing = Int32(phase < 20 ? phase : 40 - phase) * 80
            try body.drive(joint: 0, to: start + FixedPoint(x: swing, y: 0))
        } else if tick == Self.releaseTick {
            try body.release(from: RagdollGeometry.cell(body.positions[0]), impulse: FixedPoint(x: 3800, y: 300),
                             isBlocked: isBlocked)
        }
        body.step(isBlocked: isBlocked)
    }

    func testReplayCopyAndFingerprint() throws {
        let fixture = try RagdollFixture.hanging()
        let pose = fixture.pose(cellX: 2, cellY: 3)
        var first = try RagdollBody(rig: fixture.rig, pose: pose, facing: .right)
        var second = try RagdollBody(rig: fixture.rig, pose: pose, facing: .right)
        var copy = first
        var fingerprint: UInt64 = 0
        var restTick: Int?
        var floorHits = 0
        var wallHits = 0
        var postHits = 0
        for tick in 0..<2000 {
            if tick == 1000 { copy = first }
            try advance(&first, tick: tick, start: pose[0], isBlocked: { cell in
                let answer = Self.isBlocked(cell)
                if answer, tick > Self.releaseTick {
                    if cell.y < 0 {
                        floorHits += 1
                    } else if cell.x == Self.wallCell {
                        wallHits += 1
                    } else if cell.x == Self.postCell {
                        postHits += 1
                    }
                }
                return answer
            })
            try advance(&second, tick: tick, start: pose[0])
            XCTAssertEqual(first, second, "tick \(tick)")
            if tick >= 1000 {
                try advance(&copy, tick: tick, start: pose[0])
                XCTAssertEqual(copy, first, "copy, tick \(tick)")
            }
            for position in first.positions {
                fingerprint = fnv1aAppendWord(fingerprint, UInt64(UInt32(bitPattern: position.x)))
                fingerprint = fnv1aAppendWord(fingerprint, UInt64(UInt32(bitPattern: position.y)))
            }
            if first.isResting, restTick == nil { restTick = tick }
        }
        XCTAssertGreaterThan(floorHits, 0)
        XCTAssertGreaterThan(wallHits, 0)
        XCTAssertGreaterThan(postHits, 0)
        XCTAssertGreaterThan(try XCTUnwrap(restTick), Self.releaseTick)
        XCTAssertEqual(fingerprint, 1_809_571_922_459_254_427)
    }
}
