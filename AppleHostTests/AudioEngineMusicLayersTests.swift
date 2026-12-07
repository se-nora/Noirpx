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

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return items.count
    }

    func removeAll() {
        lock.lock(); defer { lock.unlock() }
        items.removeAll()
    }
}

// Thread-safe trace collector mirroring SinkCollector.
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
}

final class AudioEngineMusicLayersTests: XCTestCase {

    // MARK: - Helpers

    private func makeEngine() -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
    }

    // MARK: - Tests

    /// Test 1: Verify dual-layer ambientBed creates two looping players (base + layer1) with correct initial gains.
    func testDualLayerPlayback() throws {
        let engine = makeEngine()
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(0.8)
        engine.router.setSfxVolume(1.0)

        // Install sink BEFORE play to capture the ambientBed call
        let sinkCollector = SinkCollector()
        engine.router.sink = { id, vol, pan in sinkCollector.append(id, vol, pan) }

        // Play ambientBed for Mossy Surface biome using display name
        engine.play(.ambientBed(biome: "Mossy Surface", tick: 1))
        engine.drainPendingForTesting()

        // Query player state via test hook using biome slug
        let state = engine.musicLayerState(forBiome: "surface")
        XCTAssertNotNil(state, "players should exist for surface biome")
        XCTAssertEqual(state?.count, 2, "should have 2 layers (base + layer1)")
        XCTAssertEqual(state?[0].layer, 0)
        XCTAssertEqual(state?[0].volume ?? 0, 0.8, accuracy: 0.001, "base layer at musicVolume * 1.0")
        XCTAssertTrue(state?[0].isPlaying ?? false, "base layer should be playing")
        XCTAssertEqual(state?[1].layer, 1)
        XCTAssertEqual(state?[1].volume ?? 0, 0.0, accuracy: 0.001, "layer1 at musicVolume * 0.0")
        XCTAssertTrue(state?[1].isPlaying ?? false, "layer1 should be playing (looped, just silent)")

        // Sink receives exactly ONE .ambientBed call with volume 0.8, pan 0.0
        XCTAssertEqual(sinkCollector.count, 1, "sink should receive exactly one call per ambientBed play")
        let sinkCall = sinkCollector.all[0]
        XCTAssertEqual(sinkCall.0, .ambientBed, "soundID should be ambientBed")
        XCTAssertEqual(sinkCall.1, 0.8, accuracy: 0.001, "sink volume should be master * musicVolume = 0.8")
        XCTAssertEqual(sinkCall.2, 0.0, accuracy: 0.001, "sink pan should be 0.0 (positionless)")
    }

    /// Test 2: Verify 120-step equal-power crossfade curve (cos² + sin² ≈ 1) and monotonic gain transition.
    func testCrossfadeCurve() throws {
        let engine = makeEngine()
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(1.0)

        // Start crossfade from Surface to Collapsed Mine
        engine.play(.ambientBed(biome: "Surface", tick: 1))
        engine.drainPendingForTesting()
        engine.play(.ambientBed(biome: "Collapsed Mine", tick: 2))
        engine.drainPendingForTesting()

        // Track previous gains for monotonic tolerance form
        var prevOutgoing = cos(Float(0) / 120.0 * .pi / 2)
        var prevIncoming = sin(Float(0) / 120.0 * .pi / 2)

        // Drive crossfade through steps 1...119
        for step in 1...119 {
            engine.advanceCrossfadeForTesting()
            let state = engine.crossfadeState()
            XCTAssertEqual(state.step, step)
            // Equal-power: outgoing^2 + incoming^2 ≈ 1.0
            let sumOfSquares = state.outgoingGain * state.outgoingGain + state.incomingGain * state.incomingGain
            XCTAssertEqual(sumOfSquares, 1.0, accuracy: 0.001, "Step \(step): sum of squares = \(sumOfSquares)")
            // Monotonic: outgoing decreases, incoming increases (with Float tolerance)
            XCTAssertLessThanOrEqual(state.outgoingGain, prevOutgoing + 0.001, "Outgoing should decrease at step \(step)")
            XCTAssertGreaterThanOrEqual(state.incomingGain, prevIncoming - 0.001, "Incoming should increase at step \(step)")
            prevOutgoing = state.outgoingGain
            prevIncoming = state.incomingGain
        }

        // Step 120 triggers completion; step resets to 0 (no active crossfade)
        engine.advanceCrossfadeForTesting()
        let finalState = engine.crossfadeState()
        XCTAssertEqual(finalState.step, 0)
        XCTAssertNil(finalState.targetBiome)
        XCTAssertEqual(finalState.outgoingGain, 1.0, accuracy: 0.001)
        XCTAssertEqual(finalState.incomingGain, 0.0, accuracy: 0.001)

        // Current biome should now be mine (slug)
        let currentState = engine.musicLayerState(forBiome: "mine")
        XCTAssertNotNil(currentState)
        XCTAssertEqual(currentState?.count, 2)
        XCTAssertEqual(currentState?[0].volume ?? 0, 1.0, accuracy: 0.001, "Base at full volume after crossfade")
        XCTAssertTrue(currentState?[0].isPlaying ?? false)

        // Old biome players should be stopped (nil after stopBiomePlayers)
        let oldState = engine.musicLayerState(forBiome: "surface")
        XCTAssertNil(oldState, "surface players should be detached after crossfade completion")
    }

    /// Test 3: Verify `musicVolume` attenuates both base and layer1 equally (× musicVolume), and recovery works.
    func testDuckingAffectsBothLayers() throws {
        // Test at musicVolume = 0.2
        let engine = makeEngine()
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(0.2)

        engine.play(.ambientBed(biome: "Surface", tick: 1))
        engine.drainPendingForTesting()

        var state = engine.musicLayerState(forBiome: "surface")
        XCTAssertNotNil(state)
        XCTAssertEqual(state?.count, 2)
        XCTAssertEqual(state?[0].volume ?? 0, 0.2, accuracy: 0.001, "base volume == 1.0 * 0.2")
        XCTAssertEqual(state?[1].volume ?? 0, 0.0, accuracy: 0.001, "layer1 volume == 0.0 * 0.2")

        // Change musicVolume to 1.0
        engine.router.setMusicVolume(1.0)

        // Re-trigger same biome (simulates volume change propagation)
        engine.play(.ambientBed(biome: "Surface", tick: 2))
        engine.drainPendingForTesting()

        // Query again: base volume == 1.0, layer1 volume == 0.0
        state = engine.musicLayerState(forBiome: "surface")
        XCTAssertNotNil(state)
        XCTAssertEqual(state?.count, 2)
        XCTAssertEqual(state?[0].volume ?? 0, 1.0, accuracy: 0.001, "base volume == 1.0 * 1.0 after musicVolume change")
        XCTAssertEqual(state?[1].volume ?? 0, 0.0, accuracy: 0.001, "layer1 volume == 0.0 * 1.0 after musicVolume change")
    }

    /// Test 4: Verify byte-for-byte (within FP tolerance) reproducibility of a biome sequence across two fresh engines.
    func testDeterministicCrossfade() throws {
        // Sequence: Surface → Mine → Coal → Flooded → Surface (5 plays, 4 crossfades)
        let biomeSequence = [
            ("Surface", "surface"),
            ("Collapsed Mine", "mine"),
            ("Coal Works", "coal"),
            ("Flooded Galleries", "flooded"),
            ("Surface", "surface")
        ]

        func runOnce() -> (traces: [AudioEngine.MixerTrace], sinks: [(AudioRouter.SoundID, Float, Float)]) {
            let engine = makeEngine()
            let traceCollector = TraceCollector()
            let sinkCollector = SinkCollector()

            // Install sinks BEFORE any play()
            engine.mixerSink = { trace in traceCollector.append(trace) }
            engine.router.sink = { id, vol, pan in sinkCollector.append(id, vol, pan) }

            engine.router.setMasterVolume(1.0)
            engine.router.setSfxVolume(1.0)
            engine.router.setMusicVolume(1.0)

            var tick: UInt64 = 1
            for (index, (displayName, _)) in biomeSequence.enumerated() {
                engine.play(.ambientBed(biome: displayName, tick: tick))
                engine.drainPendingForTesting()
                tick += 1

                // If not first biome, drive crossfade to completion (120 steps)
                if index > 0 {
                    for _ in 1...120 {
                        engine.advanceCrossfadeForTesting()
                    }
                }
            }

            return (traceCollector.all, sinkCollector.all)
        }

        let run1 = runOnce()
        let run2 = runOnce()

        // Assert trace sequences identical
        XCTAssertEqual(run1.traces.count, run2.traces.count, "trace count should match")
        for (i, t1) in run1.traces.enumerated() {
            let t2 = run2.traces[i]
            XCTAssertEqual(t1.bus, t2.bus, "trace \(i) bus")
            XCTAssertEqual(t1.priority, t2.priority, "trace \(i) priority")
            XCTAssertEqual(t1.tick, t2.tick, "trace \(i) tick")
            XCTAssertEqual(t1.effectiveVolume, t2.effectiveVolume, accuracy: 0.001, "trace \(i) effectiveVolume")
            XCTAssertEqual(t1.voiceIndex, t2.voiceIndex, "trace \(i) voiceIndex")
            XCTAssertEqual(t1.duckGain, t2.duckGain, accuracy: 0.001, "trace \(i) duckGain")
        }

        // Assert sink captures identical sequences
        XCTAssertEqual(run1.sinks.count, run2.sinks.count, "sink count should match")
        for (i, s1) in run1.sinks.enumerated() {
            let s2 = run2.sinks[i]
            XCTAssertEqual(s1.0, s2.0, "sink \(i) soundID")
            XCTAssertEqual(s1.1, s2.1, accuracy: 0.001, "sink \(i) volume")
            XCTAssertEqual(s1.2, s2.2, accuracy: 0.001, "sink \(i) pan")
        }

        // Assert final biome (Surface) base player at volume 1.0, layer1 at 0.0, playing
        // We need to run one more time to check final state since runOnce() doesn't return engine
        let engine = makeEngine()
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)
        engine.router.setMusicVolume(1.0)
        var tick: UInt64 = 1
        for (displayName, _) in biomeSequence {
            engine.play(.ambientBed(biome: displayName, tick: tick))
            engine.drainPendingForTesting()
            tick += 1
            if tick > 2 { // after first biome
                for _ in 1...120 {
                    engine.advanceCrossfadeForTesting()
                }
            }
        }
        let finalState = engine.musicLayerState(forBiome: "surface")
        XCTAssertNotNil(finalState, "final surface biome should have players")
        XCTAssertEqual(finalState?.count, 2)
        XCTAssertEqual(finalState?[0].volume ?? 0, 1.0, accuracy: 0.001, "final base volume should be 1.0")
        XCTAssertTrue(finalState?[0].isPlaying ?? false, "final base should be playing")
        XCTAssertEqual(finalState?[1].volume ?? 0, 0.0, accuracy: 0.001, "final layer1 volume should be 0.0")
        XCTAssertTrue(finalState?[1].isPlaying ?? false, "final layer1 should be playing")
    }

    /// Test 5: Verify A→B→C rapid transitions (< 1s simulated, i.e., crossfade interrupted twice) complete without crash and final biome plays at full gain.
    /// Each interrupt starts a fresh 120-step crossfade from the present gains.
    func testRapidTransition() throws {
        let engine = makeEngine()
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(1.0)

        // Surface (tick 1)
        engine.play(.ambientBed(biome: "Surface", tick: 1))
        engine.drainPendingForTesting()

        // Collapsed Mine (tick 2) — crossfade starts
        engine.play(.ambientBed(biome: "Collapsed Mine", tick: 2))
        engine.drainPendingForTesting()

        // Advance 10 steps
        for _ in 1...10 {
            engine.advanceCrossfadeForTesting()
        }
        var state = engine.crossfadeState()
        XCTAssertEqual(state.step, 10, "crossfade should be at step 10")
        XCTAssertGreaterThan(state.incomingGain, 0.0, "incoming gain should be > 0 after 10 steps")
        XCTAssertLessThan(state.outgoingGain, 1.0, "outgoing gain should be < 1 after 10 steps")

        // Coal Works (tick 3) interrupt — interrupts Mine crossfade (Case 3)
        // Immediately after interrupt: step=0, new target silent, nothing else jumps
        let outgoingBeforeFirst = state.outgoingGain
        engine.play(.ambientBed(biome: "Coal Works", tick: 3))
        engine.drainPendingForTesting()

        state = engine.crossfadeState()
        XCTAssertEqual(state.step, 0, "crossfade step should reset to 0 immediately after interrupt")
        XCTAssertEqual(state.incomingGain, 0.0, accuracy: 0.001, "incoming gain should start at 0.0 after interrupt")
        XCTAssertEqual(state.outgoingGain, outgoingBeforeFirst, accuracy: 0.001, "outgoing gain should not jump at interrupt")

        // Advance 10 steps on fresh crossfade
        for _ in 1...10 {
            engine.advanceCrossfadeForTesting()
        }
        state = engine.crossfadeState()
        XCTAssertEqual(state.step, 10, "crossfade should be at step 10 on new crossfade")

        let outgoingBeforeSecond = engine.crossfadeState().outgoingGain

        // Flooded Galleries (tick 4) interrupt — interrupts Coal crossfade (Case 3)
        engine.play(.ambientBed(biome: "Flooded Galleries", tick: 4))
        engine.drainPendingForTesting()

        // After second interrupt, the step restarts and gains carry over
        state = engine.crossfadeState()
        XCTAssertEqual(state.step, 0, "crossfade step should reset to 0 immediately after second interrupt")
        XCTAssertEqual(state.incomingGain, 0.0, accuracy: 0.001, "incoming gain should start at 0.0 after second interrupt")
        XCTAssertEqual(state.outgoingGain, outgoingBeforeSecond, accuracy: 0.001, "outgoing gain should not jump at second interrupt")

        // Drive remaining crossfade to completion: steps 1...120 (120 calls)
        for _ in 1...120 {
            engine.advanceCrossfadeForTesting()
        }

        // Final crossfade state: complete
        state = engine.crossfadeState()
        XCTAssertEqual(state.step, 0, "crossfade step should reset to 0 after completion")
        XCTAssertNil(state.targetBiome, "targetBiome should be nil after completion")
        XCTAssertEqual(state.outgoingGain, 1.0, accuracy: 0.001, "outgoingGain should reset to 1.0")
        XCTAssertEqual(state.incomingGain, 0.0, accuracy: 0.001, "incomingGain should reset to 0.0")

        // Final biome (flooded) should be playing at full gain
        let floodedState = engine.musicLayerState(forBiome: "flooded")
        XCTAssertNotNil(floodedState, "flooded biome should have players")
        XCTAssertEqual(floodedState?.count, 2)
        XCTAssertEqual(floodedState?[0].volume ?? 0, 1.0, accuracy: 0.001, "flooded base volume should be 1.0")
        XCTAssertTrue(floodedState?[0].isPlaying ?? false, "flooded base should be playing")
        XCTAssertEqual(floodedState?[1].volume ?? 0, 0.0, accuracy: 0.001, "flooded layer1 volume should be 0.0")
        XCTAssertTrue(floodedState?[1].isPlaying ?? false, "flooded layer1 should be playing")

        // Intermediate biomes should be nil (stopBiomePlayers removes entries)
        XCTAssertNil(engine.musicLayerState(forBiome: "surface"), "surface players should be detached")
        XCTAssertNil(engine.musicLayerState(forBiome: "mine"), "mine players should be detached")
        XCTAssertNil(engine.musicLayerState(forBiome: "coal"), "coal players should be detached")
    }

    /// An interrupt, including a return to a biome still fading out, leaves every
    /// audible volume where it was and keeps the crossfade equal-power.
    func testInterruptedCrossfadeKeepsVolumesContinuous() throws {
        let engine = makeEngine()
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(1.0)
        let biomes = ["surface", "mine", "coal"]
        func volumes() -> [Float] {
            biomes.map { engine.musicLayerState(forBiome: $0)?[0].volume ?? 0 }
        }
        func enter(_ biome: String, tick: UInt64) {
            engine.play(.ambientBed(biome: biome, tick: tick))
            engine.drainPendingForTesting()
        }

        enter("surface", tick: 1)
        var tick: UInt64 = 1
        // mine, then coal interrupts, then back to mine while it fades, then
        // surface (the current biome) again, which leaves the crossfade alone.
        for biome in ["mine", "coal", "mine", "surface"] {
            let before = volumes()
            tick += 1
            enter(biome, tick: tick)
            for (name, (old, new)) in zip(biomes, zip(before, volumes())) {
                XCTAssertEqual(new, old, accuracy: 0.001, "\(name) jumps on entering \(biome)")
            }
            for _ in 1...90 {
                engine.advanceCrossfadeForTesting()
                let power = volumes().reduce(0) { $0 + $1 * $1 }
                XCTAssertEqual(power, 1.0, accuracy: 0.001, "equal power after entering \(biome)")
            }
        }

        for _ in 1...30 {
            engine.advanceCrossfadeForTesting()
        }
        XCTAssertEqual(volumes()[1], 1.0, accuracy: 0.001, "mine ends at full volume")
        XCTAssertNil(engine.musicLayerState(forBiome: "surface"))
        XCTAssertNil(engine.musicLayerState(forBiome: "coal"))
    }

    /// Test 6: Verify Case 4 race — interrupt at step 0 (before first tick) stops previous target's players.
    /// A→B (step 0) → C should orphan B's players if not stopped.
    func testInterruptAtStepZero() throws {
        let engine = makeEngine()
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(1.0)

        // Surface (tick 1)
        engine.play(.ambientBed(biome: "Surface", tick: 1))
        engine.drainPendingForTesting()

        // Collapsed Mine (tick 2) — crossfade starts at step 0
        engine.play(.ambientBed(biome: "Collapsed Mine", tick: 2))
        engine.drainPendingForTesting()

        // Verify crossfade is at step 0 (before first advanceCrossfadeForTesting)
        var state = engine.crossfadeState()
        XCTAssertEqual(state.step, 0, "crossfade should be at step 0 immediately after biome change")
        XCTAssertEqual(state.targetBiome, "mine", "target biome should be mine")
        XCTAssertEqual(state.outgoingGain, 1.0, accuracy: 0.001, "outgoing gain should be 1.0 at step 0")
        XCTAssertEqual(state.incomingGain, 0.0, accuracy: 0.001, "incoming gain should be 0.0 at step 0")

        // Coal Works (tick 3) interrupt — interrupts at step 0 (Case 4)
        engine.play(.ambientBed(biome: "Coal Works", tick: 3))
        engine.drainPendingForTesting()

        // Crossfade should reset for new target
        engine.advanceCrossfadeForTesting()
        state = engine.crossfadeState()
        XCTAssertEqual(state.step, 1, "crossfade should advance to step 1")
        XCTAssertEqual(state.targetBiome, "coal", "target biome should now be coal")

        // Complete the crossfade to coal
        for _ in 2...120 {
            engine.advanceCrossfadeForTesting()
        }
        state = engine.crossfadeState()
        XCTAssertEqual(state.step, 0, "crossfade should complete")
        XCTAssertNil(state.targetBiome, "targetBiome should be nil after completion")

        // Coal should be current biome at full gain
        let coalState = engine.musicLayerState(forBiome: "coal")
        XCTAssertNotNil(coalState, "coal biome should have players")
        XCTAssertEqual(coalState?[0].volume ?? 0, 1.0, accuracy: 0.001, "coal base volume should be 1.0")

        // Mine players should be stopped (orphaned players would leak)
        XCTAssertNil(engine.musicLayerState(forBiome: "mine"), "mine players should be detached after step-0 interrupt")
        // Surface players should also be stopped (outgoing of the interrupted crossfade)
        XCTAssertNil(engine.musicLayerState(forBiome: "surface"), "surface players should be detached")
    }

    /// Test 7: Every biome's stem pair in the manifest loads, is mono or stereo,
    /// and shares one format and length so base and layer1 loop in step.
    func testAllMusicStemPairsLoadWithMatchingFormatAndLength() throws {
        let engine = makeEngine()
        let manifest = engine.manifestForTesting()

        let musicKeys = manifest.keys.filter { $0.hasPrefix("music-") && ($0.hasSuffix("-base") || $0.hasSuffix("-layer1")) }
        XCTAssertEqual(musicKeys.count, 16, "manifest should have 16 music-* keys (8 biomes × base + layer1)")

        for baseKey in musicKeys.filter({ $0.hasSuffix("-base") }).sorted() {
            let layerKey = baseKey.dropLast("base".count) + "layer1"
            let baseName = try XCTUnwrap(manifest[baseKey])
            let layerName = try XCTUnwrap(manifest[String(layerKey)], "\(layerKey) should be in the manifest")
            let base = try XCTUnwrap(engine.loadAssetForTesting(named: baseName), "\(baseKey) should load a buffer")
            let layer = try XCTUnwrap(engine.loadAssetForTesting(named: layerName), "\(layerKey) should load a buffer")
            XCTAssertGreaterThan(base.frameLength, 0, "\(baseKey) buffer should be non-empty")
            XCTAssertTrue((1...2).contains(base.format.channelCount), "\(baseKey) should be mono or stereo")
            XCTAssertEqual(layer.format, base.format, "\(layerKey) format should match \(baseKey)")
            XCTAssertEqual(layer.frameLength, base.frameLength, "\(layerKey) length should match \(baseKey)")
        }
    }
}
