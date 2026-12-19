import AVFoundation
import CryptoKit
import XCTest
@testable import SimulationCore
@testable import Noirpx

/// One `AudioRouter.deterministicSink` call.
private struct GoldenRecord: Equatable {
    let soundID: AudioRouter.SoundID
    let volume: Float
    let pan: Float
    let tick: UInt64
    let rate: Float
}

/// Thread-safe collector for `AudioRouter.deterministicSink` (invoked on audioQueue).
private final class GoldenCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [GoldenRecord] = []

    func append(_ record: GoldenRecord) {
        lock.lock(); defer { lock.unlock() }
        items.append(record)
    }

    var all: [GoldenRecord] {
        lock.lock(); defer { lock.unlock() }
        return items
    }
}

/// Pins `AudioEngine.renderDeterministicBuffer()` of a fixed 1000-event
/// sequence to a SHA256. See docs/audio-deterministic.md.
final class AudioDeterministicGoldenTests: XCTestCase {

    /// SHA256 of the channel-0 float32 bytes of the golden render.
    static let goldenSHA256 = "2c5905a7c80292565f5838ec10f4baa8fff5870e5ff14191972b78ad274e30ae"

    // MARK: - Golden sequence

    private static let spellIds = ["magic_missile", "firebolt", "acid_spray", "ice_shard", "spark"]
    private static let kinds: [Creature.Kind] = [
        .crawler, .basher, .emberwing, .spitling, .smallWorm, .broodmaw, .splitling,
    ]
    private static let materials: [Material] = [
        .solid, .sand, .water, .fire, .lava, .acid, .corpse, .steam,
    ]

    /// Event `index` of the golden sequence, built from index arithmetic only.
    /// `tick` and `intensity` override the defaults for perturbation tests.
    static func goldenEvent(_ index: Int, tick: UInt64? = nil, intensity: UInt8? = nil) -> AudioEvent {
        let tick = tick ?? UInt64(500 + index / 4)
        let position = CellPosition(x: (index * 37) % 640 - 320, y: (index * 13) % 320 - 160)
        let slot = index / 5
        switch index % 5 {
        case 0:
            return .explosion(center: position, power: [50, 150, 400][slot % 3], velocity: nil, tick: tick)
        case 1:
            return .spellCast(origin: position, spellId: spellIds[slot % spellIds.count], velocity: nil, tick: tick)
        case 2:
            return .creatureHurt(creatureId: UInt64(index), position: position, damage: 3, velocity: nil,
                                 kind: kinds[slot % kinds.count], tick: tick)
        case 3:
            return .creatureDeath(creatureId: UInt64(index), position: position, velocity: nil,
                                  kind: kinds[slot % kinds.count], tick: tick)
        default:
            return .materialContact(material: materials[slot % materials.count],
                                    secondaryMaterial: materials[(slot / materials.count + slot) % materials.count],
                                    position: position, intensity: intensity ?? UInt8(64 + index % 192), tick: tick)
        }
    }

    static func goldenSequence() -> [AudioEvent] {
        (0..<1000).map { goldenEvent($0) }
    }

    // MARK: - Render and hash

    private func render(_ events: [AudioEvent]) -> (AVAudioPCMBuffer, [GoldenRecord]) {
        let router = AudioRouter(storage: InMemoryAudioSettingsStorage())
        let collector = GoldenCollector()
        router.deterministicSink = { soundID, volume, pan, tick, rate in
            collector.append(GoldenRecord(soundID: soundID, volume: volume, pan: pan,
                                          tick: tick, rate: rate))
        }
        let engine = AudioEngine(router: router, engineStartMode: .deterministic)
        engine.setDrainEnabled(false)
        for event in events { engine.play(event) }
        // In .deterministic mode, renderDeterministicBuffer() drains regardless of drainEnabled.
        return (engine.renderDeterministicBuffer(forcedRate: 1.0)!, collector.all)
    }

    static func pcmBytes(_ buffer: AVAudioPCMBuffer) -> Data {
        Data(bytes: buffer.floatChannelData![0], count: Int(buffer.frameLength) * MemoryLayout<Float>.size)
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func goldenMismatchMessage(expected: String, actual: String, frameLength: AVAudioFrameCount) -> String? {
        guard expected != actual else { return nil }
        return "deterministic audio golden hash mismatch: expected \(expected), actual \(actual), "
            + "frameLength \(frameLength). If the audio change is intended, replace goldenSHA256 in "
            + "AppleHostTests/AudioDeterministicGoldenTests.swift with the actual hash; see "
            + "docs/audio-deterministic.md. If no audio asset, catalog or mixer change is involved, "
            + "the OS audio decoder (AAC) may have changed: regenerate and record the macOS version."
    }

    func assertMatchesGolden(actual: String, expected: String, frameLength: AVAudioFrameCount,
                             file: StaticString = #filePath, line: UInt = #line) {
        if let message = Self.goldenMismatchMessage(expected: expected, actual: actual, frameLength: frameLength) {
            XCTFail(message, file: file, line: line)
        }
    }

    // MARK: - Tests

    func testGoldenConstantIsSixtyFourLowercaseHexCharacters() {
        let golden = Self.goldenSHA256
        XCTAssertEqual(golden.count, 64)
        XCTAssertTrue(golden.allSatisfy { "0123456789abcdef".contains($0) }, golden)
    }

    func testRenderMatchesGoldenSHA256() {
        let (buffer, _) = render(Self.goldenSequence())
        assertMatchesGolden(actual: Self.sha256Hex(Self.pcmBytes(buffer)),
                            expected: Self.goldenSHA256, frameLength: buffer.frameLength)
    }

    /// Both engines share `TakeCache.shared`, so decoder determinism is only
    /// shown across separate processes (the golden hash in every run).
    func testTwoEnginesRenderIdenticalHashesCoveringEveryEventKind() {
        let events = Self.goldenSequence()
        XCTAssertEqual(events.count, 1000)
        let (first, firstTrace) = render(events)
        let (second, secondTrace) = render(events)
        XCTAssertEqual(Self.sha256Hex(Self.pcmBytes(first)), Self.sha256Hex(Self.pcmBytes(second)))
        XCTAssertEqual(firstTrace, secondTrace)
        XCTAssertGreaterThan(first.frameLength, 0)
        XCTAssertTrue(Self.pcmBytes(first).contains { $0 != 0 }, "the render is silent")
        let soundIDs = Set(firstTrace.map(\.soundID))
        let expected: [AudioRouter.SoundID] = [
            .explosionLow, .explosionMedium, .explosionHigh, .spellCast,
            .creatureHurt, .creatureDeath, .materialContact,
        ]
        for soundID in expected {
            XCTAssertTrue(soundIDs.contains(soundID), "\(soundID) is missing from the trace")
        }
        XCTAssertTrue(firstTrace.allSatisfy { $0.rate == 1.0 })
    }

    /// The later tick is legal: only `tick >= first tick` is enforced and the
    /// cooldown restarts on earlier ticks (AudioEngine.swift:1086, 1135).
    func testMovingOneEventToAnotherTickChangesTheHash() {
        let (base, baseTrace) = render(Self.goldenSequence())
        let explosions: Set<AudioRouter.SoundID> = [.explosionLow, .explosionMedium, .explosionHigh]
        XCTAssertTrue(baseTrace.contains { $0.tick == 625 && explosions.contains($0.soundID) },
                      "event 500 is not an explosion record at tick 625")
        var events = Self.goldenSequence()
        events[500] = Self.goldenEvent(500, tick: 640)
        let (moved, _) = render(events)
        let movedHash = Self.sha256Hex(Self.pcmBytes(moved))
        XCTAssertNotEqual(movedHash, Self.goldenSHA256)
        XCTAssertNotEqual(movedHash, Self.sha256Hex(Self.pcmBytes(base)))
    }

    func testChangingOneEventFieldChangesTheHash() {
        let (base, baseTrace) = render(Self.goldenSequence())
        XCTAssertTrue(baseTrace.contains { $0.tick == 626 && $0.soundID == .materialContact },
                      "event 504 is not a materialContact record at tick 626")
        let original = UInt8(64 + 504 % 192)
        var events = Self.goldenSequence()
        events[504] = Self.goldenEvent(504, intensity: original + 1)
        let (changed, _) = render(events)
        let changedHash = Self.sha256Hex(Self.pcmBytes(changed))
        XCTAssertNotEqual(changedHash, Self.goldenSHA256)
        XCTAssertNotEqual(changedHash, Self.sha256Hex(Self.pcmBytes(base)))
    }

    func testFlippingOneSampleBitChangesTheHash() {
        let (base, _) = render(Self.goldenSequence())
        var bytes = Self.pcmBytes(base)
        XCTAssertFalse(bytes.isEmpty)
        let baseHash = Self.sha256Hex(bytes)
        bytes[bytes.count / 2] ^= 0x01
        XCTAssertNotEqual(Self.sha256Hex(bytes), baseHash)
    }

    func testMismatchMessageNamesBothHashesFrameLengthAndRegenerationStep() {
        let expected = String(repeating: "a", count: 64)
        XCTAssertNil(Self.goldenMismatchMessage(expected: expected, actual: expected, frameLength: 1234))
        let actual = String(repeating: "b", count: 64)
        let message = Self.goldenMismatchMessage(expected: expected, actual: actual, frameLength: 1234)
        let text = message ?? ""
        for fragment in [expected, actual, "frameLength 1234", "goldenSHA256",
                         "AppleHostTests/AudioDeterministicGoldenTests.swift",
                         "docs/audio-deterministic.md", "decoder"] {
            XCTAssertTrue(text.contains(fragment), "message lacks \(fragment): \(text)")
        }
    }

    func testAssertMatchesGoldenFailsOnWrongExpectedHash() {
        let actual = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
        let options = XCTExpectedFailure.Options()
        options.isStrict = true
        options.issueMatcher = { $0.compactDescription.contains(actual) && $0.compactDescription.contains("frameLength 7") }
        XCTExpectFailure("a wrong golden hash must fail", options: options) {
            assertMatchesGolden(actual: actual, expected: String(repeating: "0", count: 64), frameLength: 7)
        }
    }
}
