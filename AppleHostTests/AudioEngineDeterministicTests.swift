import AVFoundation
import XCTest
@testable import SimulationCore
@testable import Noirpx

/// One `AudioRouter.deterministicSink` call.
private struct DeterministicRecord: Equatable {
    let soundID: AudioRouter.SoundID
    let volume: Float
    let pan: Float
    let tick: UInt64
    let dopplerShift: Float
}

/// Thread-safe collector for `AudioRouter.deterministicSink` (invoked on audioQueue).
private final class DeterministicCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [DeterministicRecord] = []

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

final class AudioEngineDeterministicTests: XCTestCase {

    // MARK: - Helpers

    private func makeEngine(
        samplesPerTick: Int = 735,
        assetLoader: AudioAssetLoading = AudioAssetLoader(),
        soundCatalog: SoundCatalog? = nil
    ) -> (AudioEngine, DeterministicCollector) {
        let router = AudioRouter(storage: InMemoryAudioSettingsStorage())
        let collector = DeterministicCollector()
        router.deterministicSink = { soundID, volume, pan, tick, dopplerShift in
            collector.append(DeterministicRecord(soundID: soundID, volume: volume, pan: pan,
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

    /// 1000 events (explosions, spell casts, creature vocals, material
    /// contacts) over ticks 500..<750, built from index arithmetic only.
    private func mixedSequence() -> [AudioEvent] {
        let spellIds = ["spark", "fireball", "frost", "acid"]
        let kinds = Creature.Kind.allCases
        let materials = Material.allCases
        return (0..<1000).map { index in
            let tick = UInt64(500 + index / 4)
            let position = CellPosition(x: (index * 37) % 640 - 320, y: (index * 13) % 320 - 160)
            switch index % 5 {
            case 0:
                return .explosion(center: position, power: [50, 150, 400][index % 3], velocity: nil, tick: tick)
            case 1:
                return .spellCast(origin: position, spellId: spellIds[index % spellIds.count], velocity: nil, tick: tick)
            case 2:
                return .creatureHurt(creatureId: UInt64(index), position: position, damage: 3, velocity: nil,
                                     kind: kinds[index % kinds.count], tick: tick)
            case 3:
                return .creatureDeath(creatureId: UInt64(index), position: position, velocity: nil,
                                      kind: kinds[index % kinds.count], tick: tick)
            default:
                return .materialContact(material: materials[index % materials.count],
                                        secondaryMaterial: materials[(index / 5) % materials.count],
                                        position: position, intensity: UInt8(64 + index % 192), tick: tick)
            }
        }
    }

    private func render(_ events: [AudioEvent], drainAfterEach: Bool) -> (AVAudioPCMBuffer, [DeterministicRecord]) {
        let (engine, collector) = makeEngine()
        if drainAfterEach {
            for event in events {
                engine.play(event)
                engine.drainPendingForTesting()
            }
        } else {
            engine.setDrainEnabled(false)
            for event in events { engine.play(event) }
            engine.setDrainEnabled(true)
        }
        let buffer = engine.renderDeterministicBuffer()!
        XCTAssertFalse(engine.isEngineRunningForTesting)
        return (buffer, collector.all)
    }

    private func bytesEqual(_ lhs: AVAudioPCMBuffer, _ rhs: AVAudioPCMBuffer) -> Bool {
        guard lhs.frameLength == rhs.frameLength else { return false }
        return memcmp(lhs.floatChannelData![0], rhs.floatChannelData![0],
                      Int(lhs.frameLength) * MemoryLayout<Float>.size) == 0
    }

    private func samples(_ buffer: AVAudioPCMBuffer) -> [Float] {
        Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    // MARK: - Mode contract

    func testDeterministicModeConstructsPlaysAndRendersWithoutRunningTheEngine() {
        let (engine, collector) = makeEngine()
        XCTAssertFalse(engine.isEngineRunningForTesting)
        engine.play(.explosion(center: CellPosition(x: 0, y: 0), power: 50, velocity: nil, tick: 7))
        XCTAssertFalse(engine.isEngineRunningForTesting)
        let buffer = engine.renderDeterministicBuffer()
        XCTAssertFalse(engine.isEngineRunningForTesting)

        XCTAssertNotNil(buffer)
        XCTAssertEqual(buffer?.format.commonFormat, .pcmFormatFloat32)
        XCTAssertEqual(buffer?.format.sampleRate, 44100)
        XCTAssertEqual(buffer?.format.channelCount, 1)
        XCTAssertGreaterThan(buffer?.frameLength ?? 0, 0, "the explosion asset is mixed")
        XCTAssertEqual(collector.all.map(\.tick), [7])
        XCTAssertEqual(collector.all.map(\.dopplerShift), [1.0], "Doppler shift is the neutral multiplier")
    }

    func testRenderWithNothingMixedReturnsZeroLengthBuffer() {
        let (engine, _) = makeEngine()
        XCTAssertEqual(engine.renderDeterministicBuffer()?.frameLength, 0)
    }

    func testRenderReturnsNilOutsideDeterministicMode() {
        for mode in [AudioEngine.EngineStartMode.skipped, .disabled] {
            let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: mode)
            engine.play(.explosion(center: CellPosition(x: 0, y: 0), power: 50, velocity: nil, tick: 1))
            XCTAssertNil(engine.renderDeterministicBuffer(), "\(mode) renders no deterministic buffer")
        }
    }

    // MARK: - Byte identity

    func testSameThousandEventSequenceIsByteIdenticalAcrossEngines() {
        let events = mixedSequence()
        XCTAssertEqual(events.count, 1000)
        XCTAssertGreaterThanOrEqual(Set(events.map(\.tick)).count, 200)

        let (first, firstTrace) = render(events, drainAfterEach: false)
        let (second, secondTrace) = render(events, drainAfterEach: false)

        XCTAssertGreaterThan(first.frameLength, 0)
        XCTAssertEqual(first.frameLength, second.frameLength)
        XCTAssertTrue(bytesEqual(first, second), "identical sequences must render byte-identical buffers")
        XCTAssertEqual(firstTrace, secondTrace)
        let mixedKinds = Set(firstTrace.map(\.soundID))
        for kind: AudioRouter.SoundID in [.explosionLow, .explosionMedium, .explosionHigh, .spellCast,
                                          .creatureHurt, .creatureDeath, .materialContact] {
            XCTAssertTrue(mixedKinds.contains(kind), "\(kind) is mixed")
        }
        XCTAssertTrue(samples(first).contains { $0 != 0 }, "the mix is not silent")
    }

    func testDrainBatchSizeDoesNotChangeTheBuffer() {
        let events = mixedSequence()

        let (perEvent, perEventTrace) = render(events, drainAfterEach: true)
        let (oneBatch, oneBatchTrace) = render(events, drainAfterEach: false)

        XCTAssertTrue(bytesEqual(perEvent, oneBatch), "drain batching must not change the buffer")
        XCTAssertEqual(perEventTrace, oneBatchTrace)
    }

    func testMovingOneEventToAnotherTickChangesTheBuffer() {
        let events = mixedSequence()
        var moved = events
        moved[500] = .explosion(center: CellPosition(x: 2000, y: 2000), power: 400, velocity: nil, tick: 640)
        var original = events
        original[500] = .explosion(center: CellPosition(x: 2000, y: 2000), power: 400, velocity: nil, tick: 625)

        let (originalBuffer, _) = render(original, drainAfterEach: false)
        let (movedBuffer, _) = render(moved, drainAfterEach: false)

        XCTAssertFalse(bytesEqual(originalBuffer, movedBuffer), "moving one event must change the buffer")
    }

    // MARK: - Offsets

    /// A silent anchor (intensity 0) at `t0` fixes `firstTick`; one explosion
    /// at `t0 + 10` then starts at `10 * samplesPerTick`.
    private func assertSingleEventOffset(samplesPerTick: Int, expectedStart: Int,
                                         file: StaticString = #filePath, line: UInt = #line) {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(samplesPerTick: samplesPerTick, assetLoader: loader,
                                             soundCatalog: unityCatalog)
        let t0: UInt64 = 1000
        engine.play(.materialContact(material: .solid, secondaryMaterial: nil, position: CellPosition(x: 0, y: 0),
                                     intensity: 0, tick: t0))
        engine.play(.explosion(center: CellPosition(x: 500, y: 500), power: 50, velocity: nil, tick: t0 + 10))

        let mixed = samples(engine.renderDeterministicBuffer()!)
        let volume = collector.all.last!.volume

        XCTAssertEqual(mixed.count, expectedStart + 64, file: file, line: line)
        XCTAssertTrue(mixed[0..<expectedStart].allSatisfy { $0 == 0 }, "frames before the offset are 0.0", file: file, line: line)
        XCTAssertGreaterThan(volume, 0, file: file, line: line)
        XCTAssertTrue(mixed[expectedStart...].allSatisfy { $0 == 0.5 * volume }, "the event starts at frame \(expectedStart)",
                      file: file, line: line)
    }

    func testEventTenTicksAfterFirstStartsAtTenTimesDefaultSamplesPerTick() {
        assertSingleEventOffset(samplesPerTick: 735, expectedStart: 10 * 735)
    }

    func testEventTenTicksAfterFirstStartsAtFrame8000WithEightHundredSamplesPerTick() {
        assertSingleEventOffset(samplesPerTick: 800, expectedStart: 8000)
    }

    func testBufferGrowthKeepsEarlierSamplesAndMixesTheLateEventInFull() {
        let frames = 1000
        let loader = ConstantAudioAssetLoader(frames: frames) { Float($0 + 1) / Float(frames) }
        let (engine, collector) = makeEngine(assetLoader: loader, soundCatalog: unityCatalog)
        engine.play(.explosion(center: CellPosition(x: 0, y: 0), power: 50, velocity: nil, tick: 3))
        let before = samples(engine.renderDeterministicBuffer()!)

        // Offset 100 * 735 = 73500 frames, past the initial 44100-frame capacity.
        engine.play(.explosion(center: CellPosition(x: 0, y: 0), power: 50, velocity: nil, tick: 103))
        let after = samples(engine.renderDeterministicBuffer()!)
        let volume = collector.all.last!.volume

        XCTAssertEqual(before.count, frames)
        XCTAssertEqual(after.count, 73_500 + frames)
        XCTAssertEqual(Array(after[0..<frames]), before, "growth keeps the earlier samples")
        XCTAssertTrue(after[frames..<73_500].allSatisfy { $0 == 0 }, "the grown region is zero")
        let expectedTail = (0..<frames).map { Float($0 + 1) / Float(frames) * volume }
        XCTAssertEqual(Array(after[73_500...]), expectedTail, "the late event is fully present")
    }

    // MARK: - Cooldown, ambient, pending cap

    func testTwoIdenticalSoundsInsideCooldownMixOnce() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.25 }
        let position = CellPosition(x: 10, y: 10)
        let (twice, twiceTrace) = makeEngine(assetLoader: loader)
        twice.play(.explosion(center: position, power: 50, velocity: nil, tick: 20))
        twice.play(.explosion(center: position, power: 50, velocity: nil, tick: 21))
        let (once, _) = makeEngine(assetLoader: loader)
        once.play(.explosion(center: position, power: 50, velocity: nil, tick: 20))

        XCTAssertTrue(bytesEqual(twice.renderDeterministicBuffer()!, once.renderDeterministicBuffer()!))
        XCTAssertEqual(twiceTrace.all.count, 1, "the suppressed event is not traced")
    }

    func testAmbientEventsAreTracedButNotMixed() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, collector) = makeEngine(assetLoader: loader)
        engine.play(.ambientBed(biome: "surface", tick: 4))
        engine.play(.ambientStop(tick: 5))

        XCTAssertEqual(engine.renderDeterministicBuffer()?.frameLength, 0)
        XCTAssertEqual(collector.all.map(\.soundID), [.ambientBed, .ambientStop])
        XCTAssertEqual(collector.all.map(\.tick), [4, 5])
    }

    func testPendingCapIsNotAppliedInDeterministicMode() {
        let loader = ConstantAudioAssetLoader(frames: 64) { _ in 0.5 }
        let (engine, _) = makeEngine(assetLoader: loader)
        engine.setDrainEnabled(false)
        let count = AudioEngine.pendingCap + 50
        for index in 0..<count {
            engine.play(.materialContact(material: .solid, secondaryMaterial: nil,
                                         position: CellPosition(x: index * 16, y: 0), intensity: 255, tick: 1))
        }
        XCTAssertEqual(engine.pendingCount, count, "no overflow drop in .deterministic")
        engine.setDrainEnabled(true)
    }
}
