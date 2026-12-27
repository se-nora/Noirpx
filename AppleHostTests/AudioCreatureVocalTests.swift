import XCTest
import AVFoundation
@testable import SimulationCore
@testable import Noirpx

/// Tests for the per-species creature vocal keys and their fallbacks, and
/// playback that never reads a file.
final class AudioCreatureVocalTests: XCTestCase {

    private let center = CellPosition(x: 1, y: 2)

    /// Catalog id per kind, written out so a renamed id or a changed
    /// `species(for:)` mapping fails here instead of silently renaming files.
    private let expectedSpeciesIds: [Creature.Kind: String] = [
        .crawler: "crawler", .basher: "basher", .scuttler: "scuttler",
        .bounder: "bounder", .skitter: "skitter", .emberwing: "emberwing",
        .slimeskimmer: "slimeskimmer", .crystalstalker: "crystalstalker",
        .spitling: "spitling", .chargeshade: "chargeshade", .burstback: "burstback",
        .turretmoth: "turretmoth", .healmender: "healmender", .cowardmite: "cowardmite",
        .suicidegrub: "suicidegrub", .smallWorm: "smallworm", .largeWorm: "largeworm",
        .broodmaw: "broodmaw", .broodmite: "broodmite", .splitwing: "splitwing",
        .splitling: "splitling", .hexmage: "hexmage",
        .summoner: "summoner", .minion: "minion",
    ]

    private func makeEngine(assetLoader: AudioAssetLoading = AudioAssetLoader(),
                            catalog: SoundCatalog? = nil) -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                    engineStartMode: .skipped,
                    assetLoader: assetLoader,
                    soundCatalog: catalog)
    }

    /// One `.caf` take per key, named after the key.
    private func stubCatalog(_ keys: [String]) -> SoundCatalog {
        SoundCatalog(sounds: Dictionary(uniqueKeysWithValues: keys.map { key in
            (key, SoundCatalog.Sound(takes: [SoundCatalog.Take(resource: "\(key).caf", startFrame: nil, frames: nil)],
                                     gain: 1, retriggerTicks: SoundCatalog.defaultRetriggerTicks))
        }), beds: [:])
    }

    private func hurt(_ kind: Creature.Kind, tick: UInt64 = 1) -> AudioEvent {
        .creatureHurt(creatureId: 1, position: center, damage: 1, velocity: nil, kind: kind, tick: tick)
    }

    private func death(_ kind: Creature.Kind, tick: UInt64 = 1) -> AudioEvent {
        .creatureDeath(creatureId: 1, position: center, velocity: nil, kind: kind, tick: tick)
    }

    // MARK: - Species keys

    func testEveryKindResolvesToItsSpeciesKey() throws {
        let engine = makeEngine()
        let takeCounts = engine.loadedTakeCountsForTesting
        for kind in Creature.Kind.allCases {
            let id = try XCTUnwrap(expectedSpeciesIds[kind], "\(kind): no expected id")
            XCTAssertEqual(species(for: kind).id, id, "\(kind): species id")
            XCTAssertEqual(engine.soundKeyForTesting(hurt(kind)), "creatureHurt-\(id)")
            XCTAssertEqual(engine.soundKeyForTesting(death(kind)), "creatureDeath-\(id)")
            XCTAssertGreaterThan(takeCounts["creatureHurt-\(id)"] ?? 0, 0, "\(kind): hurt takes")
            XCTAssertGreaterThan(takeCounts["creatureDeath-\(id)"] ?? 0, 0, "\(kind): death takes")
        }
    }

    func testMissingSpeciesKeyFallsBackToGenericThenSilent() {
        let engine = makeEngine(assetLoader: StubAudioAssetLoader(missing: []),
                                catalog: stubCatalog(["creatureHurt", "creatureDeath", "creatureHurt-crawler"]))
        XCTAssertEqual(engine.soundKeyForTesting(hurt(.crawler)), "creatureHurt-crawler")
        XCTAssertEqual(engine.soundKeyForTesting(death(.crawler)), "creatureDeath")
        XCTAssertEqual(engine.soundKeyForTesting(hurt(.basher)), "creatureHurt")

        let empty = makeEngine(assetLoader: StubAudioAssetLoader(missing: []), catalog: .empty)
        XCTAssertNil(empty.soundKeyForTesting(hurt(.crawler)))
        XCTAssertNil(empty.soundKeyForTesting(death(.crawler)))
    }

    func testSpeciesTakeThatFailsToLoadIsSilentAndReadOnce() {
        let loader = StubAudioAssetLoader(missing: ["creatureDeath-basher"])
        let engine = makeEngine(assetLoader: loader,
                                catalog: stubCatalog(["creatureDeath", "creatureDeath-basher"]))
        XCTAssertNil(engine.loadedTakeCountsForTesting["creatureDeath-basher"])
        for tick in UInt64(1)...3 {
            engine.play(death(.basher, tick: tick * 100))
        }
        engine.drainPendingForTesting()
        XCTAssertEqual(engine.lastPickedTakesForTesting, [:], "no generic take stands in")
        XCTAssertEqual(loader.count("creatureDeath-basher"), 1)
    }

    // MARK: - Playback reads no file

    func testPlayLoadsNothingAfterPreload() {
        let loader = StubAudioAssetLoader(missing: [])
        let engine = makeEngine(assetLoader: loader)
        engine.waitForPreloadForTesting()
        let loadsAtPreload = loader.totalCount
        XCTAssertGreaterThan(loadsAtPreload, 0)

        for index in 0..<100 {
            let tick = UInt64(index * 100)
            let position = CellPosition(x: 32 * index, y: 0)
            let kind = Creature.Kind.allCases[index % Creature.Kind.allCases.count]
            let material = Material.allCases[index % Material.allCases.count]
            engine.play(.creatureHurt(creatureId: 1, position: position, damage: 1, velocity: nil, kind: kind, tick: tick))
            engine.play(.creatureDeath(creatureId: 1, position: position, velocity: nil, kind: kind, tick: tick))
            engine.play(.explosion(center: position, power: 50, velocity: nil, tick: tick))
            engine.play(.spellCast(origin: position, spellId: "firebolt", velocity: nil, tick: tick))
            engine.play(.materialContact(material: material, secondaryMaterial: .water,
                                         position: position, intensity: 255, tick: tick))
            engine.drainPendingForTesting()
        }
        XCTAssertEqual(loader.totalCount, loadsAtPreload)
    }

    // MARK: - Playback hook tests (tick thread, zero I/O)

    func testPlayCreatureHurtReachesTheSinkForEveryKind() async throws {
        let engine = makeEngine()
        let captured = SinkCollector()
        engine.router.sink = { id, vol, pan in captured.append(id, vol, pan) }
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        for kind in Creature.Kind.allCases {
            captured.removeAll()
            engine.play(.creatureHurt(creatureId: 1, position: center, damage: 1, velocity: nil, kind: kind, tick: 1))
            try await drainExpectation(on: engine, sink: captured, expectedCount: 1)
            XCTAssertEqual(captured.all.count, 1, "Should play hurt for \(kind)")
            XCTAssertEqual(captured.all[0].0, .creatureHurt)
        }
    }

    func testPlayCreatureDeathReachesTheSinkForEveryKind() async throws {
        let engine = makeEngine()
        let captured = SinkCollector()
        engine.router.sink = { id, vol, pan in captured.append(id, vol, pan) }
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        for kind in Creature.Kind.allCases {
            captured.removeAll()
            engine.play(.creatureDeath(creatureId: 1, position: center, velocity: nil, kind: kind, tick: 1))
            try await drainExpectation(on: engine, sink: captured, expectedCount: 1)
            XCTAssertEqual(captured.all.count, 1, "Should play death for \(kind)")
            XCTAssertEqual(captured.all[0].0, .creatureDeath)
        }
    }

    func testCreatureVocalCooldownPerSpecies() async throws {
        let engine = makeEngine()
        let captured = SinkCollector()
        engine.router.sink = { id, vol, pan in captured.append(id, vol, pan) }
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        // Same position, same species: should be suppressed by cooldown (4 ticks)
        for _ in 0..<4 {
            engine.play(.creatureHurt(creatureId: 1, position: center, damage: 1, velocity: nil, kind: .crawler, tick: 1))
        }
        try await drainExpectation(on: engine, sink: captured, expectedCount: 1)
        XCTAssertEqual(captured.all.count, 1, "4 rapid hurts for same species at same position should be cooldown-suppressed")

        // Different species at same position: should play (different catalog key)
        engine.play(.creatureHurt(creatureId: 2, position: center, damage: 1, velocity: nil, kind: .basher, tick: 2))
        try await drainExpectation(on: engine, sink: captured, expectedCount: 2)
        XCTAssertEqual(captured.all.count, 2, "Different species should bypass cooldown")

        // Different position (different 16x16 bucket): should play
        engine.play(.creatureHurt(creatureId: 3, position: CellPosition(x: 32, y: 0), damage: 1, velocity: nil, kind: .crawler, tick: 3))
        try await drainExpectation(on: engine, sink: captured, expectedCount: 3)
        XCTAssertEqual(captured.all.count, 3, "Different bucket should bypass cooldown")
    }

    // MARK: - Helpers

    private func drainExpectation(on engine: AudioEngine, sink: SinkCollector, expectedCount: Int, timeout: TimeInterval = hostTestHangLimit) async throws {
        let start = CFAbsoluteTimeGetCurrent()
        while CFAbsoluteTimeGetCurrent() - start < timeout {
            try await Task.sleep(nanoseconds: 5_000_000)
            if sink.count >= expectedCount { return }
        }
        throw TestError.drainTimeout
    }

    private enum TestError: Error { case drainTimeout }
}

private final class SinkCollector: @unchecked Sendable {
    let lock = NSLock()
    private var items: [(AudioRouter.SoundID, Float, Float)] = []

    func append(_ id: AudioRouter.SoundID, _ vol: Float, _ pan: Float) {
        lock.lock(); defer { lock.unlock() }
        items.append((id, vol, pan))
    }

    var all: [(AudioRouter.SoundID, Float, Float)] {
        lock.lock(); defer { lock.unlock() }
        return items
    }

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return items.count
    }

    func removeAll() {
        lock.lock(); defer { lock.unlock() }
        items.removeAll()
    }
}

/// Counts every load by name and serves one non-silent float32 44.1 kHz mono
/// buffer per name (the same object on every call), or nil for missing names.
private final class StubAudioAssetLoader: AudioAssetLoading, @unchecked Sendable {
    private let lock = NSLock()
    private let missing: Set<String>
    private var counts: [String: Int] = [:]
    private var buffers: [String: AVAudioPCMBuffer] = [:]

    init(missing: Set<String>) {
        self.missing = missing
    }

    func load(named name: String) -> AVAudioPCMBuffer? {
        lock.lock(); defer { lock.unlock() }
        counts[name, default: 0] += 1
        return cachedBuffer(name)
    }

    func count(_ name: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        return counts[name] ?? 0
    }

    var totalCount: Int {
        lock.lock(); defer { lock.unlock() }
        return counts.values.reduce(0, +)
    }

    private func cachedBuffer(_ name: String) -> AVAudioPCMBuffer? {
        if missing.contains(name) { return nil }
        if let cached = buffers[name] { return cached }
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 64)!
        buffer.frameLength = 64
        let channel = buffer.floatChannelData![0]
        for i in 0..<64 { channel[i] = 0.25 }
        buffers[name] = buffer
        return buffer
    }
}
