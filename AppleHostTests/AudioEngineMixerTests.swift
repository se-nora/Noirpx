import XCTest
import AVFoundation
@testable import SimulationCore
@testable import Noirpx

// Thread-safe trace collector mirroring SinkCollector (AudioEngineTests.swift).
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

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return items.count
    }

    func removeAll() {
        lock.lock(); defer { lock.unlock() }
        items.removeAll()
    }
}

final class AudioEngineMixerTests: XCTestCase {

    private let center = CellPosition(x: 1, y: 2)

    // MARK: - Helpers

    private func makeEngine() -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
    }

    private func drainExpectation(on engine: AudioEngine, sink: TraceCollector, expectedCount: Int, timeout: TimeInterval = 1.0) async throws {
        let start = CFAbsoluteTimeGetCurrent()
        while CFAbsoluteTimeGetCurrent() - start < timeout {
            try await Task.sleep(nanoseconds: 5_000_000) // 5 ms
            if sink.count >= expectedCount { return }
        }
        throw TestError.drainTimeout
    }

    private enum TestError: Error {
        case drainTimeout
    }

    // MARK: - Graph connectivity (.real mode)

    func testGraphConnectivityRealMode() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)

        // Force graph configuration.
        engine.configureGraphIfNeededForTesting()

        // Verify all 5 bus mixers + master mixer are attached to the engine.
        let avEngine = engine.avEngine
        XCTAssertTrue(avEngine.attachedNodes.contains(engine.sfxMixerNode))
        XCTAssertTrue(avEngine.attachedNodes.contains(engine.ambientMixerNode))
        XCTAssertTrue(avEngine.attachedNodes.contains(engine.musicMixerNode))
        XCTAssertTrue(avEngine.attachedNodes.contains(engine.voiceMixerNode))
        XCTAssertTrue(avEngine.attachedNodes.contains(engine.masterMixerNode))

        // Verify connections: bus mixers -> masterMixer -> mainMixerNode.
        // AVAudioEngine exposes output connection points per node/bus.
        func outputConnections(_ node: AVAudioNode) -> [AVAudioConnectionPoint] {
            avEngine.outputConnectionPoints(for: node, outputBus: 0)
        }

        // masterMixer fans out to mainMixerNode.
        let masterOutputs = outputConnections(engine.masterMixerNode)
        XCTAssertEqual(masterOutputs.count, 1)
        XCTAssertTrue(masterOutputs.first?.node === avEngine.mainMixerNode)

        // Each bus mixer feeds masterMixer.
        for busMixer in [engine.sfxMixerNode, engine.ambientMixerNode,
                         engine.musicMixerNode, engine.voiceMixerNode] {
            let outputs = outputConnections(busMixer)
            XCTAssertEqual(outputs.count, 1)
            XCTAssertTrue(outputs.first?.node === engine.masterMixerNode)
        }

        // Play an event to force drain, then check mixerSink traces bus assignments.
        // We verify indirectly via effectiveVolume routing below, plus
        // mixerSink trace contents.
    }

    // MARK: - Per-bus effectiveVolume routing

    func testPerBusEffectiveVolume() {
        let router = AudioRouter(storage: InMemoryAudioSettingsStorage())

        // Defaults: fresh storage reads as 1.0
        XCTAssertEqual(router.masterVolume, 1.0, accuracy: 0.001)
        XCTAssertEqual(router.sfxVolume, 1.0, accuracy: 0.001)
        XCTAssertEqual(router.musicVolume, 1.0, accuracy: 0.001)
        XCTAssertEqual(router.ambientVolume, 1.0, accuracy: 0.001)
        XCTAssertEqual(router.voiceVolume, 1.0, accuracy: 0.001)
        XCTAssertEqual(router.isMuted, false)

        // sfx bus → sfxVolume
        XCTAssertEqual(router.effectiveVolume(for: .explosionHigh), 1.0, accuracy: 0.001)
        XCTAssertEqual(router.effectiveVolume(for: .spellCast), 1.0, accuracy: 0.001)
        XCTAssertEqual(router.effectiveVolume(for: .materialContact), 1.0, accuracy: 0.001)
        // music bus → musicVolume (ambientBed / ambientStop)
        XCTAssertEqual(router.effectiveVolume(for: .ambientBed), 1.0, accuracy: 0.001)
        XCTAssertEqual(router.effectiveVolume(for: .ambientStop), 1.0, accuracy: 0.001)
        // No sound routes to ambient/voice in current cases; effectiveVolume
        // returns their defaults if no sound uses those buses (default 1.0 * master).

        // master × channel
        router.setMasterVolume(0.5)
        XCTAssertEqual(router.effectiveVolume(for: .spellCast), 0.5, accuracy: 0.001) // master * sfx
        XCTAssertEqual(router.effectiveVolume(for: .ambientBed), 0.5, accuracy: 0.001) // master * music

        // AmbientVolume affects nothing for current cases (ambient bus unused)
        router.setAmbientVolume(0.25)
        XCTAssertEqual(router.effectiveVolume(for: .spellCast), 0.5, accuracy: 0.001) // unchanged
        XCTAssertEqual(router.effectiveVolume(for: .ambientBed), 0.5, accuracy: 0.001) // unchanged (music bus)

        // VoiceVolume affects nothing for current cases
        router.setVoiceVolume(0.1)
        XCTAssertEqual(router.effectiveVolume(for: .spellCast), 0.5, accuracy: 0.001) // unchanged

        // mute → 0 for all
        router.setMuted(true)
        XCTAssertEqual(router.effectiveVolume(for: .spellCast), 0, accuracy: 0.001)
        XCTAssertEqual(router.effectiveVolume(for: .ambientBed), 0, accuracy: 0.001)
        XCTAssertEqual(router.effectiveVolume(for: .explosionHigh), 0, accuracy: 0.001)
    }

    // MARK: - Persistence and clamping

    func testAmbientVolumePersistenceAndClamping() {
        let storage = InMemoryAudioSettingsStorage()
        let router1 = AudioRouter(storage: storage)

        // Clamp negative → 0
        router1.setAmbientVolume(-0.5)
        XCTAssertEqual(router1.ambientVolume, 0, accuracy: 0.001)
        // Clamp > 1 → 1
        router1.setAmbientVolume(2.0)
        XCTAssertEqual(router1.ambientVolume, 1, accuracy: 0.001)

        // Normal value persists
        router1.setAmbientVolume(0.45)
        router1.setVoiceVolume(0.77)

        // New router over same storage reads back.
        let router2 = AudioRouter(storage: storage)
        XCTAssertEqual(router2.ambientVolume, 0.45, accuracy: 0.001)
        XCTAssertEqual(router2.voiceVolume, 0.77, accuracy: 0.001)
    }

    func testVoiceVolumePersistenceAndClamping() {
        let storage = InMemoryAudioSettingsStorage()
        let router1 = AudioRouter(storage: storage)

        router1.setVoiceVolume(-1)
        XCTAssertEqual(router1.voiceVolume, 0, accuracy: 0.001)
        router1.setVoiceVolume(3)
        XCTAssertEqual(router1.voiceVolume, 1, accuracy: 0.001)
        router1.setVoiceVolume(0.6)

        let router2 = AudioRouter(storage: storage)
        XCTAssertEqual(router2.voiceVolume, 0.6, accuracy: 0.001)
    }

    // MARK: - Mixer trace contents and determinism (.skipped mode)

    func testMixerTraceContentsAndDeterminismSkippedMode() async throws {
        let engine = makeEngine()
        let captured = TraceCollector()
        engine.mixerSink = { trace in captured.append(trace) }

        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)
        engine.router.setMusicVolume(1.0)

        // Disable auto-drain so all events land in a single deterministic batch.
        engine.setDrainEnabled(false)

        // Fixed event sequence: sfx, music (ambientBed), sfx, music (ambientStop), sfx
        engine.play(.explosion(center: center, power: 500, velocity: nil, tick: 1))         // .sfx, priority 255
        engine.play(.ambientBed(biome: "cave", tick: 2))                                    // .music, priority 50
        engine.play(.spellCast(origin: center, spellId: "x", velocity: nil, tick: 3))       // .sfx, priority 180
        engine.play(.ambientStop(tick: 4))                                                  // .music, priority 50
        engine.play(.materialContact(material: .sand, secondaryMaterial: nil, position: center, intensity: 4, tick: 5)) // .sfx, priority 100

        engine.setDrainEnabled(true)
        engine.drainPendingForTesting()

        let traces = captured.all
        XCTAssertEqual(traces.count, 5)

        // Expected (bus, priority, effectiveVolume). tick=1 for all since drained together.
        // materialContact has intensity=4 → intensityScale = 4/255 ≈ 0.0157.
        // ambientBed/ambientStop don't get voiceIndex (looping beds use ambientPlayers).
        // Non-ambient items get voiceIndex 0, 1, 2 in allocation order.
        let expected: [(AudioRouter.Bus, UInt8, Float, Int?)] = [
            (.sfx, 255, 1.0, 0),
            (.music, 50, 1.0, nil),    // ambientBed
            (.sfx, 180, 1.0, 1),
            (.music, 50, 1.0, nil),    // ambientStop
            (.sfx, 100, 4.0/255.0, 2),
        ]
        for (i, trace) in traces.enumerated() {
            XCTAssertEqual(trace.bus, expected[i].0, "trace \(i) bus")
            XCTAssertEqual(trace.priority, expected[i].1, "trace \(i) priority")
            XCTAssertEqual(trace.tick, 1, "trace \(i) tick")
            XCTAssertEqual(trace.voiceIndex, expected[i].3, "trace \(i) voiceIndex")
            XCTAssertEqual(trace.duckGain, 1.0, accuracy: 0.001, "trace \(i) duckGain")
            XCTAssertEqual(trace.effectiveVolume, expected[i].2, accuracy: 0.001, "trace \(i) effectiveVolume")
        }
    }

    func testMixerTraceDeterminismTwoRuns() async throws {
        func runOnce() -> [AudioEngine.MixerTrace] {
            let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
            let captured = TraceCollector()
            engine.mixerSink = { trace in captured.append(trace) }

            engine.router.setMasterVolume(1.0)
            engine.router.setSfxVolume(1.0)
            engine.router.setMusicVolume(1.0)

            // Queue all events with auto-drain off, then drain them as one batch.
            engine.setDrainEnabled(false)
            engine.play(.explosion(center: center, power: 50, velocity: nil, tick: 1))   // explosionLow
            engine.play(.spellCast(origin: center, spellId: "a", velocity: nil, tick: 2))
            engine.play(.ambientBed(biome: "mine", tick: 3))
            engine.setDrainEnabled(true)
            engine.drainPendingForTesting()

            return captured.all
        }

        let run1 = runOnce()
        let run2 = runOnce()

        XCTAssertEqual(run1.count, run2.count)
        for (i, t1) in run1.enumerated() {
            let t2 = run2[i]
            XCTAssertEqual(t1.bus, t2.bus)
            XCTAssertEqual(t1.priority, t2.priority)
            XCTAssertEqual(t1.tick, t2.tick)
            XCTAssertEqual(t1.effectiveVolume, t2.effectiveVolume, accuracy: 0.001)
            XCTAssertEqual(t1.voiceIndex, t2.voiceIndex)
            XCTAssertEqual(t1.duckGain, t2.duckGain)
        }
    }

    func testMixerTraceRealModeNoEmission() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        let captured = TraceCollector()
        engine.mixerSink = { trace in captured.append(trace) }

        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)
        engine.router.setMusicVolume(1.0)

        engine.play(.explosion(center: center, power: 50, velocity: nil, tick: 1))

        // Real mode must NOT emit MixerTrace (zero per-event allocation on hot path).
        Thread.sleep(forTimeInterval: 0.2)
        XCTAssertEqual(captured.count, 0, ".real mode must not emit MixerTrace")
    }

    func testDrainBatchTickShared() async throws {
        // All items in one drain batch share the same tick value.
        let engine = makeEngine()
        let captured = TraceCollector()
        engine.mixerSink = { trace in captured.append(trace) }

        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        // Queue all events with auto-drain off, then drain as one batch.
        // Use power levels that map to distinct soundIDs (explosionLow, explosionMedium,
        // explosionHigh) so retrigger cooldown (per asset, per bucket) does not suppress.
        engine.setDrainEnabled(false)
        engine.play(.explosion(center: center, power: 10, velocity: nil, tick: 1))    // explosionLow
        engine.play(.explosion(center: center, power: 150, velocity: nil, tick: 2))   // explosionMedium
        engine.play(.explosion(center: center, power: 300, velocity: nil, tick: 3))   // explosionHigh
        engine.setDrainEnabled(true)
        engine.drainPendingForTesting()

        let traces = captured.all
        XCTAssertEqual(traces.count, 3)
        // Same batch → same tick (incremented once per batch).
        XCTAssertEqual(traces[0].tick, traces[1].tick)
        XCTAssertEqual(traces[1].tick, traces[2].tick)
        XCTAssertEqual(traces[0].tick, 1)
    }
}
