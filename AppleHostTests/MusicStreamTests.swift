import AVFoundation
import XCTest
@testable import Noirpx

/// A `MusicStream` on its own player in an offline engine.
private final class OfflineLoop {
    private let engine = AVAudioEngine()
    private let queue = DispatchQueue(label: "MusicStreamTests")
    private let stream: MusicStream
    private let output: AVAudioPCMBuffer

    init(url: URL, region: MusicLoopRegion) throws {
        let file = try AVAudioFile(forReading: url)
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: file.processingFormat)
        try engine.enableManualRenderingMode(.offline, format: file.processingFormat, maximumFrameCount: 4096)
        try engine.start()
        output = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096))
        stream = MusicStream(file: file, region: region, player: player, queue: queue)
    }

    var scheduledSegmentCount: Int { queue.sync { stream.scheduledSegmentCountForTesting } }

    func start() { queue.sync { stream.start(at: nil) } }

    func stop() { queue.sync { stream.stop() } }

    /// Renders `frameCount` frames and returns them per channel.
    func render(_ frameCount: Int) throws -> [[Float]] {
        let status = try engine.renderOffline(AVAudioFrameCount(frameCount), to: output)
        XCTAssertEqual(status, .success)
        XCTAssertEqual(Int(output.frameLength), frameCount)
        let channels = try XCTUnwrap(output.floatChannelData)
        return (0..<Int(output.format.channelCount)).map {
            Array(UnsafeBufferPointer(start: channels[$0], count: Int(output.frameLength)))
        }
    }

    /// Renders `total` frames of a started loop, `chunk` at a time, letting the
    /// stream refill after each chunk before the next one is pulled.
    func render(total: Int, chunk: Int, regionFrames: Int) throws -> [[Float]] {
        var samples: [[Float]] = []
        var rendered = 0
        while rendered < total {
            let frames = min(chunk, total - rendered)
            let part = try render(frames)
            samples = samples.isEmpty ? part : zip(samples, part).map { $0 + $1 }
            rendered += frames
            waitForSegments(2 + rendered / regionFrames)
        }
        return samples
    }

    private func waitForSegments(_ expected: Int) {
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while scheduledSegmentCount < expected {
            guard Date() < deadline else {
                XCTFail("only \(scheduledSegmentCount) of \(expected) segments scheduled")
                return
            }
            Thread.sleep(forTimeInterval: 0.001)
        }
    }
}

/// Counts `StingerStream` ends per key. Confined to the stinger's queue.
private final class StingerEndCounter: @unchecked Sendable {
    var ends: [String: Int] = [:]
}

/// `StingerStream`s on one player in an offline engine.
private final class OfflineStinger {
    private let engine = AVAudioEngine()
    private let queue = DispatchQueue(label: "MusicStreamTests.stinger")
    private let player = AVAudioPlayerNode()
    private let file: AVAudioFile
    private let output: AVAudioPCMBuffer
    private let counter = StingerEndCounter()

    init(url: URL) throws {
        file = try AVAudioFile(forReading: url)
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: file.processingFormat)
        try engine.enableManualRenderingMode(.offline, format: file.processingFormat, maximumFrameCount: 4096)
        try engine.start()
        output = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096))
    }

    /// A started stream on the player whose ends count under `key`.
    func start(key: String) -> StingerStream {
        queue.sync { () -> StingerStream in
            let stream = StingerStream(key: key, player: player, file: file, queue: queue)
            let counter = self.counter
            stream.start { counter.ends[key, default: 0] += 1 }
            return stream
        }
    }

    func stop(_ stream: StingerStream) { queue.sync { stream.stop() } }

    func endCount(_ key: String) -> Int { queue.sync { counter.ends[key] ?? 0 } }

    func scheduledFileCount(_ stream: StingerStream) -> Int { queue.sync { stream.scheduledFileCountForTesting } }

    /// Lets the completions fired so far reach the queue and run there.
    func settle() {
        // Timing assertion: a completion reaches the queue within 100 ms.
        Thread.sleep(forTimeInterval: 0.1)
        queue.sync {}
    }

    /// Renders `frameCount` frames, at most 4096, and returns the first channel.
    func render(_ frameCount: Int) throws -> [Float] {
        let status = try engine.renderOffline(AVAudioFrameCount(frameCount), to: output)
        XCTAssertEqual(status, .success)
        XCTAssertEqual(Int(output.frameLength), frameCount)
        let channels = try XCTUnwrap(output.floatChannelData)
        return Array(UnsafeBufferPointer(start: channels[0], count: Int(output.frameLength)))
    }
}

final class MusicStreamTests: XCTestCase {

    func testRegionLoopsGaplesslyAndStopDoesNotReschedule() throws {
        let ramp = (0..<1300).map { Float($0 + 1) / 2000 }
        let url = try writeCAF(samples: ramp)
        let loop = try OfflineLoop(url: url, region: MusicLoopRegion(startFrame: 100, frameCount: 1000))
        loop.start()

        let rendered = try loop.render(total: 3500, chunk: 1000, regionFrames: 1000)

        let samples = try XCTUnwrap(rendered.first)
        XCTAssertEqual(samples.count, 3500)
        let mismatch = samples.indices.first { abs(samples[$0] - ramp[100 + $0 % 1000]) > 1e-6 }
        XCTAssertNil(mismatch, "output differs from the repeated region at this frame")

        loop.stop()
        let count = loop.scheduledSegmentCount
        _ = try loop.render(2000)
        // Timing assertion: stop schedules no further segment within 100 ms.
        Thread.sleep(forTimeInterval: 0.1)
        XCTAssertEqual(loop.scheduledSegmentCount, count)
    }

    func testBundledTrackCrossesItsSeamWithoutAGap() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "music-title-a", withExtension: "m4a"))
        let start = try loopStartFrame(of: "music-title-a")
        let length = 9600
        let loop = try OfflineLoop(url: url,
                                   region: MusicLoopRegion(startFrame: start, frameCount: AVAudioFrameCount(length)))

        let file = try AVAudioFile(forReading: url)
        file.framePosition = start
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                    frameCapacity: AVAudioFrameCount(length)))
        try file.read(into: buffer, frameCount: AVAudioFrameCount(length))
        XCTAssertEqual(Int(buffer.frameLength), length)
        let data = try XCTUnwrap(buffer.floatChannelData)
        let reference = (0..<Int(buffer.format.channelCount)).map { channel in
            let region = Array(UnsafeBufferPointer(start: data[channel], count: length))
            return region + region + region
        }

        loop.start()
        let rendered = try loop.render(total: 3 * length, chunk: 4096, regionFrames: length)
        loop.stop()

        XCTAssertEqual(rendered.count, 2)
        XCTAssertEqual(reference.count, 2)
        for (channel, (output, expected)) in zip(rendered, reference).enumerated() {
            XCTAssertEqual(output.count, expected.count)
            let worst = zip(output, expected).map { abs($0 - $1) }.max() ?? .infinity
            XCTAssertLessThanOrEqual(worst, 1e-3, "channel \(channel)")
            for seam in [length, 2 * length] {
                let window = (seam - 64)..<(seam + 64)
                if longestZeroRun(expected[window]) < 64 {
                    XCTAssertLessThan(longestZeroRun(output[window]), 64, "gap at seam \(seam), channel \(channel)")
                }
            }
        }
    }

    // MARK: - Stinger

    func testStingerHoldStepsRoundUpAtSixtyStepsPerSecond() {
        XCTAssertEqual(StingerStream.holdSteps(frameCount: 480_000, sampleRate: 48_000), 600)
        XCTAssertEqual(StingerStream.holdSteps(frameCount: 672_000, sampleRate: 48_000), 840)
        XCTAssertEqual(StingerStream.holdSteps(frameCount: 480_001, sampleRate: 48_000), 601)
        XCTAssertEqual(StingerStream.holdSteps(frameCount: 441_000, sampleRate: 44_100), 600)
        XCTAssertEqual(StingerStream.holdSteps(frameCount: 1, sampleRate: 48_000), 1)
        XCTAssertEqual(StingerStream.holdSteps(frameCount: 0, sampleRate: 48_000), 1, "a hold lasts at least one step")
    }

    func testStingerStreamPlaysOnceAndStopIgnoresTheLateCompletion() throws {
        let ramp = (0..<1000).map { Float($0 + 1) / 2000 }
        let stinger = try OfflineStinger(url: try writeCAF(samples: ramp))

        let played = stinger.start(key: "played")
        XCTAssertEqual(played.holdSteps, 2, "1000 frames at 48 kHz cover 1.25 steps")
        let head = try stinger.render(1000)
        let mismatch = head.indices.first { abs(head[$0] - ramp[$0]) > 1e-6 }
        XCTAssertNil(mismatch, "output differs from the file at this frame")
        XCTAssertEqual(try stinger.render(4096).filter { $0 != 0 }.count, 0, "the file plays once, with no loop")
        stinger.settle()
        let ends = stinger.endCount("played")
        XCTAssertLessThanOrEqual(ends, 1)
        XCTAssertEqual(try stinger.render(4096).filter { $0 != 0 }.count, 0, "a completion schedules nothing more")
        stinger.stop(played)
        stinger.settle()
        XCTAssertEqual(stinger.endCount("played"), ends, "stop() after the end adds no end")
        XCTAssertEqual(stinger.scheduledFileCount(played), 1)

        let stopped = stinger.start(key: "stopped")
        _ = try stinger.render(500)
        stinger.stop(stopped)
        _ = try stinger.render(4096)
        stinger.settle()
        XCTAssertEqual(stinger.endCount("stopped"), 0, "the completion player.stop() fires is ignored")
        XCTAssertEqual(stinger.scheduledFileCount(stopped), 1)
    }

    // MARK: - Helpers

    private func longestZeroRun(_ samples: ArraySlice<Float>) -> Int {
        var longest = 0
        var run = 0
        for sample in samples {
            run = sample == 0 ? run + 1 : 0
            longest = max(longest, run)
        }
        return longest
    }

    private func loopStartFrame(of asset: String) throws -> AVAudioFramePosition {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "AudioManifest", withExtension: "json"))
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let music = try XCTUnwrap(json["music"] as? [String: [String: Any]])
        let frame = try XCTUnwrap(music[asset]?["loopStartFrame"] as? Int)
        return AVAudioFramePosition(frame)
    }

    /// A 48 kHz mono float32 CAF in a temporary directory, closed on return.
    private func writeCAF(samples: [Float]) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MusicStreamTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("ramp.caf")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        try autoreleasepool {
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format,
                                                        frameCapacity: AVAudioFrameCount(samples.count)))
            buffer.frameLength = buffer.frameCapacity
            let data = try XCTUnwrap(buffer.floatChannelData)
            for (index, sample) in samples.enumerated() { data[0][index] = sample }
            let file = try AVAudioFile(forWriting: url, settings: format.settings,
                                       commonFormat: .pcmFormatFloat32, interleaved: false)
            try file.write(from: buffer)
        }
        return url
    }
}
