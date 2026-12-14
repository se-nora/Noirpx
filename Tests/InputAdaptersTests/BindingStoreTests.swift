import InputAdapters
import XCTest

final class BindingStoreTests: XCTestCase {
    private let sections = ["keyboard", "gamepad", "touch"]

    func testInputAction_has18DigitalAnd3Analog() {
        XCTAssertEqual(InputAction.allCases.filter { !$0.isAnalog }.count, 18)
        XCTAssertEqual(InputAction.allCases.filter(\.isAnalog), [.moveHorizontal, .aimHorizontal, .aimVertical])
    }

    func testBindingStore_roundTripsAsJSONObjectKeyedByAction() throws {
        let store = BindingStore(keyboard: [.jump: ["key:49"]])
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(store)
        XCTAssertEqual(String(decoding: data, as: UTF8.self),
                       #"{"gamepad":{},"keyboard":{"jump":["key:49"]},"touch":{}}"#)
        XCTAssertEqual(try JSONDecoder().decode(BindingStore.self, from: data), store)
    }

    func testBindingStore_unknownActionKeyFailsToDecode() {
        let data = Data(#"{"keyboard":{"fly":["key:3"]},"gamepad":{},"touch":{}}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(BindingStore.self, from: data))
    }

    func testBindingStore_initIsEmpty() {
        let store = BindingStore()
        XCTAssertTrue(store.keyboard.isEmpty)
        XCTAssertTrue(store.gamepad.isEmpty)
        XCTAssertTrue(store.touch.isEmpty)
    }

    func testBindingStore_loadSave() throws {
        let url = makeDirectory().appendingPathComponent("a/b/bindings.json")
        var store = BindingStore.defaults
        try store.save(to: url)
        XCTAssertEqual(try BindingStore.load(from: url), store)

        store.keyboard[.jump] = ["key:99"]
        try store.save(to: url)
        XCTAssertEqual(try BindingStore.load(from: url), store)

        let object = try jsonObject(Data(contentsOf: url))
        XCTAssertEqual(Set(object.keys), Set(sections))
        let actionNames = Set(InputAction.allCases.map(\.rawValue))
        for section in sections {
            let bindings = try XCTUnwrap(object[section] as? [String: Any], section)
            XCTAssertFalse(bindings.isEmpty, section)
            XCTAssertTrue(Set(bindings.keys).isSubset(of: actionNames), section)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path),
                       ["bindings.json"])
    }

    func testBindingStore_defaults() throws {
        let missing = makeDirectory().appendingPathComponent("missing")
        let url = missing.appendingPathComponent("bindings.json")
        XCTAssertEqual(try BindingStore.load(from: url), .defaults)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))

        let keyboard: [InputAction: [String]] = [
            .moveLeft: ["key:0", "key:123"],
            .moveRight: ["key:2", "key:124"],
            .jump: ["key:49", "key:13", "key:126"],
            .paint: ["mouse:left"],
            .cast: ["mouse:right"],
            .collectFluid: ["key:9"],
            .pourFluid: ["key:11"],
            .throwFlask: ["key:17"],
            .wandNext: ["key:30"],
            .wandPrevious: ["key:33"],
            .brushRadiusUp: ["key:24"],
            .brushRadiusDown: ["key:27"],
            .restart: ["key:15"],
            .newRun: ["key:45"],
            .pause: ["key:53"],
            .toggleMap: ["key:46"],
            .toggleInventory: ["key:48"],
            .toggleCrafting: ["key:8"],
        ]
        let touch: [InputAction: [String]] = [
            .moveLeft: ["touch:leftThird"],
            .moveRight: ["touch:rightThird"],
            .jump: ["touch:centerBottom"],
            .paint: ["touch:drag"],
            .cast: ["touch:longPress"],
        ]
        let gamepad: [InputAction: [String]] = [
            .moveLeft: ["button:leftStickX<0"],
            .moveRight: ["button:leftStickX>0"],
            .jump: ["button:A"],
            .paint: ["button:X"],
            .cast: ["button:Y"],
            .pause: ["button:menu"],
            .moveHorizontal: ["axis:leftStickX"],
            .aimHorizontal: ["axis:rightStickX"],
            .aimVertical: ["axis:rightStickY"],
        ]
        XCTAssertEqual(BindingStore.defaults.keyboard, keyboard)
        XCTAssertEqual(BindingStore.defaults.touch, touch)
        XCTAssertEqual(BindingStore.defaults.gamepad, gamepad)
        XCTAssertFalse(BindingStore.defaults.keyboard.keys.contains(where: \.isAnalog))
    }

    func testBindingStore_platformKeys() {
        let store = BindingStore(keyboard: [.jump: ["k"]], gamepad: [.jump: ["g"]], touch: [.jump: ["t"]])
        XCTAssertEqual(store.keys(for: .jump, platform: .macOS), ["k"])
        XCTAssertEqual(store.keys(for: .jump, platform: .iOS), ["t"])
        XCTAssertEqual(store.keys(for: .jump, platform: .gamepad), ["g"])
        for platform in BindingStore.Platform.allCases {
            XCTAssertEqual(store.keys(for: .cast, platform: platform), [], platform.rawValue)
        }
    }

    func testBindingStore_malformedJSONThrowsAndLeavesFile() throws {
        try assertLoadThrowsAndLeavesFile(Data(#"{"keyboard": "#.utf8))
    }

    func testBindingStore_emptyFileThrows() throws {
        let error = try assertLoadThrowsAndLeavesFile(Data())
        XCTAssertTrue(error is DecodingError, "\(String(describing: error))")
    }

    func testBindingStore_missingSectionThrowsAndLeavesFile() throws {
        for section in sections {
            var object = try defaultsObject()
            XCTAssertNotNil(object.removeValue(forKey: section), section)
            let error = try assertLoadThrowsAndLeavesFile(
                JSONSerialization.data(withJSONObject: object), section
            )
            guard case let .keyNotFound(key, _)? = error as? DecodingError else {
                XCTFail("\(section): \(String(describing: error))")
                continue
            }
            XCTAssertEqual(key.stringValue, section)
        }
    }

    func testBindingStore_unknownActionThrowsAndLeavesFile() throws {
        for section in sections {
            var object = try defaultsObject()
            var bindings = try XCTUnwrap(object[section] as? [String: Any], section)
            bindings["fly"] = ["key:3"]
            object[section] = bindings
            let error = try assertLoadThrowsAndLeavesFile(
                JSONSerialization.data(withJSONObject: object), section
            )
            XCTAssertTrue(error is DecodingError, "\(section): \(String(describing: error))")
        }
    }

    func testBindingStore_unknownTopLevelKeyThrows() throws {
        var object = try defaultsObject()
        object["future"] = [String: Any]()
        let error = try assertLoadThrowsAndLeavesFile(JSONSerialization.data(withJSONObject: object))
        guard case let .dataCorrupted(context)? = error as? DecodingError else {
            return XCTFail("\(String(describing: error))")
        }
        XCTAssertTrue(context.debugDescription.contains("future"), context.debugDescription)
    }

    func testBindingStore_unreadableFileThrows() throws {
        let url = makeDirectory().appendingPathComponent("bindings.json")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Data("kept".utf8).write(to: url.appendingPathComponent("inside"))
        XCTAssertThrowsError(try BindingStore.load(from: url)) { error in
            XCTAssertNotEqual((error as? CocoaError)?.code, .fileReadNoSuchFile, "\(error)")
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url.path), ["inside"])
        XCTAssertEqual(try Data(contentsOf: url.appendingPathComponent("inside")), Data("kept".utf8))
    }

    func testBindingStore_unreachableFileThrows() throws {
        let directory = makeDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("bindings.json")
        try FileManager.default.createSymbolicLink(atPath: url.path, withDestinationPath: url.path)
        XCTAssertThrowsError(try BindingStore.load(from: url)) { error in
            XCTAssertNotEqual((error as? CocoaError)?.code, .fileReadNoSuchFile, "\(error)")
        }
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: url.path), url.path)
    }

    func testBindingStore_defaultURLWithoutOverride() throws {
        let url = try BindingStore.defaultURL(environment: [:], fileManager: .default)
        XCTAssertTrue(url.path.hasSuffix("Library/Application Support/Noirpx/bindings.json"), url.path)
    }

    func testBindingStore_defaultURLAbsoluteOverride() throws {
        let directory = makeDirectory()
        let url = try BindingStore.defaultURL(environment: override(directory.path), fileManager: .default)
        XCTAssertEqual(url.standardizedFileURL.path,
                       directory.appendingPathComponent("bindings.json").standardizedFileURL.path)
    }

    func testBindingStore_defaultURLRejectsEmptyOrRelativeOverride() {
        for value in ["", "saves"] {
            XCTAssertThrowsError(
                try BindingStore.defaultURL(environment: override(value), fileManager: .default)
            ) { error in
                XCTAssertEqual(error as? BindingStoreError, .invalidDirectoryOverride(value))
            }
        }
    }

    func testBindingStore_loadUsesAbsoluteOverride() throws {
        let directory = makeDirectory()
        let environment = override(directory.path)
        XCTAssertEqual(try BindingStore.load(environment: environment), .defaults)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))

        let custom = BindingStore(keyboard: [.jump: ["key:99"]])
        try custom.save(to: BindingStore.defaultURL(environment: environment, fileManager: .default))
        XCTAssertEqual(try BindingStore.load(environment: environment), custom)
    }

    func testBindingStore_loadRejectsRelativeOverride() {
        assertLoadRejectsOverride("noirpx-bindings-\(UUID().uuidString)")
    }

    func testBindingStore_loadRejectsEmptyOverride() {
        assertLoadRejectsOverride("")
    }

    func testBindingStore_directoryEnvironmentKeyIsSaveDirLiteral() {
        XCTAssertEqual(BindingStore.directoryEnvironmentKey, "NOIRPX_SAVE_DIR")
    }

    /// A folder path of this test's own, not yet created and removed afterwards.
    private func makeDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }
        return directory
    }

    private func override(_ value: String) -> [String: String] {
        [BindingStore.directoryEnvironmentKey: value]
    }

    private func jsonObject(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func defaultsObject() throws -> [String: Any] {
        try jsonObject(JSONEncoder().encode(BindingStore.defaults))
    }

    /// Writes `data` as the bindings file, expects loading it to throw, and
    /// returns the error.
    @discardableResult
    private func assertLoadThrowsAndLeavesFile(_ data: Data, _ message: String = "") throws -> Error? {
        let directory = makeDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("bindings.json")
        try data.write(to: url)
        var thrown: Error?
        XCTAssertThrowsError(try BindingStore.load(from: url), message) { thrown = $0 }
        XCTAssertEqual(try Data(contentsOf: url), data, message)
        return thrown
    }

    private func assertLoadRejectsOverride(_ value: String) {
        let relative = URL(fileURLWithPath: value.isEmpty ? "bindings.json" : value)
        let existed = FileManager.default.fileExists(atPath: relative.path)
        XCTAssertThrowsError(try BindingStore.load(environment: override(value))) { error in
            XCTAssertEqual(error as? BindingStoreError, .invalidDirectoryOverride(value))
        }
        XCTAssertEqual(FileManager.default.fileExists(atPath: relative.path), existed)
    }
}
