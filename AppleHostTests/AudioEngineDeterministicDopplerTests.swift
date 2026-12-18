import AVFoundation
import XCTest
@testable import SimulationCore
@testable import Noirpx

/// Collector for `AudioRouter.deterministicSink` (invoked on audioQueue).
private final class DopplerCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Record] = []

    struct Record: Equatable {
        let soundID: AudioRouter.SoundID
        let volume: Float
        let pan: Float
        let tick: UInt64
        let dopplerShift: Float
    }

    func append(_ record: Record) {
        lock.lock(); defer { lock.unlock() }
        items.append(record)
    }

    var all: [Record] {
        lock.lock(); defer { lock.unlock() }
        return items
    }
}

/// Serves the same float32 44.1 kHz mono buffer for every asset name, so
/// sample positions and values in the mix are known exactly.
private final class DopplerRampLoader: AudioAssetLoading, @unchecked Sendable {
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

/// Mock provider backed by a fixed map of occluding materials.
private struct DopplerMapProvider: WorldProvider {
    let cells: [CellPosition: Material]

    func material(at position: CellPosition) -> Material? {
        cells[position]
    }
}

final class AudioEngineDeterministicDopplerTests: XCTestCase {

    // MARK: - Helpers

    private static let takeFrames = 1000

    private let listener = CellPosition(x: 10, y: 10)

    /// The take every sound plays: a ramp with sample(i) = (i + 1) / 1000.
    private lazy var loader = DopplerRampLoader(frames: Self.takeFrames) {
        Float($0 + 1) / Float(Self.takeFrames)
    }

    private func cell(_ x: Int, _ y: Int) -> CellPosition {
        CellPosition(x: x, y: y)
    }

    private func makeEngine(
        samplesPerTick: Int = 735,
        listenerPosition: CellPosition? = CellPosition(x: 10, y: 10),
        listenerVelocity: CellVelocity = .zero
    ) -> (AudioEngine, DopplerCollector) {
        let router = AudioRouter(storage: InMemoryAudioSettingsStorage())
        let collector = DopplerCollector()
        router.deterministicSink = { soundID, volume, pan, tick, dopplerShift in
            collector.append(DopplerCollector.Record(soundID: soundID, volume: volume, pan: pan,
                                                     tick: tick, dopplerShift: dopplerShift))
        }
        let engine = AudioEngine(router: router, engineStartMode: .deterministic,
                                 assetLoader: loader,
                                 deterministicSamplesPerTick: samplesPerTick,
                                 soundCatalog: unityCatalog)
        engine.listenerPosition = listenerPosition
        engine.listenerVelocity = listenerVelocity
        return (engine, collector)
    }

    /// Gain 1, so a mixed sample is the take's sample times the event volume.
    private var unityCatalog: SoundCatalog {
        let take = SoundCatalog.Take(resource: "stub.caf", startFrame: nil, frames: nil)
        let sound = SoundCatalog.Sound(takes: [take], gain: 1, retriggerTicks: SoundCatalog.defaultRetriggerTicks)
        return SoundCatalog(sounds: ["explosionLow": sound, "materialContact": sound], beds: [:])
    }

    private func explosion(x: Int, y: Int = 10, tick: UInt64, velocity: CellVelocity? = nil) -> AudioEvent {
        .explosion(center: cell(x, y), power: 50, velocity: velocity, tick: tick)
    }

    private func velocity(_ dx: Int8, _ dy: Int8 = 0) -> CellVelocity {
        CellVelocity(dx: dx, dy: dy)
    }

    private func expectedFrames(_ rate: Float) -> Int {
        max(1, Int((Double(Self.takeFrames) / Double(rate)).rounded(.down)))
    }

    private func samples(_ buffer: AVAudioPCMBuffer) -> [Float] {
        let pointer = buffer.floatChannelData![0]
        return (0..<Int(buffer.frameLength)).map { pointer[$0] }
    }

    private func bytesEqual(_ lhs: AVAudioPCMBuffer, _ rhs: AVAudioPCMBuffer) -> Bool {
        guard lhs.frameLength == rhs.frameLength else { return false }
        return memcmp(lhs.floatChannelData![0], rhs.floatChannelData![0],
                      Int(lhs.frameLength) * MemoryLayout<Float>.size) == 0
    }

    private func resampledTake(rate: Float) -> [Float] {
        samples(AudioRateResampler.resample(loader.buffer, rate: rate)!)
    }

    // MARK: - Reported shift and shifted length

    func testApproachingExplosionReportsShiftOnePointFive() {
        let (engine, collector) = makeEngine()
        // Source at (34, 10) moving left toward the listener at (10, 10): 60 / (60 - 20).
        engine.play(explosion(x: 34, tick: 10, velocity: velocity(-20)))
        let buffer = engine.renderDeterministicBuffer()!

        XCTAssertEqual(collector.all.count, 1)
        XCTAssertEqual(collector.all[0].dopplerShift, 1.5, accuracy: Float(0.001))
        XCTAssertEqual(collector.all[0].pan, 1.0, accuracy: Float(0.001))
        XCTAssertEqual(Int(buffer.frameLength), 666)
        XCTAssertEqual(Int(buffer.frameLength), expectedFrames(collector.all[0].dopplerShift))
    }

    func testRecedingExplosionReportsShiftZeroPointSevenFive() {
        let (engine, collector) = makeEngine()
        // Source moving right, away from the listener: 60 / (60 + 20).
        engine.play(explosion(x: 34, tick: 10, velocity: velocity(20)))
        let buffer = engine.renderDeterministicBuffer()!

        XCTAssertEqual(collector.all.count, 1)
        XCTAssertEqual(collector.all[0].dopplerShift, 0.75, accuracy: Float(0.001))
        XCTAssertEqual(Int(buffer.frameLength), 1333)
        XCTAssertEqual(Int(buffer.frameLength), expectedFrames(collector.all[0].dopplerShift))
    }

    func testListenerMotionAloneShiftsRate() {
        // Listener at (10, 10) moving right toward the source at (34, 10): (60 + 20) / 60.
        let (engine, collector) = makeEngine(listenerVelocity: velocity(20))
        engine.play(explosion(x: 34, tick: 10))
        let buffer = engine.renderDeterministicBuffer()!

        XCTAssertEqual(collector.all.count, 1)
        XCTAssertEqual(collector.all[0].dopplerShift, 1.3333, accuracy: Float(0.001))
        XCTAssertEqual(Int(buffer.frameLength), expectedFrames(collector.all[0].dopplerShift))
    }

    // MARK: - Neutral shift

    /// Each case's shift is exactly 1.0 in Float, so the take is mixed unmodified.
    func testNeutralCasesReportExactlyOneAndRenderUnshifted() {
        struct Case {
            let name: String
            let listenerPosition: CellPosition?
            let listenerVelocity: CellVelocity
            let eventX: Int
            let eventVelocity: CellVelocity?
        }
        let cases = [
            Case(name: "no listener", listenerPosition: nil, listenerVelocity: .zero,
                 eventX: 34, eventVelocity: velocity(-20)),
            Case(name: "zero velocities", listenerPosition: listener, listenerVelocity: .zero,
                 eventX: 34, eventVelocity: nil),
            Case(name: "event at the listener cell", listenerPosition: listener, listenerVelocity: velocity(20, 7),
                 eventX: 10, eventVelocity: velocity(-20, 5)),
            Case(name: "perpendicular velocities", listenerPosition: listener, listenerVelocity: velocity(0, -9),
                 eventX: 34, eventVelocity: velocity(0, 20)),
            Case(name: "equal velocities", listenerPosition: listener, listenerVelocity: velocity(20),
                 eventX: 34, eventVelocity: velocity(20)),
        ]
        for testCase in cases {
            let (engine, collector) = makeEngine(listenerPosition: testCase.listenerPosition,
                                                 listenerVelocity: testCase.listenerVelocity)
            engine.play(explosion(x: testCase.eventX, tick: 10, velocity: testCase.eventVelocity))
            let buffer = engine.renderDeterministicBuffer()!

            XCTAssertEqual(collector.all.count, 1, testCase.name)
            XCTAssertEqual(collector.all[0].dopplerShift, 1.0, testCase.name)
            let volume = collector.all[0].volume
            let expected = samples(loader.buffer).map { $0 * volume }
            XCTAssertEqual(samples(buffer), expected, "\(testCase.name): the take is mixed unshifted")
        }
    }

    // MARK: - Shifted buffer

    func testShiftedBufferIsResampledTakeTimesVolume() {
        let (engine, collector) = makeEngine()
        engine.play(explosion(x: 34, tick: 10, velocity: velocity(-20)))
        let buffer = engine.renderDeterministicBuffer()!

        let volume = collector.all[0].volume
        XCTAssertEqual(volume, 0.6, accuracy: Float(1e-5))
        let expected = resampledTake(rate: 1.5).map { $0 * volume }
        XCTAssertEqual(expected.count, 666)
        XCTAssertEqual(samples(buffer), expected, "bit-exact resampled take times the sink volume")
    }

    // MARK: - Play-time rate

    func testRateIsFixedAtPlayTime() {
        let (engine, collector) = makeEngine()
        engine.setDrainEnabled(false)
        engine.play(explosion(x: 34, tick: 10, velocity: velocity(-20)))

        // A listener moving away from (12, 10) would give 60 - 30 over 40 = 0.75 if recomputed here.
        engine.listenerPosition = cell(12, 10)
        engine.listenerVelocity = velocity(-30)
        engine.setDrainEnabled(true)
        let buffer = engine.renderDeterministicBuffer()!

        XCTAssertEqual(collector.all.count, 1)
        XCTAssertEqual(collector.all[0].dopplerShift, 1.5, accuracy: Float(0.001))
        XCTAssertEqual(Int(buffer.frameLength), 666)
    }

    // MARK: - Determinism

    private func twelveEvents(firstVelocity: CellVelocity) -> [AudioEvent] {
        (0..<12).map { index in
            let x = -10 + index * 40 / 11
            let y = 10 + (index % 3 - 1) * 5
            let eventVelocity = index == 0
                ? firstVelocity
                : CellVelocity(dx: Int8(index * 5 - 25), dy: Int8(index % 4 - 2))
            return explosion(x: x, y: y, tick: UInt64(10 + index * 7), velocity: eventVelocity)
        }
    }

    private func renderSequence(_ events: [AudioEvent]) -> (AVAudioPCMBuffer, [DopplerCollector.Record]) {
        let (engine, collector) = makeEngine()
        engine.setDrainEnabled(false)
        for event in events { engine.play(event) }
        engine.setDrainEnabled(true)
        let buffer = engine.renderDeterministicBuffer()!
        return (buffer, collector.all)
    }

    func testSameVelocitySequenceIsByteIdenticalAcrossEngines() {
        let events = twelveEvents(firstVelocity: velocity(-20, -4))
        let (first, firstLog) = renderSequence(events)
        let (second, secondLog) = renderSequence(events)

        XCTAssertEqual(firstLog.count, 12)
        XCTAssertTrue(firstLog.contains { $0.dopplerShift != 1.0 }, "the sequence exercises shifted events")
        XCTAssertEqual(firstLog, secondLog)
        XCTAssertGreaterThan(first.frameLength, 0)
        XCTAssertTrue(bytesEqual(first, second))

        let (changed, changedLog) = renderSequence(twelveEvents(firstVelocity: velocity(20)))
        XCTAssertNotEqual(changedLog[0].dopplerShift, firstLog[0].dopplerShift)
        XCTAssertFalse(bytesEqual(first, changed), "a different event velocity changes the buffer")
    }

    func testDrainBatchingDoesNotChangeShiftedBuffer() {
        let events = [
            explosion(x: 34, tick: 10, velocity: velocity(-20)),
            explosion(x: 30, y: 14, tick: 20, velocity: velocity(20)),
            explosion(x: 0, y: 6, tick: 30, velocity: velocity(15, -3)),
        ]

        let (eachTick, eachTickTrace) = makeEngine()
        for event in events {
            eachTick.play(event)
            eachTick.drainPendingForTesting()
        }
        let eachTickBuffer = eachTick.renderDeterministicBuffer()!

        let (atEnd, atEndTrace) = makeEngine()
        atEnd.setDrainEnabled(false)
        for event in events { atEnd.play(event) }
        atEnd.setDrainEnabled(true)
        let atEndBuffer = atEnd.renderDeterministicBuffer()!

        XCTAssertEqual(eachTickTrace.all.count, 3)
        XCTAssertEqual(eachTickTrace.all.map(\.dopplerShift), atEndTrace.all.map(\.dopplerShift))
        XCTAssertEqual(eachTickTrace.all, atEndTrace.all)
        XCTAssertTrue(eachTickTrace.all.contains { $0.dopplerShift != 1.0 })
        XCTAssertTrue(bytesEqual(eachTickBuffer, atEndBuffer))
    }

    // MARK: - Occlusion and range

    func testOcclusionAndDopplerCombine() {
        let (engine, collector) = makeEngine()
        engine.worldProvider = DopplerMapProvider(cells: [cell(20, 10): .solid, cell(21, 10): .solid])
        engine.play(explosion(x: 34, tick: 10, velocity: velocity(-20)))
        let buffer = engine.renderDeterministicBuffer()!

        XCTAssertEqual(collector.all.count, 1)
        XCTAssertEqual(collector.all[0].volume, 0.6 * 0.25, accuracy: Float(1e-5))
        XCTAssertEqual(collector.all[0].dopplerShift, 1.5, accuracy: Float(0.001))
        XCTAssertNotEqual(collector.all[0].dopplerShift, 1.0)
        let expected = resampledTake(rate: collector.all[0].dopplerShift).map { $0 * collector.all[0].volume }
        XCTAssertEqual(samples(buffer), expected)
    }

    func testOutOfRangeAtDrainMixesSilentlyAtShiftedLength() {
        let (engine, collector) = makeEngine()
        engine.setDrainEnabled(false)
        engine.play(explosion(x: 34, tick: 10, velocity: velocity(-20)))

        engine.listenerPosition = cell(200, 10)
        engine.setDrainEnabled(true)
        let buffer = engine.renderDeterministicBuffer()!

        XCTAssertEqual(collector.all.count, 1)
        XCTAssertEqual(collector.all[0].volume, 0)
        XCTAssertEqual(collector.all[0].dopplerShift, 1.5, accuracy: Float(0.001))
        XCTAssertEqual(Int(buffer.frameLength), 666, "the silenced event still spans the shifted length")
        XCTAssertTrue(samples(buffer).allSatisfy { $0 == 0 })
    }

    // MARK: - Ambient

    func testAmbientBedAndStopReportNeutralShift() {
        let (engine, collector) = makeEngine(listenerVelocity: velocity(20))
        engine.play(.ambientBed(biome: "surface", tick: 4))
        engine.play(.ambientStop(tick: 5))

        XCTAssertEqual(engine.renderDeterministicBuffer()?.frameLength, 0)
        XCTAssertEqual(collector.all.map(\.soundID), [.ambientBed, .ambientStop])
        XCTAssertEqual(collector.all.map(\.dopplerShift), [1.0, 1.0])
    }
}
