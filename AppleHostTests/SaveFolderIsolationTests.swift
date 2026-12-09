import GamePersistence
import XCTest

/// Hosted tests must never resolve the player's save folder. The Noirpx
/// scheme's Test action points `NOIRPX_SAVE_DIR` at this checkout's
/// `.build/test-saves`. `testTestHostEnvironmentNamesAnAbsoluteSaveFolder`
/// checks only presence and absoluteness, so any test that leaked another
/// absolute path would also satisfy it; a narrow run of this class with the
/// scheme entry disabled proves the scheme reaches the host.
/// `testSharedSaveStoreUsesCheckoutTestSavesFolder` is the exact check.
@MainActor
final class SaveFolderIsolationTests: XCTestCase {

    override func setUp() {
        super.setUp()
        SaveStore.setSharedForTesting(nil)
    }

    override func tearDown() {
        SaveStore.setSharedForTesting(nil)
        super.tearDown()
    }

    private func canonicalPath(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    private var checkoutTestSaves: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/test-saves", isDirectory: true)
    }

    func testTestHostEnvironmentNamesAnAbsoluteSaveFolder() {
        guard let value = ProcessInfo.processInfo.environment[SaveStore.directoryEnvironmentKey] else {
            XCTFail("NOIRPX_SAVE_DIR is not set in the test host; the Noirpx scheme's Test action must set it to $(PROJECT_DIR)/.build/test-saves")
            return
        }
        XCTAssertFalse(value.isEmpty, "NOIRPX_SAVE_DIR must not be empty")
        XCTAssertTrue(value.hasPrefix("/"), "NOIRPX_SAVE_DIR must be absolute, got \(value)")
    }

    func testSharedSaveStoreUsesCheckoutTestSavesFolder() {
        let expected = canonicalPath(checkoutTestSaves)
        XCTAssertEqual(canonicalPath(SaveStore.shared.savesDirectory), expected,
                       "SaveStore.shared must use the checkout's .build/test-saves, not the player's saves")
        XCTAssertEqual(canonicalPath(SaveStore.effectiveShared.savesDirectory), expected,
                       "SaveStore.effectiveShared must use the checkout's .build/test-saves, not the player's saves")
    }
}
