/// The witch is drawn every frame, so a call must not allocate. Counted with
/// SimBenchmark's heap-allocation meter.
import XCTest
import GamePresentation
import SimulationCore
@testable import SimBenchmark

final class WitchRasterizerAllocationTests: XCTestCase {
    /// The measured calls: both facings, with and without the hat and the wand,
    /// returning the number of pixels drawn. `while` rather than `for ... in`,
    /// which can allocate per iteration in Debug.
    private static func drawAll(_ rasterizer: inout WitchRasterizer, right: [FixedPoint], left: [FixedPoint],
                                into pixels: inout [UInt8]) -> Int {
        var drawn = 0
        var combination = 0
        while combination < 8 {
            let isFacingRight = combination & 1 == 0
            _ = rasterizer.rasterize(joints: isFacingRight ? right : left, facing: isFacingRight ? .right : .left,
                                     isHatWorn: combination & 2 == 0, isWandHeld: combination & 4 == 0,
                                     into: &pixels)
            var alpha = 3
            while alpha < pixels.count {
                if pixels[alpha] != WitchRasterizer.emptyAlpha { drawn += 1 }
                alpha += 4
            }
            combination += 1
        }
        return drawn
    }

    func testRasterizeDoesNotAllocate() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let right = WitchRig.referencePose.map { $0 }
        var left = right
        WitchRig.writePose(right, from: .right, to: .left, into: &left)
        var rasterizer = WitchRasterizer()
        var pixels = [UInt8](repeating: 0, count: WitchRasterizer.byteCount)
        // One uncounted round first, so one-time type metadata is not counted.
        let expected = Self.drawAll(&rasterizer, right: right, left: left, into: &pixels)

        var drawn = 0
        let counted = try meter.count {
            drawn = Self.drawAll(&rasterizer, right: right, left: left, into: &pixels)
        }

        XCTAssertEqual(counted.callingThread, 0)
        XCTAssertGreaterThan(drawn, 0)
        XCTAssertEqual(drawn, expected)
    }

    func testRasterizeHatDoesNotAllocate() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let pose = WitchRig.referencePose.map { $0 }
        var mirrored = pose
        WitchRig.writePose(pose, from: .right, to: .left, into: &mirrored)
        let rightJoints = WitchRig.hatJoints.map { pose[$0.rawValue] }
        let leftJoints = WitchRig.hatJoints.map { mirrored[$0.rawValue] }
        var rasterizer = WitchRasterizer()
        var right = [UInt8](repeating: 0, count: WitchRasterizer.byteCount)
        var left = right
        func drawBoth() {
            _ = rasterizer.rasterizeHat(joints: rightJoints, facing: .right, into: &right)
            _ = rasterizer.rasterizeHat(joints: leftJoints, facing: .left, into: &left)
        }
        // One uncounted round first, so one-time type metadata is not counted.
        drawBoth()

        let counted = try meter.count { drawBoth() }

        XCTAssertEqual(counted.callingThread, 0)
        XCTAssertTrue(right.contains { $0 != 0 })
        XCTAssertNotEqual(right, left)
    }
}
