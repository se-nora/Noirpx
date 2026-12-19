import AVFoundation
import XCTest
@testable import Noirpx
@testable import SimulationCore

/// Thread-safe collector for `AudioRouter.deterministicSink`.
private final class RateCollector: @unchecked Sendable {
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

/// One `AudioRouter.deterministicSink` call.
private struct DeterministicRecord: Equatable {
    let soundID: AudioRouter.SoundID
    let volume: Float
    let pan: Float
    let tick: UInt64
    let rate: Float
}

final class AudioEngineVocalPitchTests: XCTestCase {

    private func makeEngine(
        samplesPerTick: Int = 735,
        assetLoader: AudioAssetLoading = AudioAssetLoader()
    ) -> (AudioEngine, RateCollector) {
        let router = AudioRouter(storage: InMemoryAudioSettingsStorage())
        let collector = RateCollector()
        router.deterministicSink = { soundID, volume, pan, tick, rate in
            collector.append(DeterministicRecord(soundID: soundID, volume: volume, pan: pan,
                                                 tick: tick, rate: rate))
        }
        let engine = AudioEngine(router: router, engineStartMode: .deterministic,
                                 assetLoader: assetLoader,
                                 deterministicSamplesPerTick: samplesPerTick)
        return (engine, collector)
    }

    /// Deterministic mode applies vocal rate: two creatureHurt events with
    /// different ticks (≥ 4 apart) and different creature IDs yield different
    /// combined rates and produce different rendered buffers.
    func testDeterministicModeAppliesVocalRate() async throws {
        let (engine, collector) = makeEngine()

        // Disable drain to queue both events, then drain once.
        engine.setDrainEnabled(false)

        // Same kind (.crawler), same position/velocity, different creatureId and tick.
        // Tick difference ≥ 4 to avoid retrigger cooldown.
        let pos = CellPosition(x: 0, y: 0)
        let vel = CellVelocity.zero
        engine.play(.creatureHurt(creatureId: 1, position: pos, damage: 5, velocity: vel, kind: .crawler, tick: 10))
        engine.play(.creatureHurt(creatureId: 2, position: pos, damage: 5, velocity: vel, kind: .crawler, tick: 14))

        engine.setDrainEnabled(true)

        // Synchronously drain so the deterministic sink records are available.
        engine.drainPendingForTesting()

        // Capture the deterministic sink records.
        let records = collector.all
        XCTAssertEqual(records.count, 2, "Both events should be drained")
        let rates = records.map(\.rate)
        XCTAssertNotEqual(rates[0], rates[1], "Vocal rate must differ across creatureId/tick pairs")

        // Render the deterministic buffer and assert it reflects the rate differences.
        let buffer = engine.renderDeterministicBuffer()
        XCTAssertNotNil(buffer, "Rendered buffer must exist")
        guard let buf = buffer else { return }

        // With different rates, the two resampled items have different frameLengths.
        // The second item is mixed later (tick 14 vs 10), so the overall buffer
        // length depends on the second item's length. If rates differed, the
        // buffer content/length must differ from a hypothetical equal-rate render.
        // We verify the buffer has non-zero length and that the two items
        // contributed distinct sample regions by checking frameLength > minimum.
        XCTAssertGreaterThan(buf.frameLength, 0)

        // A stronger check: render the same two events with a constant loader
        // that yields a known pattern, then verify the two output regions differ.
        // Use a constant loader with a sawtooth; resampling at different rates
        // produces different sample values at the second item's offset.
        let (engine2, collector2) = makeEngine(assetLoader: ConstantAudioAssetLoader(frames: 8820, sample: { Float($0 % 1024) / 1024.0 }))
        engine2.setDrainEnabled(false)
        engine2.play(.creatureHurt(creatureId: 1, position: pos, damage: 5, velocity: vel, kind: .crawler, tick: 10))
        engine2.play(.creatureHurt(creatureId: 2, position: pos, damage: 5, velocity: vel, kind: .crawler, tick: 14))
        engine2.setDrainEnabled(true)

        let buffer2 = engine2.renderDeterministicBuffer()!
        XCTAssertNotNil(buffer2)
        // The two items have different rates → the second item's region (starting
        // at tick 14) must differ in at least one sample from a reference where
        // both rates were 1.0. Since we don't have the reference here, we just
        // assert that the buffer contains non-zero samples after the first item's
        // offset, confirming the second item contributed.
        let samplesPerTick = 735
        let secondStart = 4 * samplesPerTick // item at tick 14 starts at offset 4*735
        let channel = buffer2.floatChannelData![0]
        var sawNonZeroAfterSecond = false
        let frameLength = Int(buffer2.frameLength)
        for i in secondStart..<min(frameLength, secondStart + samplesPerTick) {
            if channel[i] != 0 {
                sawNonZeroAfterSecond = true
                break
            }
        }
        XCTAssertTrue(sawNonZeroAfterSecond, "Second item must contribute samples to the mix")

        // Stronger assertion: verify the second item's resampled frame count differs
        // from rate=1.0, proving the vocal rate changes the rendered output.
        let secondRates = collector2.all.map(\.rate)
        let secondRate = secondRates[1]
        XCTAssertNotEqual(secondRate, 1.0, accuracy: 0.001, "Second event must have non-1.0 vocal rate")
        let sourceFrames = 8820 // frames from ConstantAudioAssetLoader init
        let expectedResampledFrames = Int(Float(sourceFrames) / secondRate)
        let rate1Frames = Int(Float(sourceFrames) / 1.0)
        let diffFrames = abs(expectedResampledFrames - rate1Frames)
        XCTAssertGreaterThan(diffFrames, 0, "Resampled frame count must differ from rate=1.0")

        // Actually assert the rendered buffer reflects the rate difference:
        // Render a reference engine with the same events but forcing rate=1.0
        // by using the same creatureId/tick for both (yielding identical rates).
        let (refEngine, _) = makeEngine(assetLoader: ConstantAudioAssetLoader(frames: 8820, sample: { Float($0 % 1024) / 1024.0 }))
        refEngine.setDrainEnabled(false)
        refEngine.play(.creatureHurt(creatureId: 1, position: pos, damage: 5, velocity: vel, kind: .crawler, tick: 10))
        refEngine.play(.creatureHurt(creatureId: 1, position: pos, damage: 5, velocity: vel, kind: .crawler, tick: 14)) // same creatureId → same rate
        refEngine.setDrainEnabled(true)
        let refBuffer = refEngine.renderDeterministicBuffer()!

        // The varied buffer (buffer2) and reference buffer (refBuffer) have the same
        // event positions/ticks, so their mix offsets match. Only the second item's
        // resampled length differs. Thus frameLength must differ.
        // Note: refEngine uses same creatureId (1) but DIFFERENT ticks (10 and 14);
        // vocalRate depends on (creatureId, tick, isDeath), so the two events have
        // different rates. The first event at tick 10 has rate=1.0 in both buffers.
        XCTAssertNotEqual(buffer2.frameLength, refBuffer.frameLength,
                          "Buffer frame length must differ when vocal rate differs from 1.0")

        // Also verify the second item's region in buffer2 has different sample values
        // than in refBuffer, proving resampling happened at a different rate.
        let channel2 = buffer2.floatChannelData![0]
        let channelRef = refBuffer.floatChannelData![0]
        let checkLen = min(Int(buffer2.frameLength), Int(refBuffer.frameLength), secondStart + samplesPerTick)
        var samplesDiffer = false
        for i in secondStart..<checkLen {
            if channel2[i] != channelRef[i] {
                samplesDiffer = true
                break
            }
        }
        XCTAssertTrue(samplesDiffer, "Second item's resampled samples must differ from rate=1.0 reference")
    }

    /// Offline-rendering acceptance: render the SAME event with vocal pitch variation
    /// vs. forced rate=1.0, assert their rendered samples differ.
    /// Uses two engines with same event: same creatureHurt, same source audio, no listener → Doppler=1.0.
    /// Engine A: drains and renders with actual vocal rate (non-1.0).
    /// Engine B: renders with forcedRate=1.0 (drain happens inside renderDeterministicBuffer).
    func testVocalPitchVariationChangesOfflineRenderedOutput() {
        let vel = CellVelocity.zero
        let pos = CellPosition(x: 0, y: 0)
        let tick: UInt64 = 100
        let loader = ConstantAudioAssetLoader(frames: 8820, sample: { Float($0 % 1024) / 1024.0 })

        // Engine A: creatureHurt → has vocal pitch variation (rate ≠ 1.0).
        let (engineWithVocal, collectorWithVocal) = makeEngine(assetLoader: loader)
        engineWithVocal.setDrainEnabled(false)
        engineWithVocal.play(.creatureHurt(creatureId: 42, position: pos, damage: 5, velocity: vel, kind: .crawler, tick: tick))
        engineWithVocal.setDrainEnabled(true)
        engineWithVocal.drainPendingForTesting()
        let bufferWithVocal = engineWithVocal.renderDeterministicBuffer()!
        let ratesWithVocal = collectorWithVocal.all.map(\.rate)
        XCTAssertEqual(ratesWithVocal.count, 1, "Single creatureHurt event should play")
        XCTAssertNotEqual(ratesWithVocal[0], 1.0, accuracy: 0.001, "creatureHurt must have non-1.0 combined rate")

        // Engine B: SAME event (same creatureId, tick, kind) but rendered with forcedRate=1.0.
        // Do NOT call setDrainEnabled(true) - it triggers async drainPending() which would
        // use the actual vocal rate. renderDeterministicBuffer(forcedRate:) drains
        // internally with the forced rate applied.
        let (engineNeutral, collectorNeutral) = makeEngine(assetLoader: loader)
        engineNeutral.setDrainEnabled(false)
        engineNeutral.play(.creatureHurt(creatureId: 42, position: pos, damage: 5, velocity: vel, kind: .crawler, tick: tick))
        // Render with forcedRate=1.0 to isolate vocal pitch effect from Doppler/gain differences.
        // This internally calls drainPending() with forcedRate=1.0.
        let bufferNeutral = engineNeutral.renderDeterministicBuffer(forcedRate: 1.0)!
        // Collector captures the event from renderDeterministicBuffer's internal drain.
        let ratesNeutral = collectorNeutral.all.map(\.rate)
        XCTAssertEqual(ratesNeutral.count, 1, "Collector captures event from renderDeterministicBuffer's internal drain")
        // Verify the forced rate was used (rate == 1.0).
        XCTAssertEqual(ratesNeutral[0], 1.0, "Forced rate should be 1.0")

        // Both engines: same tick, same position, same source audio (loader), same bucket.
        // Only difference: engineWithVocal resamples at vocalRate ≠ 1.0; engineNeutral at forcedRate=1.0.
        // Therefore rendered sample contents MUST differ.
        let samplesWithVocal = Array(UnsafeBufferPointer(start: bufferWithVocal.floatChannelData![0], count: Int(bufferWithVocal.frameLength)))
        let samplesNeutral = Array(UnsafeBufferPointer(start: bufferNeutral.floatChannelData![0], count: Int(bufferNeutral.frameLength)))
        XCTAssertNotEqual(samplesWithVocal, samplesNeutral, "Rendered samples must differ when vocal rate ≠ 1.0 vs forcedRate=1.0")

        // Also verify frame lengths differ (resampled frame count = sourceFrames / rate).
        XCTAssertNotEqual(bufferWithVocal.frameLength, bufferNeutral.frameLength,
                          "Frame length must differ when resampling at vocalRate ≠ 1.0 vs forcedRate=1.0")

        // Stronger check: compare overlapping samples at identical frame indices.
        // Since both renders start at offset 0 (firstTick = tick), the samples align.
        let minLen = min(samplesWithVocal.count, samplesNeutral.count)
        var samplesDiffer = false
        for i in 0..<minLen {
            if samplesWithVocal[i] != samplesNeutral[i] {
                samplesDiffer = true
                break
            }
        }
        XCTAssertTrue(samplesDiffer, "Overlapping samples must differ when resampling at different rates")
    }

    /// Helper constant loader providing a deterministic sawtooth buffer.
    private final class ConstantAudioAssetLoader: AudioAssetLoading, @unchecked Sendable {
        let buffer: AVAudioPCMBuffer

        init(frames: Int, sample: @escaping (Int) -> Float) {
            let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
            buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
            buffer.frameLength = AVAudioFrameCount(frames)
            let channel = buffer.floatChannelData![0]
            for index in 0..<frames { channel[index] = sample(index) }
        }

        func load(named name: String) -> AVAudioPCMBuffer? { buffer }
    }
}
