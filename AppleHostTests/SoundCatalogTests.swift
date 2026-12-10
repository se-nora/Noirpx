import AVFoundation
import SimulationCore
import XCTest
@testable import Noirpx

/// The bundled sound catalog, its take decode and preload, seeded take picks,
/// and the per-key gain and retrigger window.
final class SoundCatalogTests: XCTestCase {

    private let catalog = SoundCatalog.load(from: .main)
    private let spellIds = [
        "acid_spray", "blood_boil", "bomb", "dig_bolt", "firebolt", "golden_touch",
        "gunpowder_blast", "ice_shard", "lava_lob", "magic_missile", "steam_cloud", "waterjet",
    ]
    private let center = CellPosition(x: 0, y: 0)

    // MARK: - Manifest

    func testRealBundleManifestParses() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "AudioManifest", withExtension: "json"))
        let parsed = try SoundCatalog(json: Data(contentsOf: url))
        XCTAssertFalse(parsed.sounds.isEmpty)
        XCTAssertEqual(parsed, catalog)
    }

    func testManifestThatCannotPlayIsRejected() {
        XCTAssertThrowsError(try SoundCatalog(json: Data(#"{"version": 2}"#.utf8))) { error in
            XCTAssertEqual(error as? SoundCatalog.ParseError, .unsupportedVersion(2))
        }
        let invalidTakes = [
            "",
            #"{"resource": "a.wav"}"#,
            #"{"resource": "a.m4a"}"#,
            #"{"resource": "a.caf", "startFrame": 0, "frames": 1}"#,
        ]
        for take in invalidTakes {
            let json = #"{"version": 3, "sounds": {"k": {"takes": [\#(take)], "gain": 1}}, "beds": {}}"#
            XCTAssertThrowsError(try SoundCatalog(json: Data(json.utf8)), take) { error in
                XCTAssertEqual(error as? SoundCatalog.ParseError, .invalidSound("k"), take)
            }
        }
    }

    // MARK: - Keys

    func testEveryEventResolvesToAKeyWithTakes() throws {
        let engine = makeEngine(mode: .skipped)
        var events: [(AudioEvent, String)] = []
        for kind in Creature.Kind.allCases {
            let id = species(for: kind).id
            events.append((.creatureHurt(creatureId: 1, position: center, damage: 1, velocity: nil, kind: kind, tick: 1),
                           "creatureHurt-\(id)"))
            events.append((.creatureDeath(creatureId: 1, position: center, velocity: nil, kind: kind, tick: 1),
                           "creatureDeath-\(id)"))
        }
        let castable = RecipeRegistry.blueprintById.filter { !$0.value.flags.contains(.isModifier) }
        XCTAssertEqual(Set(castable.keys), Set(spellIds), "every spell that casts has its own entry here")
        for id in spellIds {
            events.append((spellCast(id), "spellCast-\(id)"))
        }
        events.append((spellCast("no_such_spell"), "spellCast"))
        for (power, key) in [(50, "explosionLow"), (150, "explosionMedium"), (400, "explosionHigh")] {
            events.append((.explosion(center: center, power: power, velocity: nil, tick: 1), key))
        }
        events.append((contact(.water, .solid), "impact-water"))
        events.append((contact(.fire, .solid), "impact-fire"))
        events.append((contact(.acid, .solid), "impact-acid-rock"))
        events.append((contact(.sand, .acid), "impact-acid-sand"))
        events.append((contact(.corpse, .acid), "impact-acid-corpse"))
        events.append((contact(.lava, .water), "impact-lava-water"))
        events.append((contact(.solid, .solid), "impact-rock"))
        events.append((contact(.sand, .sand), "impact-sand"))
        events.append((contact(.lava, .lava), "impact-lava"))

        let takeCounts = engine.loadedTakeCountsForTesting
        for (event, key) in events {
            XCTAssertEqual(engine.soundKeyForTesting(event), key)
            XCTAssertGreaterThan(takeCounts[key] ?? 0, 0, key)
        }
    }

    func testEveryResourceIsInTheBundleAndNoneIsARetiredSound() throws {
        let root = try XCTUnwrap(Bundle.main.resourceURL)
        let takes = catalog.sounds.values.flatMap(\.takes).map(\.resource)
        for resource in takes + catalog.beds.values.map(\.resource) {
            XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(resource).path), resource)
        }
        XCTAssertEqual(Set(takes.filter { $0.hasSuffix(".caf") }), ["material-contact.caf"])
        XCTAssertEqual(Set(takes.filter { $0.hasSuffix(".m4a") }).count, 196)
    }

    func testEveryKeyDecodesAllItsTakes() {
        let engine = makeEngine(mode: .skipped)
        XCTAssertEqual(engine.loadedTakeCountsForTesting, catalog.sounds.mapValues(\.takes.count))
    }

    func testContactKeysPlayTheirSourceRegions() throws {
        let acidFrames: [UInt32] = [77_207, 83_719, 61_516, 61_255]
        let contacts: [(key: String, sound: String, frames: [UInt32])] = [
            ("impact-acid-rock", "acid_sizzle", acidFrames),
            ("impact-acid-sand", "acid_sizzle", acidFrames),
            ("impact-acid-corpse", "acid_sizzle", acidFrames),
            ("impact-lava-water", "steam_hiss", [85_429, 85_320, 77_142, 69_245]),
            ("impact-rock", "rock_crumble", [72_852, 68_887, 68_266, 68_676, 70_078]),
            ("impact-sand", "sand_pour", [62_126, 68_670, 63_674, 60_093]),
            ("impact-lava", "lava_bubble", [60_624, 63_846, 62_323, 84_541]),
        ]
        let takeCounts = makeEngine(mode: .skipped).loadedTakeCountsForTesting
        let loader = AudioAssetLoader()
        var acidGains: Set<Float> = []
        for (key, name, frames) in contacts {
            let sound = try XCTUnwrap(catalog.sounds[key], key)
            let expected = frames.enumerated().map {
                SoundCatalog.Take(resource: "sfx/material/\(name)_\($0.offset + 1).m4a", startFrame: 0, frames: $0.element)
            }
            XCTAssertEqual(sound.takes, expected, key)
            XCTAssertEqual(sound.retriggerTicks, 45, key)
            XCTAssertEqual(takeCounts[key], frames.count, key)
            if name == "acid_sizzle" { acidGains.insert(sound.gain) }
            for take in sound.takes {
                let buffer = try XCTUnwrap(loader.loadTake(take, gain: sound.gain), take.resource)
                XCTAssertEqual(buffer.frameLength, take.frames, take.resource)
                let samples = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
                XCTAssertLessThanOrEqual(samples.map(abs).max() ?? 0, 1, take.resource)
            }
        }
        XCTAssertEqual(acidGains.count, 1, "\(acidGains)")
    }

    // MARK: - Take decode

    /// The window is 20 ms: two takes open quietly and first exceed the floor
    /// after 10 ms.
    func testEveryTakeDecodesToMonoFramesThatStartWithSound() throws {
        let loader = AudioAssetLoader()
        let takes = Dictionary(catalog.sounds.values.flatMap(\.takes).map { ($0.resource, $0) },
                               uniquingKeysWith: { first, _ in first })
        for (resource, take) in takes where resource.hasSuffix(".m4a") {
            let buffer = try XCTUnwrap(loader.loadTake(take, gain: 1), resource)
            XCTAssertEqual(buffer.format.commonFormat, .pcmFormatFloat32, resource)
            XCTAssertEqual(buffer.format.sampleRate, 44_100, resource)
            XCTAssertEqual(buffer.format.channelCount, 1, resource)
            XCTAssertEqual(buffer.frameLength, take.frames, resource)
            let head = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: min(882, Int(buffer.frameLength)))
            XCTAssertGreaterThan(head.map(abs).max() ?? 0, 0.001, resource)
        }
    }

    // MARK: - Preload

    func testPreloadRunsOffTheCallingThreadAndEventsBeforeItAreSilent() {
        let loader = GatedLoader()
        defer { loader.open() }
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                 engineStartMode: .deterministic,
                                 assetLoader: loader,
                                 soundCatalog: stubCatalog(["materialContact"], gain: 1),
                                 preloadSynchronously: false)

        engine.play(contact(.sand, .solid, tick: 1))
        XCTAssertEqual(engine.renderDeterministicBuffer()?.frameLength, 0)

        loader.open()
        engine.waitForPreloadForTesting()
        engine.play(contact(.sand, .solid, tick: 100))
        XCTAssertEqual(engine.renderDeterministicBuffer()?.frameLength, AVAudioFrameCount(GatedLoader.frames))
        XCTAssertEqual(loader.mainThreadLoads, [false], "one take, decoded off the calling thread")
    }

    // MARK: - Take variation

    func testPickerHearsEveryTakeAndNeverRepeats() {
        var picker = TakePicker(seed: 7)
        let picks = (0..<50).map { _ in picker.next(key: "k", count: 4) }
        XCTAssertEqual(Set(picks), [0, 1, 2, 3])
        XCTAssertFalse(zip(picks, picks.dropFirst()).contains { $0 == $1 }, "\(picks)")
        XCTAssertEqual((0..<5).map { _ in picker.next(key: "single", count: 1) }, [0, 0, 0, 0, 0])
    }

    func testSeededEnginePlaysEveryTakeAndRendersTheSameBytes() throws {
        func render() throws -> (picks: [Int], samples: [Float]) {
            let engine = makeEngine(mode: .deterministic)
            XCTAssertEqual(engine.loadedTakeCountsForTesting["spellCast-firebolt"], 4)
            var picks: [Int] = []
            for play in 0..<50 {
                engine.play(spellCast("firebolt", tick: UInt64(play * 10)))
                engine.drainPendingForTesting()
                picks.append(try XCTUnwrap(engine.lastPickedTakesForTesting["spellCast-firebolt"]))
            }
            let buffer = try XCTUnwrap(engine.renderDeterministicBuffer())
            return (picks, Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))))
        }
        let first = try render()
        let second = try render()

        XCTAssertEqual(Set(first.picks), [0, 1, 2, 3])
        XCTAssertFalse(zip(first.picks, first.picks.dropFirst()).contains { $0 == $1 }, "\(first.picks)")
        XCTAssertEqual(first.picks, second.picks)
        XCTAssertFalse(first.samples.isEmpty)
        XCTAssertEqual(first.samples.map(\.bitPattern), second.samples.map(\.bitPattern))
    }

    func testConsecutiveContactsPlayDifferentTakes() throws {
        let contacts: [(key: String, material: Material, secondary: Material)] = [
            ("impact-acid-rock", .acid, .solid),
            ("impact-lava-water", .lava, .water),
            ("impact-rock", .solid, .solid),
            ("impact-sand", .sand, .sand),
            ("impact-lava", .lava, .lava),
        ]
        for (key, material, secondary) in contacts {
            let engine = makeEngine(mode: .deterministic)
            let takeCount = try XCTUnwrap(catalog.sounds[key], key).takes.count
            var picks: [Int] = []
            for play in 0..<50 {
                engine.play(contact(material, secondary, tick: UInt64(play * 50)))
                engine.drainPendingForTesting()
                picks.append(try XCTUnwrap(engine.lastPickedTakesForTesting[key], key))
            }
            XCTAssertEqual(picks.count, 50, key)
            XCTAssertEqual(Set(picks), Set(0..<takeCount), key)
            XCTAssertFalse(zip(picks, picks.dropFirst()).contains { $0 == $1 }, "\(key) \(picks)")
        }
    }

    // MARK: - Gain and retrigger window

    func testGainScalesTheSamplesAndLeavesTheSinkVolume() throws {
        func render(gain: Float) throws -> (sample: Float, volume: Float) {
            let router = AudioRouter(storage: InMemoryAudioSettingsStorage())
            let volumes = VolumeCollector()
            router.deterministicSink = { _, volume, _, _, _ in volumes.append(volume) }
            let engine = AudioEngine(router: router, engineStartMode: .deterministic,
                                     assetLoader: GatedLoader(isOpen: true),
                                     soundCatalog: stubCatalog(["materialContact"], gain: gain))
            engine.play(contact(.sand, .solid))
            let buffer = try XCTUnwrap(engine.renderDeterministicBuffer())
            return (buffer.floatChannelData![0][0], try XCTUnwrap(volumes.all.first))
        }
        let half = try render(gain: 0.5)
        let unity = try render(gain: 1)

        XCTAssertGreaterThan(half.volume, 0)
        XCTAssertEqual(half.sample, 0.25 * half.volume)
        XCTAssertEqual(half.volume, unity.volume)
    }

    func testFireImpactRetriggersOnlyAfterItsOwnWindow() {
        func plays(secondTick: UInt64) -> Int {
            let router = AudioRouter(storage: InMemoryAudioSettingsStorage())
            let volumes = VolumeCollector()
            router.deterministicSink = { _, volume, _, _, _ in volumes.append(volume) }
            let engine = AudioEngine(router: router, engineStartMode: .deterministic)
            engine.play(contact(.fire, .solid, tick: 0))
            engine.play(contact(.fire, .solid, tick: secondTick))
            engine.drainPendingForTesting()
            return volumes.all.count
        }
        XCTAssertEqual(plays(secondTick: 10), 1)
        XCTAssertEqual(plays(secondTick: 46), 2)
    }

    func testContactsRetriggerOnlyAfterTheirWindow() {
        func plays(_ material: Material, _ secondary: Material, secondTick: UInt64, secondPosition: CellPosition) -> Int {
            let router = AudioRouter(storage: InMemoryAudioSettingsStorage())
            let volumes = VolumeCollector()
            router.deterministicSink = { _, volume, _, _, _ in volumes.append(volume) }
            let engine = AudioEngine(router: router, engineStartMode: .deterministic)
            engine.play(contact(material, secondary, tick: 0))
            engine.play(contact(material, secondary, tick: secondTick, position: secondPosition))
            engine.drainPendingForTesting()
            return volumes.all.count
        }
        let otherBucket = CellPosition(x: 32, y: 0)
        for (material, secondary) in [(Material.acid, Material.solid), (.water, .lava),
                                      (.solid, .gold), (.sand, .solid), (.lava, .lava)] {
            let name = "\(material.assetName)+\(secondary.assetName)"
            XCTAssertEqual(plays(material, secondary, secondTick: 44, secondPosition: center), 1, name)
            XCTAssertEqual(plays(material, secondary, secondTick: 45, secondPosition: center), 2, name)
            XCTAssertEqual(plays(material, secondary, secondTick: 44, secondPosition: otherBucket), 2, name)
        }
    }

    // MARK: - Memory

    func testDecodedSoundsFitTheMemoryBudget() {
        let bytes = makeEngine(mode: .skipped).decodedSoundBytesForTesting
        print(String(format: "Decoded sound effects: %d bytes (%.2f MiB)", bytes, Double(bytes) / 1_048_576))
        XCTAssertGreaterThan(bytes, 0)
        XCTAssertLessThanOrEqual(bytes, 48 * 1_048_576)
    }

    // MARK: - Helpers

    private func makeEngine(mode: AudioEngine.EngineStartMode) -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: mode)
    }

    private func spellCast(_ spellId: String, tick: UInt64 = 1) -> AudioEvent {
        .spellCast(origin: center, spellId: spellId, velocity: nil, tick: tick)
    }

    private func contact(_ material: Material, _ secondary: Material, tick: UInt64 = 1,
                         position: CellPosition? = nil) -> AudioEvent {
        .materialContact(material: material, secondaryMaterial: secondary, position: position ?? center,
                         intensity: 255, tick: tick)
    }

    private func stubCatalog(_ keys: [String], gain: Float) -> SoundCatalog {
        let take = SoundCatalog.Take(resource: "stub.caf", startFrame: nil, frames: nil)
        let sound = SoundCatalog.Sound(takes: [take], gain: gain, retriggerTicks: SoundCatalog.defaultRetriggerTicks)
        return SoundCatalog(sounds: Dictionary(uniqueKeysWithValues: keys.map { ($0, sound) }), beds: [:])
    }
}

/// Serves a constant 0.5 buffer once opened; a load blocks until then and
/// records whether it ran on the main thread.
private final class GatedLoader: AudioAssetLoading, @unchecked Sendable {
    static let frames = 64

    private let gate = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var threads: [Bool] = []
    var mainThreadLoads: [Bool] { lock.withLock { threads } }

    init(isOpen: Bool = false) {
        if isOpen { open() }
    }

    func open() {
        gate.signal()
    }

    func load(named name: String) -> AVAudioPCMBuffer? {
        lock.withLock { threads.append(Thread.isMainThread) }
        gate.wait()
        gate.signal()
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Self.frames))!
        buffer.frameLength = AVAudioFrameCount(Self.frames)
        for index in 0..<Self.frames { buffer.floatChannelData![0][index] = 0.5 }
        return buffer
    }
}

/// Thread-safe collector for `AudioRouter.deterministicSink` volumes.
private final class VolumeCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var volumes: [Float] = []
    var all: [Float] { lock.withLock { volumes } }
    func append(_ volume: Float) { lock.withLock { volumes.append(volume) } }
}
