import XCTest
@testable import SimulationCore

/// `isqrt` is the exact floor of the square root, and `roundedDivide` is
/// symmetric around zero.
final class IsqrtTests: XCTestCase {

    /// `root * root <= value < (root + 1) * (root + 1)`, without overflow.
    private func isFloorSquareRoot(_ root: UInt64, of value: UInt64) -> Bool {
        let square = root.multipliedReportingOverflow(by: root)
        guard !square.overflow, square.partialValue <= value else { return false }
        let next = (root + 1).multipliedReportingOverflow(by: root + 1)
        return next.overflow || next.partialValue > value
    }

    func testEveryValueBelowTwoToTheTwenty() {
        for value in 0..<(UInt64(1) << 20) where !isFloorSquareRoot(IntegerMath.isqrt(value), of: value) {
            return XCTFail("isqrt(\(value)) = \(IntegerMath.isqrt(value))")
        }
    }

    func testAroundPerfectSquares() {
        var roots: [UInt64] = []
        for exponent in 1...31 {
            roots.append((UInt64(1) << UInt64(exponent)) - 1)
            roots.append(UInt64(1) << UInt64(exponent))
        }
        roots += stride(from: UInt64(3), through: UInt64(1) << 31, by: 104_729)
        for root in roots {
            let square = root * root
            XCTAssertEqual(IntegerMath.isqrt(square - 1), root - 1, "below \(root) squared")
            XCTAssertEqual(IntegerMath.isqrt(square), root, "\(root) squared")
            XCTAssertEqual(IntegerMath.isqrt(square + 1), root, "above \(root) squared")
        }
    }

    func testLargestValue() {
        XCTAssertEqual(IntegerMath.isqrt(.max), (UInt64(1) << 32) - 1)
        XCTAssertTrue(isFloorSquareRoot(IntegerMath.isqrt(.max), of: .max))
    }

    func testRoundedDivideIsSymmetric() {
        XCTAssertEqual(IntegerMath.roundedDivide(5, by: 2), 3)
        XCTAssertEqual(IntegerMath.roundedDivide(-5, by: 2), -3)
        XCTAssertEqual(IntegerMath.roundedDivide(4, by: 3), 1)
        XCTAssertEqual(IntegerMath.roundedDivide(-4, by: 3), -1)
        for dividend in Int64(-40)...40 {
            for divisor in Int64(1)...9 {
                XCTAssertEqual(IntegerMath.roundedDivide(-dividend, by: divisor),
                               -IntegerMath.roundedDivide(dividend, by: divisor))
            }
        }
    }
}
