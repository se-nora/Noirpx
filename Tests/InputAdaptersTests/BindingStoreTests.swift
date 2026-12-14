import InputAdapters
import XCTest

final class BindingStoreTests: XCTestCase {
    func testInputAction_has18DigitalAnd3Analog() {
        XCTAssertEqual(InputAction.allCases.filter { !$0.isAnalog }.count, 18)
        XCTAssertEqual(InputAction.allCases.filter(\.isAnalog), [.moveHorizontal, .aimHorizontal, .aimVertical])
    }

    func testBindingStore_roundTripsAsJSONObjectKeyedByAction() throws {
        let store = BindingStore(bindings: [.moveLeft: ["key:0", "key:123"], .jump: ["key:49"]])
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(store)
        XCTAssertEqual(String(decoding: data, as: UTF8.self),
                       #"{"bindings":{"jump":["key:49"],"moveLeft":["key:0","key:123"]}}"#)
        XCTAssertEqual(try JSONDecoder().decode(BindingStore.self, from: data), store)
    }

    func testBindingStore_unknownActionKeyFailsToDecode() {
        let data = Data(#"{"bindings":{"fly":["key:3"]}}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(BindingStore.self, from: data))
    }
}
