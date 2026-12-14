import XCTest
import AVFoundation
@testable import SimulationCore
@testable import Noirpx

final class AudioRateResamplerTests: XCTestCase {

    // MARK: - Helpers

    private func makeBuffer(channels: AVAudioChannelCount = 1, interleaved: Bool = false, frames: Int,
                            fill: (_ channel: Int, _ frame: Int) -> Float) throws -> AVAudioPCMBuffer {
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44_100,
                                                 channels: channels, interleaved: interleaved))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format,
                                                    frameCapacity: AVAudioFrameCount(frames)))
        buffer.frameLength = AVAudioFrameCount(frames)
        let data = try XCTUnwrap(buffer.floatChannelData)
        for channel in 0..<Int(channels) {
            for frame in 0..<frames {
                data[channel][frame * buffer.stride] = fill(channel, frame)
            }
        }
        return buffer
    }

    private func samples(_ buffer: AVAudioPCMBuffer, _ channel: Int) -> [Float] {
        guard let data = buffer.floatChannelData else { return [] }
        return (0..<Int(buffer.frameLength)).map { data[channel][$0 * buffer.stride] }
    }

    private func zeroCrossingsPerFrame(_ buffer: AVAudioPCMBuffer) -> Double {
        let x = samples(buffer, 0)
        let crossings = (1..<x.count).filter { (x[$0 - 1] < 0) != (x[$0] < 0) }.count
        return Double(crossings) / Double(x.count - 1)
    }

    private func sine(frames: Int) throws -> AVAudioPCMBuffer {
        try makeBuffer(frames: frames) { _, frame in
            Float(sin(2 * Double.pi * 440 * Double(frame) / 44_100))
        }
    }

    private func ramp(frames: Int) throws -> AVAudioPCMBuffer {
        try makeBuffer(frames: frames) { _, frame in Float(frame) }
    }

    private func makeSkippedEngine() -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
    }

    // MARK: - Resampler

    func testRate2HalvesLengthAndDoublesZeroCrossingRate() throws {
        let input = try sine(frames: 44_100)
        let output = try XCTUnwrap(AudioRateResampler.resample(input, rate: 2.0))

        XCTAssertEqual(output.frameLength, 22_050)
        XCTAssertEqual(zeroCrossingsPerFrame(output) / zeroCrossingsPerFrame(input), 2.0, accuracy: 0.04)
    }

    func testRateHalfDoublesLengthAndHalvesZeroCrossingRate() throws {
        let input = try sine(frames: 44_100)
        let output = try XCTUnwrap(AudioRateResampler.resample(input, rate: 0.5))

        XCTAssertEqual(output.frameLength, 88_200)
        XCTAssertEqual(zeroCrossingsPerFrame(output) / zeroCrossingsPerFrame(input), 0.5, accuracy: 0.01)
    }

    func testRate1_25InterpolatesRamp() throws {
        let output = try XCTUnwrap(AudioRateResampler.resample(try ramp(frames: 100), rate: 1.25))
        let values = samples(output, 0)

        XCTAssertEqual(values.count, 80)
        XCTAssertEqual(values[0], 0, accuracy: 1e-5)
        XCTAssertEqual(values[1], 1.25, accuracy: 1e-5)
        XCTAssertEqual(values[2], 2.5, accuracy: 1e-5)
        XCTAssertEqual(values[79], 98.75, accuracy: 1e-5)
    }

    func testRateBelowOneHoldsLastFrame() throws {
        let output = try XCTUnwrap(AudioRateResampler.resample(try ramp(frames: 100), rate: 0.5))
        let values = samples(output, 0)

        XCTAssertEqual(values.count, 200)
        XCTAssertEqual(values[197], 98.5, accuracy: 1e-5)
        XCTAssertEqual(values[198], 99, accuracy: 1e-5)
        XCTAssertEqual(values[199], 99, accuracy: 1e-5)
    }

    func testDeinterleavedStereoLeftOnlyKeepsRightSilent() throws {
        try assertLeftOnlyKeepsRightSilent(interleaved: false)
    }

    func testInterleavedStereoLeftOnlyKeepsRightSilent() throws {
        try assertLeftOnlyKeepsRightSilent(interleaved: true)
    }

    private func assertLeftOnlyKeepsRightSilent(interleaved: Bool) throws {
        let input = try makeBuffer(channels: 2, interleaved: interleaved, frames: 1_000) { channel, frame in
            channel == 0 ? Float(frame + 1) / 1_000 : 0
        }
        let output = try XCTUnwrap(AudioRateResampler.resample(input, rate: 1.5))

        XCTAssertEqual(output.format, input.format)
        XCTAssertTrue(samples(output, 1).allSatisfy { $0 == 0 })
        XCTAssertTrue(samples(output, 0).allSatisfy { $0 != 0 })
    }

    func testRepeatedCallsAreByteIdentical() throws {
        var state: UInt32 = 12_345
        let input = try makeBuffer(channels: 2, frames: 4_096) { _, _ in
            state = state &* 1_664_525 &+ 1_013_904_223
            return Float(state >> 8) / Float(1 << 23) - 1
        }
        let first = try XCTUnwrap(AudioRateResampler.resample(input, rate: 1.37))
        let second = try XCTUnwrap(AudioRateResampler.resample(input, rate: 1.37))

        XCTAssertTrue(first !== second)
        XCTAssertTrue(first !== input)
        XCTAssertEqual(first.frameLength, second.frameLength)
        for channel in 0..<2 {
            XCTAssertEqual(samples(first, channel).map(\.bitPattern), samples(second, channel).map(\.bitPattern))
        }
    }

    func testInvalidRatesReturnNil() throws {
        let input = try ramp(frames: 100)

        for rate: Float in [0, -1, 5, .nan, .infinity, 0.2499, 4.0001] {
            XCTAssertNil(AudioRateResampler.resample(input, rate: rate), "rate \(rate)")
        }
        XCTAssertNotNil(AudioRateResampler.resample(input, rate: 0.25))
        XCTAssertNotNil(AudioRateResampler.resample(input, rate: 4.0))
    }

    func testEmptyAndNonFloatBuffersReturnNil() throws {
        let empty = try makeBuffer(frames: 64) { _, _ in 0 }
        empty.frameLength = 0
        XCTAssertNil(AudioRateResampler.resample(empty, rate: 1.5))

        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 44_100,
                                                 channels: 1, interleaved: false))
        let integers = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 64))
        integers.frameLength = 64
        XCTAssertNil(AudioRateResampler.resample(integers, rate: 1.5))
    }

    // MARK: - Engine playback buffer

    func testPlaybackBufferAtUnitRateIsSameInstanceUncounted() throws {
        let engine = makeSkippedEngine()
        let input = try ramp(frames: 1_000)

        let result = engine.audioQueue.sync { engine.playbackBuffer(input, rate: 1.0) }

        XCTAssertTrue(result === input)
        let counts = engine.playbackBufferCountsForTesting
        XCTAssertEqual(counts.requested, 1)
        XCTAssertEqual(counts.resampled, 0)
    }

    func testPlaybackBufferAtOtherRateResamplesAndCounts() throws {
        let engine = makeSkippedEngine()
        let input = try ramp(frames: 1_000)

        let result = try XCTUnwrap(engine.audioQueue.sync { engine.playbackBuffer(input, rate: 1.5) })

        XCTAssertTrue(result !== input)
        XCTAssertEqual(result.frameLength, 666)
        let counts = engine.playbackBufferCountsForTesting
        XCTAssertEqual(counts.requested, 1)
        XCTAssertEqual(counts.resampled, 1)
    }

    func testRealDrainResamplesDopplerShiftedEvent() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.waitForPreloadForTesting()
        engine.configureGraphIfNeededForTesting()
        // Mute so the test makes no sound.
        engine.masterMixerNode.outputVolume = 0
        engine.listenerPosition = CellPosition(x: 10, y: 10)
        engine.listenerVelocity = .zero
        engine.setDrainEnabled(false)

        engine.play(.explosion(center: CellPosition(x: 34, y: 10), power: 50,
                               velocity: CellVelocity(dx: -20, dy: 0), tick: 1))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(try XCTUnwrap(items.first).rate, 1.5, accuracy: 0.001)

        engine.setDrainEnabled(true)
        engine.drainPendingForTesting()
        try XCTSkipUnless(engine.isEngineRunningForTesting, "no audio output device")

        let counts = engine.playbackBufferCountsForTesting
        XCTAssertEqual(counts.requested, 1)
        XCTAssertEqual(counts.resampled, 1)
        XCTAssertEqual(engine.recentPlaybackRatesForTesting, [items[0].rate])
    }

    // MARK: - Performance

    func testResampleHalfSecondAtRate1_5Performance() throws {
        let input = try sine(frames: 22_050)
        measure {
            for _ in 0..<100 {
                _ = AudioRateResampler.resample(input, rate: 1.5)
            }
        }
    }
}
