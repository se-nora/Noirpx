import XCTest
@testable import GamePresentation

final class ColorblindTests: XCTestCase {
    func testProtanopiaTransformByteOrder() {
        // crawler = 0xff776655 in 0xAABBGGRR = RGB(85,102,119)
        // protanopia matrix transforms to RGB(105,111,90) = 0xFF5A6F69
        let crawler = UInt32(0xff776655)
        let result = Colorblind.transform(crawler, mode: .protanopia)
        XCTAssertEqual(result, 0xFF5A6F69, "Protanopia of crawler must match exact 0xAABBGGRR value")
    }
}
