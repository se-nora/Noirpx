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

    func testStereoBusAndMasterFormatsRealMode() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.configureGraphIfNeededForTesting()
        let avEngine = engine.avEngine

        // Every bus mixer and the master mixer output two channels at 44.1 kHz.
        let mixers: [(name: String, node: AVAudioMixerNode)] = [
            ("sfxMixer", engine.sfxMixerNode), ("ambientMixer", engine.ambientMixerNode),
            ("musicMixer", engine.musicMixerNode), ("voiceMixer", engine.voiceMixerNode),
            ("masterMixer", engine.masterMixerNode),
        ]
        for (name, node) in mixers {
            let format = node.outputFormat(forBus: 0)
            XCTAssertEqual(format.channelCount, 2, "\(name) output channel count")
            XCTAssertEqual(format.sampleRate, 44_100, "\(name) output sample rate")
        }

        // The master -> main connection carries two channels as well.
        let point = try XCTUnwrap(avEngine.outputConnectionPoints(for: engine.masterMixerNode, outputBus: 0).first)
        XCTAssertEqual(avEngine.mainMixerNode.inputFormat(forBus: point.bus).channelCount, 2,
                       "main mixer input channel count")

        // Voice buffers stay mono; the per-voice pan places them in the stereo field.
        XCTAssertEqual(engine.voiceBufferFormatForTesting.channelCount, 1)
        XCTAssertEqual(engine.voiceBufferFormatForTesting.sampleRate, 44_100)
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
        // ambientBed/ambientStop don't get voiceIndex (they play nothing themselves).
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
            // The ducker moves only when stepped; none runs between these drains.
            XCTAssertEqual(trace.duckGain, 1.0, accuracy: 0.001, "trace \(i) duckGain: no ducker step has run in this batch")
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
        // Timing assertion: nothing reaches the sink within 200 ms.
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

    // MARK: - Voice stealing (.skipped mode)

    /// One event per `n`. Position (n * 16, 0) puts every event in its own 16x16
    /// retrigger bucket, so the cooldown never swallows one; the positionless
    /// ambient events carry none.
    private func scriptEvent(_ kind: AudioRouter.SoundID, n: Int) -> AudioEvent {
        let position = CellPosition(x: n * 16, y: 0)
        let tick = UInt64(n + 1)
        switch kind {
        case .explosionHigh: return .explosion(center: position, power: 500, velocity: nil, tick: tick)
        case .explosionMedium: return .explosion(center: position, power: 150, velocity: nil, tick: tick)
        case .playerDeath: return .playerDeath(position: position, tick: tick)
        case .playerHurt: return .playerHurt(position: position, damage: 1, tick: tick)
        case .spellCast: return .spellCast(origin: position, spellId: "x", velocity: nil, tick: tick)
        case .spellHit: return .spellHit(position: position, tick: tick)
        case .materialContact:
            return .materialContact(material: .sand, secondaryMaterial: nil, position: position, intensity: 200, tick: tick)
        case .goldPickup: return .goldPickup(position: position, cells: 1, tick: tick)
        case .ambientBed: return .ambientBed(biome: "cave", tick: tick)
        case .ambientStop: return .ambientStop(tick: tick)
        default: preconditionFailure("no script event for \(kind)")
        }
    }

    /// Plays `kinds` as one drain batch (global script index `firstIndex + i`) and
    /// returns the traces that batch emitted.
    private func playBatch(_ engine: AudioEngine, _ collector: TraceCollector,
                           _ kinds: [AudioRouter.SoundID], firstIndex: Int) -> [AudioEngine.MixerTrace] {
        engine.setDrainEnabled(false)
        collector.removeAll()
        for (offset, kind) in kinds.enumerated() {
            engine.play(scriptEvent(kind, n: firstIndex + offset))
        }
        XCTAssertEqual(engine.pendingCount, kinds.count)
        engine.setDrainEnabled(true)
        engine.drainPendingForTesting()
        return collector.all
    }

    /// Within one batch, a voice index granted again goes to a request whose priority
    /// is at least that of the request holding the index before.
    private func assertStealsNeverDemote(_ batch: [AudioEngine.MixerTrace],
                                         file: StaticString = #filePath, line: UInt = #line) {
        var holderPriority: [Int: UInt8] = [:]
        for (position, trace) in batch.enumerated() {
            guard let index = trace.voiceIndex else { continue }
            let priority = trace.soundID.priority
            if let previous = holderPriority[index] {
                XCTAssertGreaterThanOrEqual(priority, previous,
                                            "trace \(position) took voice \(index) from a higher priority holder",
                                            file: file, line: line)
            }
            holderPriority[index] = priority
        }
    }

    func testSkippedDrainStealsLowestPriorityThenHighestIndex() throws {
        let engine = makeEngine()
        let captured = TraceCollector()
        engine.mixerSink = { trace in captured.append(trace) }
        let sfxCap = try XCTUnwrap(VoiceAllocator.busCaps[.sfx])
        XCTAssertEqual(sfxCap, 64)

        // One batch: the .skipped drain releases its voices only when the batch ends.
        // 64 equal-priority contacts fill the sfx cap; the three loud sounds then steal.
        let kinds: [AudioRouter.SoundID] = Array(repeating: .materialContact, count: sfxCap)
            + [.explosionHigh, .playerDeath, .spellCast]
        let traces = playBatch(engine, captured, kinds, firstIndex: 0)

        XCTAssertEqual(traces.count, 67)
        XCTAssertTrue(traces.allSatisfy { $0.bus == .sfx })
        XCTAssertEqual(traces.prefix(sfxCap).map(\.voiceIndex), (0..<sfxCap).map { Optional($0) })
        // Equal priorities: the highest voice index goes first.
        XCTAssertEqual(traces.suffix(3).map(\.voiceIndex), [63, 62, 61])
        XCTAssertTrue(traces.allSatisfy { ($0.voiceIndex ?? 0) < sfxCap })
        assertStealsNeverDemote(traces)
        XCTAssertFalse(engine.isBusDuckerAtRestForTesting)
    }

    func testSkippedDrainDropsLowerPriorityAndStealsForHigherOrEqual() throws {
        let engine = makeEngine()
        let captured = TraceCollector()
        engine.mixerSink = { trace in captured.append(trace) }
        let sfxCap = try XCTUnwrap(VoiceAllocator.busCaps[.sfx])

        // 64 spellCast (priority 180) fill the cap. Then: materialContact (100) is
        // dropped; explosionHigh (255) steals; spellHit (170) is dropped; playerDeath
        // (250) steals; goldPickup (120) is dropped; spellCast (180, equal) steals.
        let kinds: [AudioRouter.SoundID] = Array(repeating: .spellCast, count: sfxCap)
            + [.materialContact, .explosionHigh, .spellHit, .playerDeath, .goldPickup, .spellCast]
        let traces = playBatch(engine, captured, kinds, firstIndex: 0)

        XCTAssertEqual(traces.count, 70)
        XCTAssertEqual(traces.suffix(6).map(\.voiceIndex), [nil, 63, nil, 62, nil, 61])
        XCTAssertTrue(traces.allSatisfy { ($0.voiceIndex ?? 0) < sfxCap })
        assertStealsNeverDemote(traces)
    }

    func testSkippedMixedPriorityRunIsIdenticalAcrossFreshEngines() throws {
        let sfxCap = try XCTUnwrap(VoiceAllocator.busCaps[.sfx])
        let fillKinds: [AudioRouter.SoundID] = [.playerDeath, .playerHurt, .explosionMedium, .spellCast]
        let fill = (0..<sfxCap).map { fillKinds[$0 % fillKinds.count] }
        let contend: [AudioRouter.SoundID] = [.explosionHigh, .materialContact, .ambientBed, .spellHit,
                                              .explosionHigh, .goldPickup, .ambientStop, .playerDeath]
        let batchKinds = fill + contend
        let batchCount = 3
        let stepsAfterBatch = [2, 40, 0]

        func runOnce() -> [[AudioEngine.MixerTrace]] {
            let engine = makeEngine()
            let captured = TraceCollector()
            engine.mixerSink = { trace in captured.append(trace) }
            var batches: [[AudioEngine.MixerTrace]] = []
            for batch in 0..<batchCount {
                batches.append(playBatch(engine, captured, batchKinds, firstIndex: batch * batchKinds.count))
                engine.advanceBusDuckerForTesting(steps: stepsAfterBatch[batch])
            }
            return batches
        }

        let run1 = runOnce()
        let run2 = runOnce()
        XCTAssertEqual(run1, run2)
        XCTAssertEqual(run1.flatMap { $0 }.count, 216)

        // After batch 1 two steps run (music depth 120 of 180); the batch-2 explosions
        // keep it attacking for 30 steps, so 40 steps end at depth 150 (10 releases of 3).
        let musicGain: [Float] = [1.0, 1 - 0.8 * 120 / 180, 1 - 0.8 * 150 / 180]
        let expectedVoices: [Int?] = Array(0..<sfxCap).map { Optional($0) } + [63, nil, nil, nil, 59, nil, nil, 55]
        for (batch, traces) in run1.enumerated() {
            XCTAssertEqual(traces.map(\.soundID), batchKinds, "batch \(batch) sounds")
            XCTAssertTrue(traces.allSatisfy { $0.tick == UInt64(batch + 1) }, "batch \(batch) tick")
            XCTAssertEqual(traces.map(\.voiceIndex), expectedVoices, "batch \(batch) voices")
            XCTAssertTrue(traces.allSatisfy { ($0.voiceIndex ?? 0) < sfxCap }, "batch \(batch) sfx cap")
            assertStealsNeverDemote(traces)
            for trace in traces {
                switch trace.bus {
                case .sfx:
                    XCTAssertEqual(trace.duckGain, 1.0, "batch \(batch) \(trace.soundID) duckGain")
                case .music:
                    XCTAssertEqual(trace.duckGain, musicGain[batch], accuracy: 1e-6, "batch \(batch) \(trace.soundID) duckGain")
                default:
                    XCTFail("unexpected bus \(trace.bus)")
                }
            }
            XCTAssertEqual(traces.filter { $0.bus == .music }.count, 2)
        }
    }

    // MARK: - Bus ducking (.skipped mode)

    private let ducksBuses: [AudioRouter.Bus] = [.music, .ambient, .voice]

    /// Plays an `explosionHigh` and drains it: the batch notes a ducking trigger.
    private func triggerDuck(_ engine: AudioEngine, tick: UInt64 = 1, at position: CellPosition? = nil) {
        engine.play(.explosion(center: position ?? center, power: 500, velocity: nil, tick: tick))
        engine.drainPendingForTesting()
    }

    func testExplosionHighDucksMusicBusAfterThreeSteps() {
        let engine = makeEngine()
        let captured = TraceCollector()
        engine.mixerSink = { trace in captured.append(trace) }

        triggerDuck(engine)
        XCTAssertTrue(engine.stepTickerWantsToRunForTesting)
        engine.advanceBusDuckerForTesting(steps: 3)

        XCTAssertEqual(engine.busDuckGainForTesting(.music), 0.2)
        XCTAssertEqual(engine.musicMixerNode.outputVolume, 0.2, accuracy: 1e-6)

        captured.removeAll()
        engine.play(.ambientBed(biome: "cave", tick: 2))
        engine.drainPendingForTesting()
        let bedTrace = captured.all.first
        XCTAssertEqual(bedTrace?.bus, .music)
        XCTAssertEqual(bedTrace?.duckGain, 0.2)

        captured.removeAll()
        engine.play(.spellCast(origin: CellPosition(x: 500, y: 500), spellId: "x", velocity: nil, tick: 3))
        engine.drainPendingForTesting()
        let spellTrace = captured.all.first
        XCTAssertEqual(spellTrace?.bus, .sfx)
        XCTAssertEqual(spellTrace?.duckGain, 1.0)
    }

    func testFullAttackSetsBusMixerOutputVolumes() {
        let engine = makeEngine()
        triggerDuck(engine)

        for step in 1...12 {
            engine.advanceBusDuckerForTesting(steps: 1)
            XCTAssertEqual(engine.sfxMixerNode.outputVolume, 1.0, "sfx mixer is never ducked, step \(step)")
            XCTAssertEqual(engine.masterMixerNode.outputVolume, 1.0, "master mixer is never ducked, step \(step)")
        }

        XCTAssertEqual(engine.ambientMixerNode.outputVolume, 0.5, accuracy: 1e-6)
        XCTAssertEqual(engine.voiceMixerNode.outputVolume, 0.7, accuracy: 1e-6)
        XCTAssertEqual(engine.musicMixerNode.outputVolume, 0.2, accuracy: 1e-6)
    }

    func testDuckerReturnsToRestAfterTwoHundredSteps() {
        let engine = makeEngine()
        triggerDuck(engine)

        engine.advanceBusDuckerForTesting(steps: 200)

        XCTAssertTrue(engine.isBusDuckerAtRestForTesting)
        XCTAssertEqual(engine.musicMixerNode.outputVolume, 1.0)
        XCTAssertEqual(engine.ambientMixerNode.outputVolume, 1.0)
        XCTAssertEqual(engine.voiceMixerNode.outputVolume, 1.0)
        XCTAssertFalse(engine.stepTickerWantsToRunForTesting)
    }

    func testStepTickerWantsToRunWhileCrossfadeRuns() {
        let engine = makeEngine()
        engine.setMusicCue(MusicCue(key: "title/a", baseAsset: "music-title-a", layerAsset: nil))
        engine.flushMusicForTesting()

        XCTAssertEqual(engine.crossfadeState().targetKey, "title/a")
        XCTAssertTrue(engine.isBusDuckerAtRestForTesting)
        XCTAssertTrue(engine.stepTickerWantsToRunForTesting)

        for _ in 0..<120 { engine.advanceCrossfadeForTesting() }

        XCTAssertNil(engine.crossfadeState().targetKey)
        XCTAssertFalse(engine.stepTickerWantsToRunForTesting)
    }

    func testMaterialContactDoesNotDuck() {
        let engine = makeEngine()
        engine.setDrainEnabled(false)
        engine.play(.materialContact(material: .sand, secondaryMaterial: nil, position: center, intensity: 200, tick: 1))
        engine.play(.spellCast(origin: CellPosition(x: 500, y: 500), spellId: "x", velocity: nil, tick: 2))
        engine.setDrainEnabled(true)
        engine.drainPendingForTesting()

        engine.advanceBusDuckerForTesting(steps: 3)

        for bus in [AudioRouter.Bus.sfx] + ducksBuses {
            XCTAssertEqual(engine.busDuckGainForTesting(bus), 1.0, "\(bus)")
        }
        XCTAssertTrue(engine.isBusDuckerAtRestForTesting)
        XCTAssertFalse(engine.stepTickerWantsToRunForTesting)
        XCTAssertEqual(engine.musicMixerNode.outputVolume, 1.0)
        XCTAssertEqual(engine.ambientMixerNode.outputVolume, 1.0)
        XCTAssertEqual(engine.voiceMixerNode.outputVolume, 1.0)
    }

    func testCooldownDemotedExplosionDoesNotDuck() {
        let engine = makeEngine()
        triggerDuck(engine, tick: 1)
        engine.advanceBusDuckerForTesting(steps: 200)
        XCTAssertTrue(engine.isBusDuckerAtRestForTesting)

        // The same sound in the same bucket one tick later is inside its retrigger window.
        triggerDuck(engine, tick: 2)

        XCTAssertTrue(engine.isBusDuckerAtRestForTesting)
        XCTAssertFalse(engine.stepTickerWantsToRunForTesting)
    }

    func testNilAllocationExplosionDoesNotDuck() {
        let engine = makeEngine()
        let captured = TraceCollector()
        engine.mixerSink = { trace in captured.append(trace) }

        // One batch: the .skipped drain releases its voices only when the batch ends.
        // 64 playerDeath (priority 250) in distinct buckets fill the sfx cap; the
        // explosionMedium (priority 200) then finds no steal victim at or below it.
        engine.setDrainEnabled(false)
        for index in 0..<64 {
            engine.play(.playerDeath(position: CellPosition(x: index * 16, y: 0), tick: 1))
        }
        engine.play(.explosion(center: CellPosition(x: 2000, y: 0), power: 150, velocity: nil, tick: 2))
        engine.setDrainEnabled(true)
        engine.drainPendingForTesting()

        let traces = captured.all
        XCTAssertEqual(traces.count, 65)
        XCTAssertEqual(traces.last?.soundID, .explosionMedium)
        XCTAssertNil(traces.last?.voiceIndex)
        XCTAssertTrue(engine.isBusDuckerAtRestForTesting)
        XCTAssertFalse(engine.stepTickerWantsToRunForTesting)
    }

    func testDeterministicModeDoesNotDuck() {
        // Regression pin only: .deterministic never calls noteTrigger. Not evidence that ducking works.
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                 engineStartMode: .deterministic)
        engine.play(.explosion(center: center, power: 500, velocity: nil, tick: 1))
        XCTAssertNotNil(engine.renderDeterministicBuffer())

        engine.advanceBusDuckerForTesting(steps: 3)

        XCTAssertEqual(engine.busDuckGainForTesting(.music), 1.0)
    }

    // MARK: - Step ticker (.real mode)

    func testRealModeDuckReleasesOnItsOwnAndRestarts() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                 engineStartMode: .real, preloadSynchronously: true)
        engine.configureGraphIfNeededForTesting()
        // Mute below the bus mixers; the ducker never writes masterMixer.
        engine.masterMixerNode.outputVolume = 0

        func playExplosion(tick: UInt64) {
            // A fresh bucket and tick each time: no retrigger cooldown.
            engine.play(.explosion(center: CellPosition(x: Int(tick), y: 0), power: 500, velocity: nil, tick: tick))
            engine.drainPendingForTesting()
        }
        /// Polls, latching any dip of the music gain and of the music mixer below unity, until
        /// the ducker is at rest. Assumes this thread resumes inside the ~1.5 s duck window; the
        /// dip is only asserted, never timed. Returns whether both dips were seen.
        func awaitDipThenRest() -> Bool {
            var sawGainDip = false
            var sawMixerDip = false
            let deadline = Date().addingTimeInterval(hostTestHangLimit)
            while Date() < deadline {
                if engine.busDuckGainForTesting(.music) < 1.0 { sawGainDip = true }
                if engine.musicMixerNode.outputVolume < 1.0 { sawMixerDip = true }
                if engine.isBusDuckerAtRestForTesting { break }
                Thread.sleep(forTimeInterval: 0.005)
            }
            return sawGainDip && sawMixerDip
        }
        func assertRestState(_ label: String) {
            XCTAssertTrue(engine.isBusDuckerAtRestForTesting, "\(label): ducker at rest")
            XCTAssertFalse(engine.stepTickerWantsToRunForTesting, "\(label): ticker idle")
            XCTAssertEqual(engine.musicMixerNode.outputVolume, 1.0, "\(label): music mixer")
            XCTAssertEqual(engine.ambientMixerNode.outputVolume, 1.0, "\(label): ambient mixer")
            XCTAssertEqual(engine.voiceMixerNode.outputVolume, 1.0, "\(label): voice mixer")
        }

        playExplosion(tick: 100)
        try XCTSkipUnless(engine.isEngineRunningForTesting, "no audio output device")
        XCTAssertFalse(engine.isBusDuckerAtRestForTesting, "trigger noted by the drain")
        XCTAssertTrue(awaitDipThenRest(), "first duck observed")
        assertRestState("after first release")

        playExplosion(tick: 200)
        XCTAssertFalse(engine.isBusDuckerAtRestForTesting, "second trigger noted")
        XCTAssertTrue(awaitDipThenRest(), "ticker restarted for second duck")
        assertRestState("after second release")
    }

    // MARK: - Stereo master path (offline render, .real mode)

    private static let offlineFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!

    /// Serves one 44.1 kHz mono 4410-frame 440 Hz sine (amplitude 0.5, RMS ~0.354) for every name.
    private final class SineVoiceLoader: AudioAssetLoading, @unchecked Sendable {
        let buffer: AVAudioPCMBuffer

        init() {
            let frames = 4410
            let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
            buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
            buffer.frameLength = AVAudioFrameCount(frames)
            let channel = buffer.floatChannelData![0]
            for index in 0..<frames {
                channel[index] = 0.5 * sin(2 * Float.pi * 440 * Float(index) / 44_100)
            }
        }

        func load(named name: String) -> AVAudioPCMBuffer? { buffer }
    }

    /// Gain 1, so the mixed voice is the stub's sample times the event volume.
    private var unityCatalog: SoundCatalog {
        let take = SoundCatalog.Take(resource: "stub.caf", startFrame: nil, frames: nil)
        let sound = SoundCatalog.Sound(takes: [take], gain: 1, retriggerTicks: SoundCatalog.defaultRetriggerTicks)
        return SoundCatalog(sounds: ["goldPickup": sound], beds: [:])
    }

    /// A `.real` engine whose AVAudioEngine renders offline into 44.1 kHz stereo, so the
    /// graph's mix is read back sample by sample with no output device.
    private func makeOfflineEngine(assetLoader: AudioAssetLoading = AudioAssetLoader(),
                                   soundCatalog: SoundCatalog? = nil) throws -> AudioEngine {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                 engineStartMode: .real, assetLoader: assetLoader,
                                 soundCatalog: soundCatalog, preloadSynchronously: true)
        engine.configureGraphIfNeededForTesting()
        try engine.audioQueue.sync {
            try engine.avEngine.enableManualRenderingMode(.offline, format: Self.offlineFormat,
                                                          maximumFrameCount: 4096)
        }
        engine.audioQueue.sync {}
        addTeardownBlock { engine.audioQueue.sync { engine.avEngine.stop() } }
        return engine
    }

    /// Renders `frames` frames from the engine's main mixer, `4096` at a time, and returns both channels.
    private func renderOffline(_ engine: AudioEngine, frames: Int) throws -> (left: [Float], right: [Float]) {
        var left: [Float] = []
        var right: [Float] = []
        left.reserveCapacity(frames)
        right.reserveCapacity(frames)
        try engine.audioQueue.sync {
            let avEngine = engine.avEngine
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: avEngine.manualRenderingFormat,
                                                        frameCapacity: 4096))
            var remaining = frames
            while remaining > 0 {
                let chunk = min(remaining, 4096)
                let status = try avEngine.renderOffline(AVAudioFrameCount(chunk), to: buffer)
                XCTAssertEqual(status, .success,
                               "offline render chunk failed (a macOS activation notification may have paused the engine)")
                guard status == .success, let channels = buffer.floatChannelData else { break }
                let count = Int(buffer.frameLength)
                left.append(contentsOf: UnsafeBufferPointer(start: channels[0], count: count))
                right.append(contentsOf: UnsafeBufferPointer(start: channels[1], count: count))
                remaining -= chunk
            }
        }
        return (left, right)
    }

    private func energy(_ samples: [Float]) -> Double {
        samples.reduce(0.0) { $0 + Double($1) * Double($1) }
    }

    private func rms(_ samples: [Float]) -> Double {
        samples.isEmpty ? 0 : (energy(samples) / Double(samples.count)).squareRoot()
    }

    /// A float32 non-interleaved stereo .caf in the temporary directory, removed at teardown.
    private func writeStereoFile(frames: Int, sampleRate: Double,
                                 left: (Int) -> Float, right: (Int) -> Float) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("caf")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate,
                                                 channels: 2, interleaved: false))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
        buffer.frameLength = AVAudioFrameCount(frames)
        let channels = try XCTUnwrap(buffer.floatChannelData)
        for index in 0..<frames {
            channels[0][index] = left(index)
            channels[1][index] = right(index)
        }
        // Scoped so the writer closes the file before anything reads it.
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings,
                                       commonFormat: .pcmFormatFloat32, interleaved: false)
            try file.write(from: buffer)
        }
        return url
    }

    /// Plays `url` through a new player on the music mixer. This bypasses applyMusicCue and
    /// MusicStream and renders the real musicMixer -> masterMixer -> mainMixer path.
    private func playThroughMusicMixer(_ engine: AudioEngine, url: URL) throws {
        try engine.audioQueue.sync {
            let file = try AVAudioFile(forReading: url)
            let player = AVAudioPlayerNode()
            engine.avEngine.attach(player)
            engine.avEngine.connect(player, to: engine.musicMixerNode, format: file.processingFormat)
            player.scheduleFile(file, at: nil)
            try engine.avEngine.start()
            player.play()
        }
    }

    /// A 48 kHz, 1 s stereo music file played through the music mixer, rendered for 44100 frames
    /// and cut to frames 1024..<44100 (past the start-up transient).
    private func renderMusicFile(left: @escaping (Int) -> Float, right: @escaping (Int) -> Float)
        throws -> (engine: AudioEngine, left: [Float], right: [Float]) {
        let engine = try makeOfflineEngine()
        let url = try writeStereoFile(frames: 48_000, sampleRate: 48_000, left: left, right: right)
        try playThroughMusicMixer(engine, url: url)
        let rendered = try renderOffline(engine, frames: 44_100)
        return (engine, Array(rendered.left[1024..<44_100]), Array(rendered.right[1024..<44_100]))
    }

    private func sine440At48k(_ index: Int) -> Float {
        0.5 * sin(2 * Float.pi * 440 * Float(index) / 48_000)
    }

    /// Plays a gold pickup `positionX` cells from a listener at the origin through the production
    /// `.real` drain, and renders 8192 frames. Returns the pending item's pan, volume and rate.
    private func renderGoldPickup(atX positionX: Int) throws
        -> (pan: Float, volume: Float, rate: Float, left: [Float], right: [Float], engine: AudioEngine) {
        let engine = try makeOfflineEngine(assetLoader: SineVoiceLoader(), soundCatalog: unityCatalog)
        // Without a listener play() yields pan 0 and gain 1.
        engine.listenerPosition = CellPosition(x: 0, y: 0)
        engine.setDrainEnabled(false)
        engine.play(.goldPickup(position: CellPosition(x: positionX, y: 0), cells: 1, tick: 1))
        let item = try XCTUnwrap(engine.pendingItems.first)
        engine.setDrainEnabled(true)
        engine.drainPendingForTesting()
        let rendered = try renderOffline(engine, frames: 8192)
        return (item.pan, item.volume, item.rate, rendered.left, rendered.right, engine)
    }

    func testLeftOnlyMusicFileStaysLeftThroughMasterPath() throws {
        let result = try renderMusicFile(left: sine440At48k, right: { _ in 0 })
        let rmsLeft = rms(result.left)
        let peakRight = result.right.map { abs($0) }.max() ?? 0

        XCTAssertGreaterThan(rmsLeft, 0.1, "left channel carries the input (input RMS ~0.354)")
        // -120 dBFS: float rounding in the mixers sits far below it, any leaked signal far above.
        XCTAssertLessThanOrEqual(peakRight, 1e-6, "right channel stays silent; peak |R| = \(peakRight)")
        XCTAssertEqual(result.engine.engineRestartCountsForTesting.attempts, 0,
                       "a restart stops voices; the render would pass on silence")
    }

    func testCenteredMusicFileIsEqualOnBothChannels() throws {
        let result = try renderMusicFile(left: sine440At48k, right: sine440At48k)
        let rmsLeft = rms(result.left)
        let rmsRight = rms(result.right)

        XCTAssertGreaterThan(rmsLeft, 0.1, "left channel carries the input (input RMS ~0.354)")
        XCTAssertLessThanOrEqual(abs(rmsLeft - rmsRight), 0.01 * rmsLeft, "L and R levels match")
        XCTAssertEqual(result.engine.engineRestartCountsForTesting.attempts, 0,
                       "a restart stops voices; the render would pass on silence")
    }

    func testVoicePannedHardLeftIsQuieterOnRight() throws {
        let result = try renderGoldPickup(atX: -24)
        let energyLeft = energy(result.left)
        let energyRight = energy(result.right)

        XCTAssertEqual(result.pan, -1, "event 24 cells left of the listener pans hard left")
        XCTAssertEqual(result.rate, 1)
        XCTAssertGreaterThan(energyLeft, 0)
        // At least 20 dB down; loose because the pan law is not documented.
        XCTAssertLessThan(energyRight, 0.01 * energyLeft, "right channel is quieter than left")
        XCTAssertEqual(result.engine.engineRestartCountsForTesting.attempts, 0,
                       "a restart stops voices; the render would pass on silence")
    }

    func testCenteredVoiceIsEqualOnBothChannels() throws {
        let result = try renderGoldPickup(atX: 0)
        let energyLeft = energy(result.left)
        let energyRight = energy(result.right)

        XCTAssertEqual(result.pan, 0, "event at the listener is centered")
        XCTAssertGreaterThan(energyLeft, 0)
        XCTAssertLessThanOrEqual(abs(energyLeft - energyRight), 0.01 * energyLeft, "L and R energy match")
        XCTAssertEqual(result.engine.engineRestartCountsForTesting.attempts, 0,
                       "a restart stops voices; the render would pass on silence")
    }

    // MARK: - Voice stealing and release (offline render, .real mode)

    /// Serves "silent" (zeros) and "tone" (440 Hz sine, amplitude 0.5), both 2 s of 44.1 kHz mono.
    private final class SilentAndToneLoader: AudioAssetLoading, @unchecked Sendable {
        private let silent: AVAudioPCMBuffer
        private let tone: AVAudioPCMBuffer

        init() {
            let frames = 88_200
            let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
            silent = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
            tone = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
            silent.frameLength = AVAudioFrameCount(frames)
            tone.frameLength = AVAudioFrameCount(frames)
            silent.floatChannelData![0].update(repeating: 0, count: frames)
            let channel = tone.floatChannelData![0]
            for index in 0..<frames {
                channel[index] = 0.5 * sin(2 * Float.pi * 440 * Float(index) / 44_100)
            }
        }

        func load(named name: String) -> AVAudioPCMBuffer? {
            switch name {
            case "silent": return silent
            case "tone": return tone
            default: return nil
            }
        }
    }

    /// An offline engine where goldPickup is silent and spellHit, the higher priority, is a tone.
    private func makeVoiceEngine() throws -> AudioEngine {
        func sound(_ resource: String) -> SoundCatalog.Sound {
            let take = SoundCatalog.Take(resource: resource, startFrame: nil, frames: nil)
            return SoundCatalog.Sound(takes: [take], gain: 1, retriggerTicks: SoundCatalog.defaultRetriggerTicks)
        }
        let catalog = SoundCatalog(sounds: ["goldPickup": sound("silent.caf"), "spellHit": sound("tone.caf")],
                                   beds: [:])
        return try makeOfflineEngine(assetLoader: SilentAndToneLoader(), soundCatalog: catalog)
    }

    /// Plays `count` events of `kind`, from script index `firstIndex`, in one drain.
    private func playVoices(_ engine: AudioEngine, _ kind: AudioRouter.SoundID, count: Int, firstIndex: Int = 0) {
        engine.setDrainEnabled(false)
        for n in firstIndex..<(firstIndex + count) {
            engine.play(scriptEvent(kind, n: n))
        }
        engine.setDrainEnabled(true)
        engine.drainPendingForTesting()
    }

    /// Polls until `condition` holds; fails once the hang limit passes.
    private func waitUntil(_ label: String, file: StaticString = #filePath, line: UInt = #line,
                           _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while !condition() {
            guard Date() < deadline else {
                XCTFail("timed out waiting for \(label)", file: file, line: line)
                return
            }
            Thread.sleep(forTimeInterval: 0.005)
        }
    }

    func testStolenVoicePlaysNewSoundAtOnceAndIgnoresOldCompletion() throws {
        continueAfterFailure = false
        let engine = try makeVoiceEngine()

        playVoices(engine, .goldPickup, count: 64)
        XCTAssertTrue(engine.isEngineRunningForTesting)
        _ = try renderOffline(engine, frames: 512)
        XCTAssertEqual(engine.voicePoolCountsForTesting.occupied, 64, "the sfx bus is full")

        // Steals voice 63.
        playVoices(engine, .spellHit, count: 1, firstIndex: 64)
        let rendered = try renderOffline(engine, frames: 4096)
        XCTAssertGreaterThan(rms(rendered.left), 0.05, "the new sound is heard at once")

        // Also ends on a wrongly freed voice, so that regression fails at once.
        waitUntil("the old completion") {
            engine.voicePoolCountsForTesting.ignoredReleases >= 1 || !engine.voiceStateForTesting(63).isAllocated
        }
        XCTAssertEqual(engine.voicePoolCountsForTesting.ignoredReleases, 1)
        let voice = engine.voiceStateForTesting(63)
        XCTAssertTrue(voice.isAllocated, "the old completion left the new sound's voice allocated")
        XCTAssertTrue(voice.isPlaying)
        XCTAssertEqual(engine.voicePoolCountsForTesting.occupied, 64)
        XCTAssertEqual(engine.engineRestartCountsForTesting.attempts, 0)
    }

    func testFinishedVoiceIsReleasedByItsCompletion() throws {
        let engine = try makeVoiceEngine()

        playVoices(engine, .goldPickup, count: 1)
        XCTAssertTrue(engine.isEngineRunningForTesting)
        _ = try renderOffline(engine, frames: 96_000)

        waitUntil("the voice release") { engine.voicePoolCountsForTesting.occupied == 0 }
        XCTAssertEqual(engine.voicePoolCountsForTesting.ignoredReleases, 0)
        XCTAssertEqual(engine.engineRestartCountsForTesting.attempts, 0)
    }

    func testEngineRestartStillReleasesPooledVoices() throws {
        let engine = try makeVoiceEngine()

        playVoices(engine, .goldPickup, count: 3)
        XCTAssertTrue(engine.isEngineRunningForTesting)
        XCTAssertEqual(engine.voicePoolCountsForTesting.occupied, 3)

        engine.handleInterruptionBegan()
        engine.handleInterruptionEnded(shouldResume: true)

        waitUntil("the voice releases") { engine.voicePoolCountsForTesting.occupied == 0 }
        XCTAssertEqual(engine.engineRestartCountsForTesting.attempts, 1)
    }
}
