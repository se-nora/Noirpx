import XCTest
import MetalKit
import SimulationCore
@testable import Noirpx

/// Fake graphics sink for testing `apply(on:)`.
@MainActor
final class FakeGraphicsSink: GraphicsSettingsSink {
    var vsync: Bool?
    var fpsCap: Int?

    func setVsync(_ enabled: Bool) { vsync = enabled }
    func setFPSCap(_ cap: Int) { fpsCap = cap }
}

final class SettingsStoreTests: XCTestCase {

    // MARK: - Round-trip persistence

    func testRoundTripPersistence() {
        let storage = InMemorySettingsStorage()
        let audioRouter = AudioRouter(storage: InMemoryAudioSettingsStorage())

        // First store writes values.
        let store1 = SettingsStore(storage: storage, audioRouter: audioRouter)
        store1.setVsync(false)
        store1.setFPSCap(144)
        store1.setPixelLook(false)
        store1.setRemap(["moveLeft": "KeyA", "moveRight": "KeyD"])
        store1.setTextScale(1.5)
        store1.setReducedMotion(true)
        store1.setHighContrast(true)
        store1.setColorblindMode("protanopia")

        // New store over same storage reads them back.
        let store2 = SettingsStore(storage: storage, audioRouter: audioRouter)

        XCTAssertEqual(store2.vsyncEnabled, false)
        XCTAssertEqual(store2.fpsCap, 144)
        XCTAssertEqual(store2.pixelLook, false)
        XCTAssertEqual(store2.remap, ["moveLeft": "KeyA", "moveRight": "KeyD"])
        XCTAssertEqual(store2.textScale, 1.5, accuracy: 0.001)
        XCTAssertEqual(store2.reducedMotion, true)
        XCTAssertEqual(store2.highContrast, true)
        XCTAssertEqual(store2.colorblindMode, "protanopia")
    }

    // MARK: - Fresh-install defaults

    func testDefaultsOnFreshInstall() {
        let storage = InMemorySettingsStorage()
        let audioRouter = AudioRouter(storage: InMemoryAudioSettingsStorage())
        let store = SettingsStore(storage: storage, audioRouter: audioRouter)

        XCTAssertEqual(store.vsyncEnabled, true)
        XCTAssertEqual(store.fpsCap, 60)
        XCTAssertEqual(store.pixelLook, true)
        XCTAssertEqual(store.remap, [:])
        XCTAssertEqual(store.textScale, 1.0, accuracy: 0.001)
        XCTAssertEqual(store.reducedMotion, false)
        XCTAssertEqual(store.highContrast, false)
        XCTAssertEqual(store.colorblindMode, "none")
    }

    // MARK: - apply(on:) writes to sink

    @MainActor
    func testApplyCallsSink() {
        let storage = InMemorySettingsStorage()
        let audioRouter = AudioRouter(storage: InMemoryAudioSettingsStorage())
        let store = SettingsStore(storage: storage, audioRouter: audioRouter)
        store.setVsync(false)
        store.setFPSCap(120)

        let sink = FakeGraphicsSink()
        store.apply(on: sink)

        XCTAssertEqual(sink.vsync, false)
        XCTAssertEqual(sink.fpsCap, 120)
    }

    // MARK: - apply(on: nil) does not touch sink

    @MainActor
    func testApplyWithNilSinkDoesNotTouchSink() {
        let storage = InMemorySettingsStorage()
        let audioRouter = AudioRouter(storage: InMemoryAudioSettingsStorage())
        let store = SettingsStore(storage: storage, audioRouter: audioRouter)

        // Should not crash or invoke anything.
        store.apply(on: nil)
    }

    // MARK: - InMemorySettingsStorage nil-check

    func testInMemoryStorageNilCheck() {
        let storage = InMemorySettingsStorage()
        storage.set(false, forKey: "noirpx.settings.graphics.vsync") // pre-populate

        let audioRouter = AudioRouter(storage: InMemoryAudioSettingsStorage())
        let store = SettingsStore(storage: storage, audioRouter: audioRouter)

        // registerDefaults must not overwrite the pre-populated false.
        XCTAssertEqual(store.vsyncEnabled, false)
    }

    // MARK: - Clamping

    func testClamping() {
        let storage = InMemorySettingsStorage()
        let audioRouter = AudioRouter(storage: InMemoryAudioSettingsStorage())
        let store = SettingsStore(storage: storage, audioRouter: audioRouter)

        // fpsCap clamp 30...240
        store.setFPSCap(10)
        XCTAssertEqual(store.fpsCap, 30)
        store.setFPSCap(1000)
        XCTAssertEqual(store.fpsCap, 240)
        store.setFPSCap(120)
        XCTAssertEqual(store.fpsCap, 120)

        // textScale clamp 0.5...3.0
        store.setTextScale(0.1)
        XCTAssertEqual(store.textScale, 0.5, accuracy: 0.001)
        store.setTextScale(10.0)
        XCTAssertEqual(store.textScale, 3.0, accuracy: 0.001)
        store.setTextScale(1.5)
        XCTAssertEqual(store.textScale, 1.5, accuracy: 0.001)
    }

    // MARK: - Audio delegation round-trip

    func testAudioDelegationRoundTrip() {
        // Shared storage that satisfies both SettingsStorage and AudioRouter.AudioSettingsStorage.
        let storage = SharedInMemorySettingsStorage()
        let router1 = AudioRouter(storage: storage)

        // Set audio via SettingsStore, which delegates to AudioRouter.
        let store = SettingsStore(storage: storage, audioRouter: router1)
        store.setMasterVolume(0.4)

        // New AudioRouter over same storage reads the persisted value.
        let router2 = AudioRouter(storage: storage)
        XCTAssertEqual(router2.masterVolume, 0.4, accuracy: 0.001)
    }

    // MARK: - Settings namespace non-collision

    func testSettingsNamespaceNonCollision() {
        let storage = SharedInMemorySettingsStorage()

        // Pre-populate audio keys via AudioRouter
        let router = AudioRouter(storage: storage)
        router.setMasterVolume(0.7)
        router.setSfxVolume(0.8)

        // SettingsStore must not touch audio keys and vice versa.
        let store = SettingsStore(storage: storage, audioRouter: router)
        store.setFPSCap(144)

        // Verify both namespaces coexist independently.
        let router2 = AudioRouter(storage: storage)
        XCTAssertEqual(router2.masterVolume, 0.7, accuracy: 0.001)
        XCTAssertEqual(router2.sfxVolume, 0.8, accuracy: 0.001)
        XCTAssertEqual(store.fpsCap, 144)
    }

    // MARK: - Integration: launch applies graphics

    @MainActor
    func testLaunchAppliesGraphics() async throws {
        // Requires a Metal device; skip on CI runners without GPU.
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("No Metal device available")
        }

        let storage = InMemorySettingsStorage()
        storage.set(false, forKey: "noirpx.settings.graphics.vsync")
        storage.set(120, forKey: "noirpx.settings.graphics.fpsCap")

        let gameModel = GameModel(settingsStorage: storage)
        let fakeSink = FakeGraphicsSink()

        let renderer = MetalRenderer(
            device: device,
            onError: { _ in },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { _ in }
        )

        // Actual launch wiring: MetalRenderer.setGameModel reads gameModel.settingsStore.
        renderer.setGameModel(gameModel, seed: 0, graphicsSink: fakeSink)

        XCTAssertEqual(fakeSink.vsync, false)
        XCTAssertEqual(fakeSink.fpsCap, 120)
    }

    // MARK: - Init-time clamp on read

    func testInitClampsReadValues() {
        let storage = InMemorySettingsStorage()
        storage.set(9999, forKey: "noirpx.settings.graphics.fpsCap")      // out of range high
        storage.set(99.0, forKey: "noirpx.settings.accessibility.textScale") // out of range high

        let audioRouter = AudioRouter(storage: InMemoryAudioSettingsStorage())
        let store = SettingsStore(storage: storage, audioRouter: audioRouter)

        // Clamped on read: persisted out-of-range values must not leak through.
        XCTAssertEqual(store.fpsCap, 240)
        XCTAssertEqual(store.textScale, 3.0, accuracy: 0.001)
    }

    // MARK: - Streamed-run debug key

    func testStreamedRunStartParsing() {
        XCTAssertEqual(SettingsStore.parseStreamedRunStart("spawn"), .spawnPad)
        XCTAssertEqual(SettingsStore.parseStreamedRunStart("corridor:80"), .corridor(depth: 80))
        XCTAssertEqual(SettingsStore.parseStreamedRunStart("corridor:2048"), .corridor(depth: 2048))
        XCTAssertEqual(SettingsStore.parseStreamedRunStart("corridor:32000"), .corridor(depth: 32_000))
        XCTAssertEqual(SettingsStore.parseStreamedRunStart("gallery:0"), .gallery(band: 0))
        XCTAssertEqual(SettingsStore.parseStreamedRunStart("gallery:7"), .gallery(band: 7))
        XCTAssertEqual(SettingsStore.parseStreamedRunStart("gallery:\(StreamedWorldGenerator.bandCount - 1)"),
                       .gallery(band: StreamedWorldGenerator.bandCount - 1))

        // Unknown, malformed or out-of-range values keep the Cave Run.
        for raw in [nil, "", "Spawn", "spawn:1", "corridor", "corridor:", "corridor:abc", "corridor:79",
                    "corridor:32001", "corridor:-5", "gallery:-1", "gallery:8", "gallery:99",
                    "gallery:\(StreamedWorldGenerator.bandCount)",
                    "gallery:1:2", "cave"] as [String?] {
            XCTAssertNil(SettingsStore.parseStreamedRunStart(raw), "\(raw ?? "nil")")
        }

        // Read once at init from storage; absent by default.
        let audioRouter = AudioRouter(storage: InMemoryAudioSettingsStorage())
        XCTAssertNil(SettingsStore(storage: InMemorySettingsStorage(), audioRouter: audioRouter).streamedRunStart)
        let storage = InMemorySettingsStorage()
        storage.set("gallery:0", forKey: "noirpx.settings.debug.streamedRun")
        let store = SettingsStore(storage: storage, audioRouter: audioRouter)
        XCTAssertEqual(store.streamedRunStart, .gallery(band: 0))
    }
}