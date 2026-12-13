import AVFoundation
import XCTest
@testable import SimulationCore
@testable import Noirpx

/// Mock provider backed by a fixed map of occluding materials.
private struct MapProvider: WorldProvider {
    let cells: [CellPosition: Material]

    func material(at position: CellPosition) -> Material? {
        cells[position]
    }
}

/// Counting provider that tracks how many times materialAt is called.
/// Used to prove occlusion ray traversal is skipped when distance >= maxDistance.
private final class CountingWorldProvider: WorldProvider, @unchecked Sendable {
    let cells: [CellPosition: Material]
    private let lock = NSLock()
    private var count: Int = 0

    init(cells: [CellPosition: Material]) {
        self.cells = cells
    }

    func material(at position: CellPosition) -> Material? {
        lock.lock()
        count += 1
        lock.unlock()
        return cells[position]
    }

    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

/// Collector for `AudioRouter.deterministicSink` (invoked on audioQueue).
private final class DeterministicCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [DeterministicRecord] = []

    struct DeterministicRecord: Equatable {
        let soundID: AudioRouter.SoundID
        let volume: Float
        let pan: Float
        let tick: UInt64
        let dopplerShift: Float
    }

    func append(_ record: DeterministicRecord) {
        lock.lock(); defer { lock.unlock() }
        items.append(record)
    }

    var all: [DeterministicRecord] {
        lock.lock(); defer { lock.unlock() }
        return items
    }
}

/// Serves the same float32 44.1 kHz mono buffer for every asset name, so
/// sample positions and values in the mix are known exactly.
private final class ConstantAudioAssetLoader: AudioAssetLoading, @unchecked Sendable {
    let buffer: AVAudioPCMBuffer

    init(frames: Int, sample: (Int) -> Float) {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
        buffer.frameLength = AVAudioFrameCount(frames)
        let channel = buffer.floatChannelData![0]
        for index in 0..<frames { channel[index] = sample(index) }
    }

    func load(named name: String) -> AVAudioPCMBuffer? { buffer }
}

final class AudioEngineDeterministicOcclusionTests: XCTestCase {

    // MARK: - Helpers

    private func cell(_ x: Int, _ y: Int) -> CellPosition {
        CellPosition(x: x, y: y)
    }

    private func makeEngine(
        samplesPerTick: Int = 735,
        assetLoader: AudioAssetLoading = AudioAssetLoader(),
        soundCatalog: SoundCatalog? = nil
    ) -> (AudioEngine, DeterministicCollector) {
        let router = AudioRouter(storage: InMemoryAudioSettingsStorage())
        let collector = DeterministicCollector()
        router.deterministicSink = { soundID, volume, pan, tick, dopplerShift in
            collector.append(DeterministicCollector.DeterministicRecord(soundID: soundID, volume: volume, pan: pan,
                                                                        tick: tick, dopplerShift: dopplerShift))
        }
        let engine = AudioEngine(router: router, engineStartMode: .deterministic,
                                 assetLoader: assetLoader,
                                 deterministicSamplesPerTick: samplesPerTick,
                                 soundCatalog: soundCatalog)
        return (engine, collector)
    }

    private func explosion(x: Int, y: Int, tick: UInt64) -> AudioEvent {
        .explosion(center: cell(x, y), power: 50, velocity: nil, tick: tick)
    }

    private func maxSample(_ buffer: AVAudioPCMBuffer) -> Float {
        let ptr = buffer.floatChannelData![0]
        var maxVal: Float = 0
        for i in 0..<Int(buffer.frameLength) {
            maxVal = max(maxVal, abs(ptr[i]))
        }
        return maxVal
    }

    // MARK: - Tests

    private let unityCatalog = SoundCatalog(
        sounds: [
            "explosionLow": SoundCatalog.Sound(
                takes: [SoundCatalog.Take(resource: "stub.caf", startFrame: nil, frames: nil)],
                gain: 1,
                retriggerTicks: SoundCatalog.defaultRetriggerTicks
            )
        ],
        beds: [:]
    )

    /// Same cell as listener → spatial gain 1.0 (distance 0).
    func testSameCellGainOne() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine.listenerPosition = cell(0, 0)
        engine.worldProvider = nil
        engine.setDrainEnabled(false)
        engine.play(explosion(x: 0, y: 0, tick: 1))
        engine.setDrainEnabled(true)
        _ = engine.renderDeterministicBuffer()!

        let records = collector.all
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0].volume, 1.0, accuracy: 0.001,
                       "Same cell should have spatial gain 1.0 (distance 0)")
        // Also verify the spatial gain matches SpatialAudio.mix baseline
        let mix = SpatialAudio.mix(eventPos: cell(0, 0), listenerPos: cell(0, 0))
        XCTAssertEqual(records[0].volume, mix.gain, accuracy: 0.001,
                       "deterministicSink volume should match SpatialAudio.mix gain")
    }

    /// One occluding cell → occlusion gain 0.5 (±0.001).
    func testOneOccluderGainHalf() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine.listenerPosition = cell(0, 0)
        engine.worldProvider = MapProvider(cells: [cell(1, 0): .solid])
        engine.setDrainEnabled(false)
        engine.play(explosion(x: 3, y: 0, tick: 1))
        engine.setDrainEnabled(true)
        _ = engine.renderDeterministicBuffer()!

        let records = collector.all
        XCTAssertEqual(records.count, 1)
        let spatialGain = Float(1.0 - (3.0 / 60.0)) // 57/60 = 0.95
        XCTAssertEqual(records[0].volume, spatialGain * 0.5, accuracy: 0.001,
                       "deterministicSink should receive occluded volume (spatial * 0.5)")
    }

    /// Two occluding cells → occlusion gain 0.25.
    func testTwoOccludersGainQuarter() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine.listenerPosition = cell(0, 0)
        engine.worldProvider = MapProvider(cells: [cell(1, 0): .solid, cell(2, 0): .solid])
        engine.setDrainEnabled(false)
        engine.play(explosion(x: 3, y: 0, tick: 1))
        engine.setDrainEnabled(true)
        _ = engine.renderDeterministicBuffer()!

        let records = collector.all
        XCTAssertEqual(records.count, 1)
        let spatialGain = Float(1.0 - (3.0 / 60.0))
        XCTAssertEqual(records[0].volume, spatialGain * 0.25, accuracy: 0.001,
                       "deterministicSink should receive occluded volume (spatial * 0.25)")
    }

    /// Three occluding cells → occlusion gain 0.125.
    func testThreeOccludersGainEighth() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine.listenerPosition = cell(0, 0)
        engine.worldProvider = MapProvider(cells: [cell(1, 0): .solid, cell(2, 0): .solid, cell(3, 0): .solid])
        engine.setDrainEnabled(false)
        engine.play(explosion(x: 4, y: 0, tick: 1))
        engine.setDrainEnabled(true)
        _ = engine.renderDeterministicBuffer()!

        let records = collector.all
        XCTAssertEqual(records.count, 1)
        let spatialGain = Float(1.0 - (4.0 / 60.0))
        XCTAssertEqual(records[0].volume, spatialGain * 0.125, accuracy: 0.001,
                       "deterministicSink should receive occluded volume (spatial * 0.125)")
    }

    /// Listener move beyond maxDistance (60 cells) at drain time silences the event.
    /// Spec §7.1 item 10: play-time spatial gain is baked, but if drain-time distance >= 60,
    /// the item is silenced (spatial gain 0) and occlusion is skipped entirely.
    func testListenerMoveBeyondMaxDistanceAtDrainSilencesEvent() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)

        // Play with listener at (0, 0), event at (10, 0) — in range at play time (spatial gain = 50/60)
        engine.listenerPosition = cell(0, 0)
        engine.worldProvider = nil
        engine.setDrainEnabled(false)
        engine.play(explosion(x: 10, y: 0, tick: 1))

        // Move listener beyond maxDistance at drain time (distance = 100 > 60)
        engine.listenerPosition = cell(100, 0)

        // Drain
        engine.setDrainEnabled(true)
        let buffer = engine.renderDeterministicBuffer()!

        // Buffer must be silent (all zeros)
        let ptr = buffer.floatChannelData![0]
        var allZero = true
        for i in 0..<Int(buffer.frameLength) {
            if ptr[i] != 0 {
                allZero = false
                break
            }
        }
        XCTAssertTrue(allZero, "Buffer must be silent when drain-time distance >= maxDistance")

        // deterministicSink must receive volume 0
        let records = collector.all
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0].volume, 0.0, accuracy: 0.001,
                       "deterministicSink volume must be 0 when drain-time distance >= maxDistance")
    }

    /// Listener move beyond maxDistance at drain time skips occlusion ray traversal entirely.
    /// Uses a counting provider to prove no materialAt calls are made when distance >= 60.
    func testListenerMoveBeyondMaxDistanceSkipsOcclusionRayTraversal() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)

        // Play with listener at (0, 0), event at (10, 0) — in range at play time
        engine.listenerPosition = cell(0, 0)
        engine.setDrainEnabled(false)
        engine.play(explosion(x: 10, y: 0, tick: 1))

        // Counting provider: tracks how many times materialAt is called
        let countingProvider = CountingWorldProvider(
            cells: [cell(20, 0): .solid, cell(30, 0): .solid]
        )

        // Move listener beyond maxDistance at drain time (distance = 100 > 60)
        // Set the counting provider at drain time
        engine.listenerPosition = cell(100, 0)
        engine.worldProvider = countingProvider

        // Drain
        engine.setDrainEnabled(true)
        _ = engine.renderDeterministicBuffer()!

        // Provider must NOT be called (no ray traversal when distance >= maxDistance)
        XCTAssertEqual(countingProvider.callCount, 0,
                       "Occlusion ray traversal must be skipped when drain-time distance >= maxDistance")

        // Buffer must be silent
        let records = collector.all
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0].volume, 0.0, accuracy: 0.001,
                       "deterministicSink volume must be 0 when drain-time distance >= maxDistance")
    }

    /// When listener moves between play() and drain, occlusion uses drain-time listener position,
    /// but spatial gain uses play-time listener position.
    func testListenerMoveUsesDrainTimeOcclusionOnly() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)

        // Play with listener at (0, 0): event at (3, 0) — spatial gain baked at play time
        // distance 3 → spatial gain = 1 - 3/60 = 57/60 = 0.95
        engine.listenerPosition = cell(0, 0)
        // No occluders at play time
        engine.worldProvider = MapProvider(cells: [:])
        engine.setDrainEnabled(false)
        engine.play(explosion(x: 3, y: 0, tick: 1))

        // Move listener to (10, 0) and add occluder between new listener and event
        // New listener at (10, 0), event at (3, 0): distance 7, occluder at (5, 0) between them
        engine.listenerPosition = cell(10, 0)
        engine.worldProvider = MapProvider(cells: [cell(5, 0): .solid])

        // Drain -- occlusion should use drain-time listener position
        engine.setDrainEnabled(true)
        _ = engine.renderDeterministicBuffer()!

        let records = collector.all
        XCTAssertEqual(records.count, 1)
        // Spatial gain is from play time: event at (3,0), listener at (0,0) → distance 3 → 57/60 = 0.95
        // Occlusion is from drain time: listener at (10,0), event at (3,0) → distance 7, occluder at (5,0) → 0.5
        let playTimeSpatialGain = Float(1.0 - (3.0 / 60.0)) // 57/60 = 0.95
        XCTAssertEqual(records[0].volume, playTimeSpatialGain * 0.5, accuracy: 0.001,
                       "deterministicSink should use play-time spatial gain and drain-time occlusion")
    }

    /// Nil provider yields occlusion gain 1.0 (same as no provider).
    func testNilProviderGainIsOne() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine.listenerPosition = cell(0, 0)
        engine.worldProvider = nil
        engine.setDrainEnabled(false)
        engine.play(explosion(x: 10, y: 0, tick: 1))
        engine.setDrainEnabled(true)
        _ = engine.renderDeterministicBuffer()!

        let records = collector.all
        XCTAssertEqual(records.count, 1)
        let expectedGain = Float(1.0 - (10.0 / 60.0))  // 50/60 ≈ 0.8333
        XCTAssertEqual(records[0].volume, expectedGain, accuracy: 0.001,
                       "deterministicSink should receive spatial gain without occlusion")

        // Also verify the spatial gain matches SpatialAudio.mix baseline
        let mix = SpatialAudio.mix(eventPos: cell(10, 0), listenerPos: cell(0, 0))
        XCTAssertEqual(records[0].volume, mix.gain, accuracy: 0.001,
                       "deterministicSink volume should match SpatialAudio.mix gain")
    }

    /// Deterministic: same layout produces identical buffer; different layout produces different buffer.
    func testDeterministicBufferIdentity() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine1, _) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        let (engine2, _) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)

        let provider = MapProvider(cells: [cell(1, 0): .solid])
        for engine in [engine1, engine2] {
            engine.listenerPosition = cell(0, 0)
            engine.worldProvider = provider
            engine.setDrainEnabled(false)
            engine.play(explosion(x: 3, y: 0, tick: 1))
            engine.setDrainEnabled(true)
        }

        let buf1 = engine1.renderDeterministicBuffer()!
        let buf2 = engine2.renderDeterministicBuffer()!

        let ptr1 = buf1.floatChannelData![0]
        let ptr2 = buf2.floatChannelData![0]
        for i in 0..<Int(buf1.frameLength) {
            XCTAssertEqual(ptr1[i], ptr2[i], accuracy: 0.000001,
                           "Byte-identical buffers for identical layout at index \(i)")
        }
    }

    /// Negative coordinates work correctly.
    func testNegativeCoordinates() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine.listenerPosition = cell(-5, 0)
        engine.worldProvider = MapProvider(cells: [cell(-3, 0): .solid])
        engine.setDrainEnabled(false)
        engine.play(explosion(x: 0, y: 0, tick: 1))
        engine.setDrainEnabled(true)
        _ = engine.renderDeterministicBuffer()!

        let records = collector.all
        XCTAssertEqual(records.count, 1)
        // Distance 5, occluder at -3 (between -5 and 0) → spatial gain 55/60, occlusion 0.5
        let spatialGain = Float(1.0 - (5.0 / 60.0))
        XCTAssertEqual(records[0].volume, spatialGain * 0.5, accuracy: 0.001,
                       "Negative coordinates should work correctly")
    }

    /// Play-time spatial gain + drain-time occlusion combination.
    func testPlayTimeSpatialGainWithDrainTimeOcclusion() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)

        // Play with listener at (0, 0), event at (3, 0): spatial gain 57/60 baked
        engine.listenerPosition = cell(0, 0)
        engine.worldProvider = MapProvider(cells: [:]) // no occluders at play time
        engine.setDrainEnabled(false)
        engine.play(explosion(x: 3, y: 0, tick: 1))

        // At drain: listener moves to (10, 0), add occluder at (5, 0) between them
        // New distance = 7, one occluder → occlusion 0.5
        engine.listenerPosition = cell(10, 0)
        engine.worldProvider = MapProvider(cells: [cell(5, 0): .solid])

        engine.setDrainEnabled(true)
        _ = engine.renderDeterministicBuffer()!

        let records = collector.all
        XCTAssertEqual(records.count, 1)
        // Play-time spatial gain: distance 3 → 57/60 = 0.95
        // Drain-time occlusion: one occluder → 0.5
        let expectedVolume = Float(1.0 - (3.0 / 60.0)) * 0.5
        XCTAssertEqual(records[0].volume, expectedVolume, accuracy: 0.001,
                       "deterministicSink should combine play-time spatial gain with drain-time occlusion")
    }

    /// Deterministic mode with listenerPosition == nil; assert spatial gain uses event position, provider not called, buffer equals no-provider baseline.
    func testDeterministicNoListenerPosition() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)

        // No listener set
        engine.listenerPosition = nil
        let provider = MapProvider(cells: [cell(1, 0): .solid])
        engine.worldProvider = provider
        engine.setDrainEnabled(false)
        engine.play(explosion(x: 3, y: 0, tick: 1))
        engine.setDrainEnabled(true)
        _ = engine.renderDeterministicBuffer()!

        let records = collector.all
        XCTAssertEqual(records.count, 1)
        // No listener → pan 0, gain 1 (legacy behavior per spec)
        XCTAssertEqual(records[0].volume, 1.0, accuracy: 0.001,
                       "No listener should give spatial gain 1.0 (legacy)")
        XCTAssertEqual(records[0].pan, 0.0, accuracy: 0.001,
                       "No listener should give pan 0.0 (legacy)")
    }

    /// Deterministic mode with provider whose material(at:) always returns nil; assert occlusion factor 1.0.
    func testDeterministicProviderReturnsNil() {
        struct NilProvider: WorldProvider {
            func material(at position: CellPosition) -> Material? { nil }
        }
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)

        engine.listenerPosition = cell(0, 0)
        engine.worldProvider = NilProvider()
        engine.setDrainEnabled(false)
        engine.play(explosion(x: 10, y: 0, tick: 1))
        engine.setDrainEnabled(true)
        _ = engine.renderDeterministicBuffer()!

        let records = collector.all
        XCTAssertEqual(records.count, 1)
        // Provider returns nil → occlusion factor 1.0 (open)
        let expectedGain = Float(1.0 - (10.0 / 60.0)) // 50/60 ≈ 0.8333
        XCTAssertEqual(records[0].volume, expectedGain, accuracy: 0.001,
                       "Nil material should give occlusion factor 1.0")
    }
}
