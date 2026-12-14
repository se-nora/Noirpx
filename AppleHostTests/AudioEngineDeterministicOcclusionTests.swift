import AVFoundation
import XCTest
@testable import SimulationCore
@testable import Noirpx

/// Mock provider backed by a fixed map of occluding materials. Counts calls to `material(at:)`.
private final class CountingMapProvider: WorldProvider {
    let cells: [CellPosition: Material]
    var callCount = 0

    init(cells: [CellPosition: Material]) {
        self.cells = cells
    }

    func material(at position: CellPosition) -> Material? {
        callCount += 1
        return cells[position]
    }
}

/// Mock provider that always returns nil (open). Counts calls.
private final class NilMapProvider: WorldProvider {
    var callCount = 0
    func material(at position: CellPosition) -> Material? {
        callCount += 1
        return nil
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

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return items.count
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

    /// Gain 1, so a mixed sample is the stub's sample times the event volume.
    private var unityCatalog: SoundCatalog {
        let take = SoundCatalog.Take(resource: "stub.caf", startFrame: nil, frames: nil)
        let sound = SoundCatalog.Sound(takes: [take], gain: 1, retriggerTicks: SoundCatalog.defaultRetriggerTicks)
        return SoundCatalog(sounds: ["explosionLow": sound, "materialContact": sound], beds: [:])
    }

    private func explosion(x: Int, y: Int, tick: UInt64, power: Int = 50) -> AudioEvent {
        .explosion(center: cell(x, y), power: power, velocity: nil, tick: tick)
    }

    private func render(_ events: [AudioEvent]) -> AVAudioPCMBuffer {
        let (engine, _) = makeEngine()
        engine.setDrainEnabled(false)
        for event in events { engine.play(event) }
        engine.setDrainEnabled(true)
        return engine.renderDeterministicBuffer()!
    }

    private func bytesEqual(_ lhs: AVAudioPCMBuffer, _ rhs: AVAudioPCMBuffer) -> Bool {
        guard lhs.frameLength == rhs.frameLength else { return false }
        return memcmp(lhs.floatChannelData![0], rhs.floatChannelData![0],
                      Int(lhs.frameLength) * MemoryLayout<Float>.size) == 0
    }

    private func maxSample(_ buffer: AVAudioPCMBuffer) -> Float {
        let ptr = buffer.floatChannelData![0]
        var maxVal: Float = 0
        for i in 0..<Int(buffer.frameLength) {
            let v = abs(ptr[i])
            if v > maxVal { maxVal = v }
        }
        return maxVal
    }

    // MARK: - Tests

    /// With no world provider, occlusion gain is 1.0 and the buffer amplitude is unchanged.
    func testNilProviderGainIsOne() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine.listenerPosition = cell(0, 0)
        engine.worldProvider = nil

        // Event at (10, 0) with listener at (0, 0): distance 10, maxDistance 60 → spatial gain = 50/60 ≈ 0.8333
        // No occlusion → final gain = 0.8333
        engine.play(explosion(x: 10, y: 0, tick: 1))
        let buffer = engine.renderDeterministicBuffer()!

        // Buffer should be byte-identical to a baseline without any provider
        let (engineBaseline, _) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engineBaseline.listenerPosition = cell(0, 0)
        engineBaseline.worldProvider = nil
        engineBaseline.play(explosion(x: 10, y: 0, tick: 1))
        let baselineBuffer = engineBaseline.renderDeterministicBuffer()!
        XCTAssertTrue(bytesEqual(buffer, baselineBuffer), "Nil provider must produce byte-identical buffer to no-provider baseline")

        // deterministicSink should receive the spatial gain (no occlusion multiplier)
        XCTAssertEqual(collector.all.count, 1, "Exactly one deterministicSink call expected")
        let expectedGain = (1.0 - (10.0 / 60.0))  // 50/60 ≈ 0.8333
        XCTAssertEqual(collector.all[0].volume, expectedGain, accuracy: 0.001,
                       "deterministicSink should receive spatial gain without occlusion")
    }

    /// Provider installed AFTER play() must attenuate the drained buffer.
    /// This is the key drain-time behavior: occlusion is evaluated at drain,
    /// not play time.
    func testProviderInstalledAfterPlayAttenuatesDrain() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine.listenerPosition = cell(0, 0)
        engine.worldProvider = nil // no provider at play time

        // Event at (3, 0): spatial gain = 1 - 3/60 = 0.95
        engine.setDrainEnabled(false)
        engine.play(explosion(x: 3, y: 0, tick: 1))

        // Install provider AFTER play() — one occluder at (1, 0) between listener (0,0) and event (3,0)
        engine.worldProvider = CountingMapProvider(cells: [cell(1, 0): .solid])

        // Drain — occlusion applied at drain time with drain-time provider
        engine.setDrainEnabled(true)
        _ = engine.renderDeterministicBuffer()!

        // Buffer should be attenuated vs the no-occlusion baseline
        let spatialGain = (1.0 - (3.0 / 60.0))  // 0.95
        let expectedVolume = spatialGain * 0.5
        XCTAssertEqual(collector.all[0].volume, expectedVolume, accuracy: 0.001,
                       "Drain-time occlusion: spatial gain 0.95 × occlusion 0.5 = \(expectedVolume)")
    }

    /// Drain-time listener position drives occlusion (listener moves between play and drain).
    func testListenerMoveUsesDrainTimeOcclusion() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)

        // Play with listener at (0, 0): event at (3, 0), occluder at (1, 0) would give 0.5 occlusion
        engine.listenerPosition = cell(0, 0)
        engine.worldProvider = CountingMapProvider(cells: [cell(1, 0): .solid])
        engine.setDrainEnabled(false)
        engine.play(explosion(x: 3, y: 0, tick: 1))

        // Move listener to (10, 0) before drain: event at (3, 0), occluder at (5, 0) between them
        engine.listenerPosition = cell(10, 0)
        engine.worldProvider = CountingMapProvider(cells: [cell(5, 0): .solid])

        // Drain — occlusion uses drain-time listener position (10, 0)
        engine.setDrainEnabled(true)
        _ = engine.renderDeterministicBuffer()!

        XCTAssertEqual(collector.all.count, 1)
        let spatialGain = (1.0 - (7.0 / 60.0))  // distance 7 at drain time: listener (10,0), event (3,0)
        XCTAssertEqual(collector.all[0].volume, spatialGain * 0.5, accuracy: 0.001,
                       "Drain-time listener position: spatial 0.8833 × occlusion 0.5")
    }

    /// Nil provider at drain preserves spatial-only gain (no occlusion).
    func testNilProviderAtDrainSpatialOnly() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine.listenerPosition = cell(0, 0)
        engine.worldProvider = nil

        // Event at (10, 0): spatial gain = 50/60 ≈ 0.8333, no occlusion
        engine.play(explosion(x: 10, y: 0, tick: 1))
        _ = engine.renderDeterministicBuffer()!

        XCTAssertEqual(collector.all.count, 1)
        let expectedGain = (1.0 - (10.0 / 60.0))
        XCTAssertEqual(collector.all[0].volume, expectedGain, accuracy: 0.001,
                       "Nil provider at drain: spatial-only gain 0.8333")
    }

    /// Provider call count remains zero for out-of-range items (drain-time cutoff at 60 cells).
    func testProviderCallCountZeroForOutOfRange() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine.listenerPosition = cell(0, 0)
        let provider = CountingMapProvider(cells: [cell(1, 0): .solid, cell(2, 0): .solid, cell(3, 0): .solid])
        engine.worldProvider = provider

        // Event at (100, 0): distance 100 >= maxDistance 60 → out of range at drain time
        engine.play(explosion(x: 100, y: 0, tick: 1))
        _ = engine.renderDeterministicBuffer()!

        // Volume should be 0 (out of range)
        XCTAssertEqual(collector.all.count, 1)
        XCTAssertEqual(collector.all[0].volume, 0.0, accuracy: 0.0001,
                       "Out-of-range item at drain time: volume 0")

        // Provider should not have been called (drain-time cutoff before occlusion lookup)
        XCTAssertEqual(provider.callCount, 0,
                       "Provider call count should be zero for out-of-range items at drain time")
    }

    /// Bit-identical output for identical layouts under drain-time occlusion.
    func testBitIdenticalSameLayout() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let events = [
            explosion(x: 5, y: 0, tick: 10),
            explosion(x: 8, y: 3, tick: 20),
            explosion(x: -2, y: -5, tick: 30),
        ]
        let provider = MapProvider(cells: [
            cell(1, 0): .solid,
            cell(2, 0): .solid,
            cell(3, 0): .solid,
            cell(5, 1): .solid,
            cell(-1, -2): .solid,
        ])

        // First render
        let (engine1, _) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine1.listenerPosition = cell(0, 0)
        engine1.worldProvider = provider
        engine1.setDrainEnabled(false)
        for event in events { engine1.play(event) }
        engine1.setDrainEnabled(true)
        let buffer1 = engine1.renderDeterministicBuffer()!

        // Second render with identical setup
        let (engine2, _) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine2.listenerPosition = cell(0, 0)
        engine2.worldProvider = provider
        engine2.setDrainEnabled(false)
        for event in events { engine2.play(event) }
        engine2.setDrainEnabled(true)
        let buffer2 = engine2.renderDeterministicBuffer()!

        XCTAssertTrue(bytesEqual(buffer1, buffer2), "Identical occluder layout must produce byte-identical buffers")
    }

    /// Different occluder layout → buffer is NOT byte-identical.
    func testDifferentLayoutDifferentBuffer() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let events = [explosion(x: 5, y: 0, tick: 10)]

        // Layout A: one occluder at (2, 0) → gain 0.5
        let (engineA, _) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engineA.listenerPosition = cell(0, 0)
        engineA.worldProvider = MapProvider(cells: [cell(2, 0): .solid])
        engineA.setDrainEnabled(false)
        for event in events { engineA.play(event) }
        engineA.setDrainEnabled(true)
        let bufferA = engineA.renderDeterministicBuffer()!

        // Layout B: two occluders at (2, 0) and (3, 0) → gain 0.25
        let (engineB, _) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engineB.listenerPosition = cell(0, 0)
        engineB.worldProvider = MapProvider(cells: [cell(2, 0): .solid, cell(3, 0): .solid])
        engineB.setDrainEnabled(false)
        for event in events { engineB.play(event) }
        engineB.setDrainEnabled(true)
        let bufferB = engineB.renderDeterministicBuffer()!

        XCTAssertFalse(bytesEqual(bufferA, bufferB), "Different occluder layout must produce different buffers")
    }

    /// deterministicSink receives the occluded volume (not pre-occlusion) for 1/2/3 occluders at drain time.
    func testDeterministicSinkReceivesOccludedVolumeAtDrain() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }

        // One occluder at (1, 0) → occlusion gain 0.5
        var (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine.listenerPosition = cell(0, 0)
        engine.worldProvider = MapProvider(cells: [cell(1, 0): .solid])
        engine.play(explosion(x: 3, y: 0, tick: 1))
        _ = engine.renderDeterministicBuffer()!
        XCTAssertEqual(collector.all.count, 1)
        let spatialGain3 = (1.0 - (3.0 / 60.0))  // 0.95
        XCTAssertEqual(collector.all[0].volume, spatialGain3 * 0.5, accuracy: 0.001,
                       "deterministicSink should receive occluded volume (spatial * 0.5)")

        // Two occluders at (1, 0), (2, 0) → occlusion gain 0.25
        (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine.listenerPosition = cell(0, 0)
        engine.worldProvider = MapProvider(cells: [cell(1, 0): .solid, cell(2, 0): .solid])
        engine.play(explosion(x: 4, y: 0, tick: 1))
        _ = engine.renderDeterministicBuffer()!
        XCTAssertEqual(collector.all.count, 1)
        let spatialGain4 = (1.0 - (4.0 / 60.0))  // 0.9333
        XCTAssertEqual(collector.all[0].volume, spatialGain4 * 0.25, accuracy: 0.001,
                       "deterministicSink should receive occluded volume (spatial * 0.25)")

        // Three occluders at (1, 0), (2, 0), (3, 0) → occlusion gain 0.125
        (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine.listenerPosition = cell(0, 0)
        engine.worldProvider = MapProvider(cells: [cell(1, 0): .solid, cell(2, 0): .solid, cell(3, 0): .solid])
        engine.play(explosion(x: 5, y: 0, tick: 1))
        _ = engine.renderDeterministicBuffer()!
        XCTAssertEqual(collector.all.count, 1)
        let spatialGain5 = (1.0 - (5.0 / 60.0))  // 0.9167
        XCTAssertEqual(collector.all[0].volume, spatialGain5 * 0.125, accuracy: 0.001,
                       "deterministicSink should receive occluded volume (spatial * 0.125)")
    }

    /// Same-cell event and listener → occlusion gain 1.0 (end cells excluded).
    func testSameCellGainOne() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine.listenerPosition = cell(10, 10)

        // Event and listener at same cell, even with solid at that cell (excluded)
        engine.worldProvider = MapProvider(cells: [cell(10, 10): .solid])
        engine.play(explosion(x: 10, y: 10, tick: 1))
        let bufferWithOccluderAtSameCell = engine.renderDeterministicBuffer()!

        let (engine2, _) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine2.listenerPosition = cell(10, 10)
        engine2.worldProvider = nil
        engine2.play(explosion(x: 10, y: 10, tick: 1))
        let bufferWithoutOccluder = engine2.renderDeterministicBuffer()!

        XCTAssertTrue(bytesEqual(bufferWithOccluderAtSameCell, bufferWithoutOccluder),
                      "Same-cell event/listener should have occlusion gain 1.0")
    }

    /// Negative coordinates → correct DDA steps, occlusion works identically.
    func testNegativeCoordinates() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, _) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine.listenerPosition = cell(-4, -2)

        // Occluders at (-3, -1), (0, 0), (2, 1) between listener (-4,-2) and event (3,1)
        engine.worldProvider = MapProvider(cells: [
            cell(-3, -1): .solid,
            cell(0, 0): .solid,
            cell(2, 1): .solid
        ])
        engine.play(explosion(x: 3, y: 1, tick: 1))
        let bufferWithOccluders = engine.renderDeterministicBuffer()!

        let (engine2, _) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine2.listenerPosition = cell(-4, -2)
        engine2.worldProvider = nil
        engine2.play(explosion(x: 3, y: 1, tick: 1))
        let bufferWithoutOccluders = engine2.renderDeterministicBuffer()!

        let ratio = maxSample(bufferWithOccluders) / maxSample(bufferWithoutOccluders)
        XCTAssertEqual(ratio, 0.125, accuracy: 0.001, "Negative coordinates: three occluders → 1/8")
    }
}

/// Mock provider backed by a fixed map of occluding materials.
private struct MapProvider: WorldProvider {
    let cells: [CellPosition: Material]

    func material(at position: CellPosition) -> Material? {
        cells[position]
    }
}
