import XCTest
@testable import SimulationCore
@testable import Noirpx

// Thread-safe sink collector for tests: `AudioRouter.sink` is `@Sendable`
// (it is invoked from `AudioEngine`'s serial audioQueue), so captured
// state must itself be Sendable.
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

    func removeAll() {
        lock.lock(); defer { lock.unlock() }
        items.removeAll()
    }
}

final class SpatialAudioEngineTests: XCTestCase {

    // MARK: - Helpers

    private func makeEngine() -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
    }

    // Wait until the sink has processed all expected items.
    // Polls BOTH pendingCount == 0 AND collector count >= expected to avoid
    // the race where drainPending clears pending before invoking the sink.
    private func drainExpectation(on engine: AudioEngine, collector: SinkCollector, expected: Int, timeout: TimeInterval = hostTestHangLimit) async throws {
        let start = CFAbsoluteTimeGetCurrent()
        while CFAbsoluteTimeGetCurrent() - start < timeout {
            try await Task.sleep(nanoseconds: 5_000_000) // 5 ms
            if engine.pendingCount == 0 && collector.all.count >= expected { return }
        }
        throw TestError.drainTimeout
    }

    private enum TestError: Error {
        case drainTimeout
    }

    // MARK: - Tests

    // 1. listenerPosition set, event right of listener → pan > 0, volume = baseVolume * gain
    func testPlayRightOfListenerPansRight() async throws {
        let engine = makeEngine()
        let collector = SinkCollector()
        engine.router.sink = { id, vol, pan in collector.append(id, vol, pan) }

        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        // dx = 34 - 10 = 24 (at panRadius) → pan = 1.0
        // distance = 24 → gain = 1 - 24/60 = 0.6
        engine.play(.explosion(center: CellPosition(x: 34, y: 10), power: 50, velocity: nil, tick: 1))

        try await drainExpectation(on: engine, collector: collector, expected: 1)

        let captured = collector.all
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(captured[0].0, .explosionLow)
        XCTAssertEqual(captured[0].2, 1.0, accuracy: 0.001, "Pan should be +1.0 (right)")
        XCTAssertEqual(captured[0].1, 0.6, accuracy: 0.001, "Volume should be base * gain = 1.0 * 0.6")
    }

    // 2. listenerPosition set, event left of listener → pan < 0, volume = baseVolume * gain
    func testPlayLeftOfListenerPansLeft() async throws {
        let engine = makeEngine()
        let collector = SinkCollector()
        engine.router.sink = { id, vol, pan in collector.append(id, vol, pan) }

        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        // dx = -14 - 10 = -24 (at panRadius) → pan = -1.0
        // distance = 24 → gain = 0.6
        engine.play(.explosion(center: CellPosition(x: -14, y: 10), power: 50, velocity: nil, tick: 1))

        try await drainExpectation(on: engine, collector: collector, expected: 1)

        let captured = collector.all
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(captured[0].0, .explosionLow)
        XCTAssertEqual(captured[0].2, -1.0, accuracy: 0.001, "Pan should be -1.0 (left)")
        XCTAssertEqual(captured[0].1, 0.6, accuracy: 0.001, "Volume should be base * gain = 1.0 * 0.6")
    }

    // 3. Event at listener position → pan 0, volume = baseVolume (full)
    func testPlayAtListenerIsCenteredFullVolume() async throws {
        let engine = makeEngine()
        let collector = SinkCollector()
        engine.router.sink = { id, vol, pan in collector.append(id, vol, pan) }

        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        // dx = 0, dy = 0 → pan = 0, distance = 0 → gain = 1.0
        engine.play(.spellCast(origin: CellPosition(x: 10, y: 10), spellId: "test", velocity: nil, tick: 1))

        try await drainExpectation(on: engine, collector: collector, expected: 1)

        let captured = collector.all
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(captured[0].0, .spellCast)
        XCTAssertEqual(captured[0].2, 0.0, accuracy: 0.001, "Pan should be 0 at listener")
        XCTAssertEqual(captured[0].1, 1.0, accuracy: 0.001, "Volume should be base * 1.0 = 1.0")
    }

    // 4. Event beyond maxDistance → gain 0 (volume 0)
    func testPlayBeyondMaxDistanceIsSilent() async throws {
        let engine = makeEngine()
        let collector = SinkCollector()
        engine.router.sink = { id, vol, pan in collector.append(id, vol, pan) }

        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 0, y: 0)

        // At exactly maxDistance (60,0) → distance = 60 → gain = 0
        engine.play(.explosion(center: CellPosition(x: 60, y: 0), power: 50, velocity: nil, tick: 1))
        try await drainExpectation(on: engine, collector: collector, expected: 1)
        var captured = collector.all
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(captured[0].1, 0.0, accuracy: 0.001, "Volume should be 0 at maxDistance")

        collector.removeAll()
        // Beyond maxDistance (80,0) → distance = 80 → gain = 0.
        // Use x=80 (different 16x16 bucket from x=60) to avoid retrigger cooldown.
        engine.play(.explosion(center: CellPosition(x: 80, y: 0), power: 50, velocity: nil, tick: 2))
        try await drainExpectation(on: engine, collector: collector, expected: 1)
        captured = collector.all
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(captured[0].1, 0.0, accuracy: 0.001, "Volume should be 0 beyond maxDistance")
        // Pan saturates at +1.0
        XCTAssertEqual(captured[0].2, 1.0, accuracy: 0.001, "Pan should saturate at +1.0")
    }

    // 5. .ambientBed with listener set → pan 0, gain 1 (volume = master * music only)
    func testAmbientBedIgnoresListener() async throws {
        let engine = makeEngine()
        let collector = SinkCollector()
        engine.router.sink = { id, vol, pan in collector.append(id, vol, pan) }

        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(0.7) // music = 0.7

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        // ambientBed is positionless → pan 0, gain 1 regardless of listener
        engine.play(.ambientBed(biome: "cave", tick: 1))

        try await drainExpectation(on: engine, collector: collector, expected: 1)

        let captured = collector.all
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(captured[0].0, .ambientBed)
        XCTAssertEqual(captured[0].2, 0.0, accuracy: 0.001, "Pan should be 0 for ambientBed")
        XCTAssertEqual(captured[0].1, 0.7, accuracy: 0.001, "Volume should be master * music = 1.0 * 0.7")
    }

    // 6. No listener set → pan 0, gain 1 (legacy behavior) — assert pan explicitly
    func testPlayNoListenerLegacyCentered() async throws {
        let engine = makeEngine()
        let collector = SinkCollector()
        engine.router.sink = { id, vol, pan in collector.append(id, vol, pan) }

        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        // No listener set (nil)
        // Fallback: listenerPos = eventPos → dx=0, dy=0 → pan=0, gain=1
        engine.play(.creatureHurt(creatureId: 1, position: CellPosition(x: 10, y: 10), damage: 1, velocity: nil, kind: .crawler, tick: 1))

        try await drainExpectation(on: engine, collector: collector, expected: 1)

        let captured = collector.all
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(captured[0].0, .creatureHurt)
        XCTAssertEqual(captured[0].2, 0.0, accuracy: 0.001, "Pan should be 0 with no listener (legacy)")
        XCTAssertEqual(captured[0].1, 1.0, accuracy: 0.001, "Volume should be base * 1.0 = 1.0")
    }

    // 7. Gain multiplication: master 0.5, event 30 cells away (gain 0.5) → captured volume 0.25
    func testGainMultipliesMasterAndSfx() async throws {
        let engine = makeEngine()
        let collector = SinkCollector()
        engine.router.sink = { id, vol, pan in collector.append(id, vol, pan) }

        engine.router.setMasterVolume(0.5)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 0, y: 0)
        // distance = 30 → gain = 1 - 30/60 = 0.5
        // effectiveVolume = master * sfx * gain = 0.5 * 1.0 * 0.5 = 0.25
engine.play(.materialContact(material: .water, secondaryMaterial: nil, position: CellPosition(x: 30, y: 0), intensity: 255, tick: 1))

        try await drainExpectation(on: engine, collector: collector, expected: 1)

        let captured = collector.all
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(captured[0].0, .materialContact)
        XCTAssertEqual(captured[0].1, 0.25, accuracy: 0.001, "Volume should be master * sfx * gain = 0.5 * 1.0 * 0.5 = 0.25")
        // dx = 30 > panRadius (24) → pan = 1.0 (saturated)
        XCTAssertEqual(captured[0].2, 1.0, accuracy: 0.001, "Pan should be +1.0 (saturated)")
    }

    // 8. AudioEvent.position extraction for all 5 positional cases
    func testPositionExtractionAllPositionalEvents() async throws {
        let events: [AudioEvent] = [
            .explosion(center: CellPosition(x: 5, y: 5), power: 300, velocity: nil, tick: 1),  // power 300 → high
            .spellCast(origin: CellPosition(x: 10, y: 0), spellId: "fireball", velocity: nil, tick: 2),
            .creatureHurt(creatureId: 1, position: CellPosition(x: 0, y: 20), damage: 5, velocity: nil, kind: .crawler, tick: 3),
            .creatureDeath(creatureId: 2, position: CellPosition(x: -10, y: 0), velocity: nil, kind: .crawler, tick: 4),
            .materialContact(material: .water, secondaryMaterial: nil, position: CellPosition(x: 24, y: 0), intensity: 255, tick: 5),
        ]

        let expectedPositions: [CellPosition] = [
            CellPosition(x: 5, y: 5),
            CellPosition(x: 10, y: 0),
            CellPosition(x: 0, y: 20),
            CellPosition(x: -10, y: 0),
            CellPosition(x: 24, y: 0),
        ]

        let expectedSoundIDs: [AudioRouter.SoundID] = [
            .explosionHigh,   // power 300 → high
            .spellCast,
            .creatureHurt,
            .creatureDeath,
            .materialContact,
        ]

        let listener = CellPosition(x: 0, y: 0)
        let router = AudioRouter(storage: InMemoryAudioSettingsStorage())

        for (index, event) in events.enumerated() {
            // Test position extraction
            let pos = event.position
            XCTAssertNotNil(pos, "\(event) must have a position")
            XCTAssertEqual(pos, expectedPositions[index], "Position must match for \(event)")

            // Test SoundID mapping
            let soundID = router.soundID(for: event)
            XCTAssertEqual(soundID, expectedSoundIDs[index], "SoundID must match for \(event)")

            // Test spatial values match independent SpatialAudio.mix computation
            let expectedMix = SpatialAudio.mix(eventPos: pos!, listenerPos: listener)

            let engine = makeEngine()
            let collector = SinkCollector()
            engine.router.sink = { id, vol, pan in collector.append(id, vol, pan) }
            engine.router.setMasterVolume(1.0)
            engine.router.setSfxVolume(1.0)
            engine.listenerPosition = listener

            engine.play(event)
            try await drainExpectation(on: engine, collector: collector, expected: 1)

            let captured = collector.all
            XCTAssertEqual(captured.count, 1, "Expected exactly one captured item for \(event)")
            XCTAssertEqual(captured[0].0, expectedSoundIDs[index], "Captured SoundID must match for \(event)")
            XCTAssertEqual(captured[0].2, expectedMix.pan, accuracy: 0.001, "Pan must match SpatialAudio.mix for \(event)")
            XCTAssertEqual(captured[0].1, expectedMix.gain, accuracy: 0.001, "Volume must match base * gain for \(event)")
        }

        // ambientBed returns nil
        XCTAssertNil(AudioEvent.ambientBed(biome: "cave", tick: 1).position, "ambientBed must have nil position")
    }
}