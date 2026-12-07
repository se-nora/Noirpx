import XCTest
import GamePersistence
@testable import SimulationCore

final class SaveStoreSizeCapTests: XCTestCase {
    /// GamePersistence cannot import SimulationCore, so its data-file cap is a
    /// literal; this keeps it from falling below the largest save the codec accepts.
    func testDataFileCapCoversLargestCodecSave() {
        XCTAssertGreaterThanOrEqual(
            SaveStore.maximumDataFileBytes,
            UInt64(SaveCodec.headerByteCount + SaveCodec.maximumPayloadBytes)
        )
    }
}
