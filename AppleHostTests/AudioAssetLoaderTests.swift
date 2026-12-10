import XCTest
import AVFoundation
@testable import Noirpx

final class AudioAssetLoaderTests: XCTestCase {

    private let loader = AudioAssetLoader(bundle: .main)

    func testLoadMaterialContact() {
        XCTAssertNotNil(loader.load(named: "material-contact"), "material-contact.caf should load")
    }

    func testMissingAssetReturnsNil() {
        let missing = loader.load(named: "nonexistent-asset")
        XCTAssertNil(missing, "missing asset should return nil")
    }

    func testCacheReturnsSameBuffer() {
        let buffer1 = loader.load(named: "material-contact")
        let buffer2 = loader.load(named: "material-contact")
        XCTAssertNotNil(buffer1)
        XCTAssertTrue(buffer1 === buffer2, "cached buffer should be same instance")
    }
}
