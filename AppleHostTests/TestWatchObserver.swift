import XCTest
@testable import Noirpx

/// The test bundle's principal class (`INFOPLIST_KEY_NSPrincipalClass`), so
/// XCTest creates it before the first test. It tells `TestWatch` which test is
/// running; with watching switched off it observes nothing.
@objc(TestWatchObserver)
final class TestWatchObserver: NSObject, XCTestObservation {
    override init() {
        super.init()
        #if os(macOS)
        if TestWatch.isEnabled { XCTestObservationCenter.shared.addTestObserver(self) }
        #endif
    }

    func testCaseWillStart(_ testCase: XCTestCase) {
        #if os(macOS)
        TestWatch.testWillStart(testCase.name)
        #endif
    }
}
