import XCTest
@testable import SimulationCore

final class FlowVelocityTests: XCTestCase {
    func testZeroAndMaximumMagnitude() {
        XCTAssertEqual(FlowVelocity.zero, FlowVelocity(dx: 0, dy: 0))
        XCTAssertEqual(FlowVelocity.maximumMagnitudeQ8, 2048)
    }

    func testMeanOfOneCellPerTickIsQ8OneCell() {
        XCTAssertEqual(FlowVelocity.mean(sumDX: 1, sumDY: 0, count: 1), FlowVelocity(dx: 256, dy: 0))
        XCTAssertEqual(FlowVelocity.mean(sumDX: 0, sumDY: -1, count: 1), FlowVelocity(dx: 0, dy: -256))
    }

    func testMeanClampsBeyondTheCapToExactlyTheCap() {
        XCTAssertEqual(FlowVelocity.mean(sumDX: 0, sumDY: -9, count: 1).dy, -2048)
        XCTAssertEqual(FlowVelocity.mean(sumDX: 9, sumDY: 0, count: 1).dx, 2048)
    }

    func testMeanAtTheCapNeedsNoClamp() {
        XCTAssertEqual(FlowVelocity.mean(sumDX: 0, sumDY: -8, count: 1), FlowVelocity(dx: 0, dy: -2048))
        XCTAssertEqual(FlowVelocity.mean(sumDX: 8, sumDY: 0, count: 1), FlowVelocity(dx: 2048, dy: 0))
    }

    func testMeanTruncatesTowardZero() {
        // (-5 * 256) / 3 = -426.67, truncated to -426 (not floored to -427).
        XCTAssertEqual(FlowVelocity.mean(sumDX: -5, sumDY: 5, count: 3), FlowVelocity(dx: -426, dy: 426))
    }

    func testMeanOfOneMoveIsSymmetricInSign() {
        for cells in 1...9 {
            let positive = FlowVelocity.mean(sumDX: cells, sumDY: cells, count: 1)
            let negative = FlowVelocity.mean(sumDX: -cells, sumDY: -cells, count: 1)
            XCTAssertEqual(positive.dx, -negative.dx, "dx asymmetric for \(cells) cells")
            XCTAssertEqual(positive.dy, -negative.dy, "dy asymmetric for \(cells) cells")
        }
    }

    func testIsWithinBoundsAcceptsTheCapAndRejectsBeyondIt() {
        XCTAssertTrue(FlowVelocity(dx: 2048, dy: -2048).isWithinBounds)
        XCTAssertTrue(FlowVelocity.zero.isWithinBounds)
        XCTAssertFalse(FlowVelocity(dx: 2049, dy: 0).isWithinBounds)
        XCTAssertFalse(FlowVelocity(dx: 0, dy: -2049).isWithinBounds)
        XCTAssertFalse(FlowVelocity(dx: Int16.min, dy: 0).isWithinBounds)
    }

    func testChunkFlowVelocityCarriesPositionAndVelocity() {
        let entry = ChunkFlowVelocity(position: ChunkPosition(x: -1, y: 2), velocity: FlowVelocity(dx: 3, dy: -4))
        XCTAssertEqual(entry.position, ChunkPosition(x: -1, y: 2))
        XCTAssertEqual(entry.velocity, FlowVelocity(dx: 3, dy: -4))
    }
}
