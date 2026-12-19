import XCTest
@testable import SimulationCore
@testable import Noirpx

// Thread-safe trace collector mirroring TraceCollector (AudioEngineMixerTests.swift).
// `mixerSink` is invoked from `AudioEngine`'s serial `audioQueue`, so captured
// state must itself be Sendable.
private final class TraceCollector: @unchecked Sendable {
    let lock = NSLock()
    private var items: [AudioEngine.MixerTrace] = []

    func append(_ trace: AudioEngine.MixerTrace) {
        lock.lock(); defer { lock.unlock() }
        items.append(trace)
    }

    var all: [AudioEngine.MixerTrace] {
        lock.lock(); defer { lock.unlock() }
        return items
    }
}

// Captures the triples `router.sink` receives, for the same reason.
private final class SinkTripleCollector: @unchecked Sendable {
    let lock = NSLock()
    private var items: [(soundID: AudioRouter.SoundID, volume: Float, pan: Float)] = []

    func append(_ soundID: AudioRouter.SoundID, _ volume: Float, _ pan: Float) {
        lock.lock(); defer { lock.unlock() }
        items.append((soundID, volume, pan))
    }

    var all: [(soundID: AudioRouter.SoundID, volume: Float, pan: Float)] {
        lock.lock(); defer { lock.unlock() }
        return items
    }
}

final class AudioEngineDopplerTests: XCTestCase {

    private func makeEngine() -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
    }

    /// A `.skipped` engine at full volume with the listener at (10, 10).
    private func makeListeningEngine() -> AudioEngine {
        let engine = makeEngine()
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)
        engine.listenerPosition = CellPosition(x: 10, y: 10)
        engine.listenerVelocity = .zero
        return engine
    }

    private func drainedTraces(_ engine: AudioEngine, _ events: [AudioEvent]) -> [AudioEngine.MixerTrace] {
        let collector = TraceCollector()
        engine.mixerSink = { collector.append($0) }
        for event in events {
            engine.play(event)
        }
        engine.drainPendingForTesting()
        return collector.all
    }

    /// An explosion 24 cells right of the listener at (10, 10).
    private func explosionRight(velocity: CellVelocity) -> AudioEvent {
        .explosion(center: CellPosition(x: 34, y: 10), power: 50, velocity: velocity, tick: 1)
    }

    // MARK: - Doppler rate tests (.skipped mode with drain disabled)

    /// Explosion with velocity and listener set → rate equals mix3D dopplerShift
    func testExplosionWithVelocityListenerSetRateMatchesMix3D() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        engine.listenerVelocity = CellVelocity.zero

        // Event 24 cells to the right, approaching at 20 cells/tick
        // dx = 24, u = (-1, 0), vs = dot((-20, 0), (-1, 0)) = 20
        // shift = 60 / (60 - 20) = 1.5
        engine.play(.explosion(center: CellPosition(x: 34, y: 10), power: 50, velocity: CellVelocity(dx: -20, dy: 0), tick: 1))

        // Inspect pendingItems directly (drain disabled)
        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].soundID, .explosionLow)
        XCTAssertEqual(items[0].rate, 1.5, accuracy: 0.001, "Rate should match mix3D dopplerShift for approaching explosion")
    }

    /// Spell cast with velocity and listener set → rate equals mix3D dopplerShift
    func testSpellCastWithVelocityListenerSetRateMatchesMix3D() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        engine.listenerVelocity = CellVelocity.zero

        // Event 24 cells to the right, receding at 20 cells/tick
        // dx = 24, u = (-1, 0), vs = dot((20, 0), (-1, 0)) = -20
        // shift = 60 / (60 - (-20)) = 0.75
        engine.play(.spellCast(origin: CellPosition(x: 34, y: 10), spellId: "fireball", velocity: CellVelocity(dx: 20, dy: 0), tick: 1))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].soundID, .spellCast)
        XCTAssertEqual(items[0].rate, 0.75, accuracy: 0.001, "Rate should match mix3D dopplerShift for receding spell cast")
    }

    /// Creature hurt with velocity and listener set → rate equals clamped Doppler × vocal rate
    func testCreatureHurtWithVelocityListenerSetRateMatchesMix3D() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        engine.listenerVelocity = CellVelocity.zero

        // Creature 24 cells to the right, approaching at 20 cells/tick → Doppler 1.5
        engine.play(.creatureHurt(creatureId: 1, position: CellPosition(x: 34, y: 10), damage: 5, velocity: CellVelocity(dx: -20, dy: 0), kind: .crawler, tick: 1))

        let expected = min(max(1.5 * VocalPitchVariation.vocalRate(creatureId: 1, tick: 1, isDeath: false),
                               SpatialAudio.minDopplerShift),
                           SpatialAudio.maxDopplerShift)
        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].soundID, .creatureHurt)
        XCTAssertEqual(items[0].rate, expected, accuracy: 0.001, "Rate should match clamped Doppler × vocal rate for approaching creature")
    }

    /// Creature death with velocity and listener set → rate equals clamped Doppler × vocal rate
    func testCreatureDeathWithVelocityListenerSetRateMatchesMix3D() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        let listener = CellPosition(x: 10, y: 10)
        let position = CellPosition(x: 34, y: 10)
        let velocity = CellVelocity(dx: -20, dy: 0) // Approaching the listener
        engine.listenerPosition = listener
        engine.listenerVelocity = CellVelocity.zero

        engine.play(.creatureDeath(creatureId: 1, position: position, velocity: velocity, kind: .crawler, tick: 1))

        let doppler = SpatialAudio.mix3D(eventPos: position, eventVel: velocity, listenerPos: listener, listenerVel: .zero).dopplerShift
        XCTAssertNotEqual(doppler, 1.0, accuracy: 0.001)
        let expected = min(max(doppler * VocalPitchVariation.vocalRate(creatureId: 1, tick: 1, isDeath: true),
                               SpatialAudio.minDopplerShift),
                           SpatialAudio.maxDopplerShift)

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].soundID, .creatureDeath)
        XCTAssertEqual(items[0].rate, expected, accuracy: 0.001, "Rate should match clamped Doppler × vocal rate for approaching creature death")
    }

    /// Creature hurt rate equals Doppler × vocal rate.
    func testCreatureHurtCombinedRateEqualsDopplerTimesVocal() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        let listener = CellPosition(x: 10, y: 10)
        let position = CellPosition(x: 34, y: 10)
        let velocity = CellVelocity(dx: 10, dy: 0)
        engine.listenerPosition = listener
        engine.listenerVelocity = CellVelocity.zero

        engine.play(.creatureHurt(creatureId: 77, position: position, damage: 3, velocity: velocity, kind: .crawler, tick: 42))

        let doppler = SpatialAudio.mix3D(eventPos: position, eventVel: velocity, listenerPos: listener, listenerVel: .zero).dopplerShift
        let vocal = VocalPitchVariation.vocalRate(creatureId: 77, tick: 42, isDeath: false)
        let expected = min(max(doppler * vocal, SpatialAudio.minDopplerShift), SpatialAudio.maxDopplerShift)

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].rate, expected, accuracy: 0.0001, "Hurt rate must be Doppler × vocal rate")
    }

    /// Creature death rate equals Doppler × vocal rate.
    func testCreatureDeathCombinedRateEqualsDopplerTimesVocal() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        let listener = CellPosition(x: 10, y: 10)
        let position = CellPosition(x: 34, y: 10)
        let velocity = CellVelocity(dx: 10, dy: 0)
        engine.listenerPosition = listener
        engine.listenerVelocity = CellVelocity.zero

        engine.play(.creatureDeath(creatureId: 77, position: position, velocity: velocity, kind: .crawler, tick: 42))

        let doppler = SpatialAudio.mix3D(eventPos: position, eventVel: velocity, listenerPos: listener, listenerVel: .zero).dopplerShift
        let vocal = VocalPitchVariation.vocalRate(creatureId: 77, tick: 42, isDeath: true)
        let expected = min(max(doppler * vocal, SpatialAudio.minDopplerShift), SpatialAudio.maxDopplerShift)

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].rate, expected, accuracy: 0.0001, "Death rate must be Doppler × vocal rate")
    }

    /// Non-creature events keep Doppler-only rate (vocal rate 1.0).
    func testNonCreatureEventsGetDopplerOnly() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        let listener = CellPosition(x: 10, y: 10)
        let position = CellPosition(x: 34, y: 10)
        let velocity = CellVelocity(dx: -20, dy: 0)
        engine.listenerPosition = listener
        engine.listenerVelocity = CellVelocity.zero

        engine.play(.explosion(center: position, power: 50, velocity: velocity, tick: 1))

        let doppler = SpatialAudio.mix3D(eventPos: position, eventVel: velocity, listenerPos: listener, listenerVel: .zero).dopplerShift
        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].rate, doppler, accuracy: 0.0001, "Non-creature events use Doppler only")
    }

    /// The combined rate never leaves the Doppler clamp bounds.
    func testCombinedRateClampedToDopplerBounds() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        let listener = CellPosition(x: 10, y: 10)
        let position = CellPosition(x: 34, y: 10)
        // Source moving toward the listener at the speed of sound → Doppler 2.0.
        let velocity = CellVelocity(dx: -60, dy: 0)
        engine.listenerPosition = listener
        engine.listenerVelocity = CellVelocity.zero

        engine.play(.creatureHurt(creatureId: 9, position: position, damage: 3, velocity: velocity, kind: .crawler, tick: 3))
        engine.play(.creatureDeath(creatureId: 9, position: position, velocity: velocity, kind: .crawler, tick: 9))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 2)
        for item in items {
            XCTAssertGreaterThanOrEqual(item.rate, SpatialAudio.minDopplerShift)
            XCTAssertLessThanOrEqual(item.rate, SpatialAudio.maxDopplerShift)
        }
    }

    /// MaterialContact with listener set → rate = 1.0 (no velocity in event)
    func testMaterialContactWithListenerSetRateIsOne() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        engine.listenerVelocity = CellVelocity.zero

        // materialContact has no velocity → event.velocity returns nil
        engine.play(.materialContact(material: .water, secondaryMaterial: nil, position: CellPosition(x: 34, y: 10), intensity: 255, tick: 1))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].soundID, .materialContact)
        XCTAssertEqual(items[0].rate, 1.0, accuracy: 0.001, "materialContact has no velocity, rate should be 1.0")
    }

    /// MaterialContact with non-zero listener velocity → rate follows mix3D (Doppler from listener motion)
    func testMaterialContactWithListenerVelocityRateFollowsMix3D() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        // Listener moving right toward stationary source at x=34
        engine.listenerVelocity = CellVelocity(dx: 30, dy: 0)

        // Stationary source at x=34 (24 cells right of listener)
        // u = (-1, 0), vl = -dot((30, 0), (-1, 0)) = 30
        // shift = (60 + 30) / (60 - 0) = 1.5
        engine.play(.materialContact(material: .water, secondaryMaterial: nil, position: CellPosition(x: 34, y: 10), intensity: 255, tick: 1))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].soundID, .materialContact)
        XCTAssertEqual(items[0].rate, 1.5, accuracy: 0.001, "Listener moving toward stationary materialContact should change rate")
    }

    /// ambientBed → rate = 1.0 (positionless)
    func testAmbientBedRateIsOne() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        engine.listenerVelocity = CellVelocity.zero

        // ambientBed is positionless
        engine.play(.ambientBed(biome: "Surface", tick: 1))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].soundID, .ambientBed)
        XCTAssertEqual(items[0].rate, 1.0, accuracy: 0.001, "ambientBed is positionless, rate should be 1.0")
    }

    /// Any event with no listener set → rate = 1.0 (legacy behavior)
    func testNoListenerSetRateIsOne() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        // No listener position set
        // listenerPosition remains nil
        engine.play(.explosion(center: CellPosition(x: 34, y: 10), power: 50, velocity: CellVelocity(dx: -20, dy: 0), tick: 1))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].rate, 1.0, accuracy: 0.001, "No listener set → rate should be 1.0 (legacy)")
    }

    /// Setting listenerVelocity changes rate as mix3D predicts
    func testListenerVelocityChangesRate() async throws {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        engine.listenerPosition = CellPosition(x: 10, y: 10)
        engine.listenerVelocity = CellVelocity(dx: 30, dy: 0) // Listener moving right toward source

        // Stationary source at x=34 (24 cells right of listener)
        // u = (-1, 0), vl = -dot((30, 0), (-1, 0)) = 30
        // shift = (60 + 30) / (60 - 0) = 1.5
        engine.play(.explosion(center: CellPosition(x: 34, y: 10), power: 50, velocity: CellVelocity.zero, tick: 1))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].rate, 1.5, accuracy: 0.001, "Listener moving toward stationary source should change rate")
    }

    // MARK: - Drained rate (.skipped mixer trace)

    func testSkippedTraceApproachingExplosionRateIsOnePointFive() throws {
        let traces = drainedTraces(makeListeningEngine(), [explosionRight(velocity: CellVelocity(dx: -20, dy: 0))])

        XCTAssertEqual(traces.count, 1)
        let trace = try XCTUnwrap(traces.first)
        XCTAssertEqual(trace.soundID, .explosionLow)
        XCTAssertEqual(trace.rate, 1.5, accuracy: 0.001)
    }

    func testSkippedTraceRecedingExplosionRateIsZeroPointSevenFive() throws {
        let traces = drainedTraces(makeListeningEngine(), [explosionRight(velocity: CellVelocity(dx: 20, dy: 0))])

        XCTAssertEqual(traces.count, 1)
        XCTAssertEqual(try XCTUnwrap(traces.first).rate, 0.75, accuracy: 0.001)
    }

    func testSkippedTraceAmbientBedRateIsOne() throws {
        let engine = makeListeningEngine()
        engine.router.setMusicVolume(1.0)

        let traces = drainedTraces(engine, [.ambientBed(biome: "Surface", tick: 1)])

        XCTAssertEqual(traces.count, 1)
        let trace = try XCTUnwrap(traces.first)
        XCTAssertEqual(trace.soundID, .ambientBed)
        XCTAssertNil(trace.voiceIndex)
        XCTAssertEqual(trace.rate, 1.0)
    }

    func testSkippedTraceWithoutListenerRateIsOne() throws {
        let engine = makeEngine()
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        let traces = drainedTraces(engine, [explosionRight(velocity: CellVelocity(dx: -20, dy: 0))])

        XCTAssertEqual(traces.count, 1)
        XCTAssertEqual(try XCTUnwrap(traces.first).rate, 1.0)
    }

    func testSkippedSinkStillReceivesVolumeAndPanForShiftedEvent() throws {
        let engine = makeListeningEngine()
        let sinkTriples = SinkTripleCollector()
        engine.router.sink = { sinkTriples.append($0, $1, $2) }
        let collector = TraceCollector()
        engine.mixerSink = { collector.append($0) }
        engine.setDrainEnabled(false)

        engine.play(explosionRight(velocity: CellVelocity(dx: -20, dy: 0)))
        let pendingPan = try XCTUnwrap(engine.pendingItems.first).pan

        engine.setDrainEnabled(true)
        engine.drainPendingForTesting()

        XCTAssertEqual(collector.all.count, 1)
        XCTAssertEqual(sinkTriples.all.count, 1)
        let trace = try XCTUnwrap(collector.all.first)
        let triple = try XCTUnwrap(sinkTriples.all.first)
        XCTAssertEqual(trace.rate, 1.5, accuracy: 0.001)
        XCTAssertEqual(triple.soundID, trace.soundID)
        XCTAssertEqual(triple.volume, trace.effectiveVolume)
        XCTAssertEqual(triple.pan, pendingPan)
    }

    // MARK: - Drained rate (.real playback)

    func testRealDrainHandsEachPendingRateToPlayback() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.waitForPreloadForTesting()
        engine.configureGraphIfNeededForTesting()
        // Mute so the test makes no sound.
        engine.masterMixerNode.outputVolume = 0
        engine.listenerPosition = CellPosition(x: 10, y: 10)
        engine.listenerVelocity = .zero
        engine.setDrainEnabled(false)

        engine.play(explosionRight(velocity: CellVelocity(dx: -20, dy: 0)))
        engine.play(.explosion(center: CellPosition(x: 10, y: 40), power: 50, velocity: .zero, tick: 1))
        engine.play(.explosion(center: CellPosition(x: -14, y: 10), power: 50,
                               velocity: CellVelocity(dx: -20, dy: 0), tick: 1))
        engine.play(.ambientBed(biome: "Surface", tick: 1))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 4)
        for (item, rate) in zip(items, [1.5, 1.0, 0.75, 1.0] as [Float]) {
            XCTAssertEqual(item.rate, rate, accuracy: 0.001)
        }
        let expected = items.filter { $0.soundID != .ambientBed }.map(\.rate)

        engine.setDrainEnabled(true)
        engine.drainPendingForTesting()
        try XCTSkipUnless(engine.isEngineRunningForTesting, "no audio output device")

        XCTAssertEqual(engine.recentPlaybackRatesForTesting, expected)
        let counts = engine.playbackBufferCountsForTesting
        XCTAssertEqual(counts.requested, 3)
        XCTAssertEqual(counts.resampled, 2)
    }
}
