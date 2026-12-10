import AVFoundation
import XCTest
@testable import Noirpx

/// The bundled music: each asset's file, loop region and source of truth in
/// `Assets/audio/music`.
final class MusicAssetTests: XCTestCase {

    private struct Track: Decodable {
        let source: String
        let loopStartFrame: AVAudioFramePosition
        let loopFrames: AVAudioFrameCount
    }

    private struct BundleManifest: Decodable {
        let music: [String: Track]
    }

    private struct SourceEntry: Decodable {
        let file: String
        let loopStartFrame: AVAudioFramePosition?
        let loopFrames: AVAudioFrameCount?

        enum CodingKeys: String, CodingKey {
            case file
            case loopStartFrame = "loop_start_frame"
            case loopFrames = "loop_frames"
        }
    }

    private var sourceDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Assets/audio/music")
    }

    private func bundledTracks() throws -> [String: Track] {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "AudioManifest", withExtension: "json"))
        return try JSONDecoder().decode(BundleManifest.self, from: Data(contentsOf: url)).music
    }

    private func bundledFile(_ asset: String) throws -> AVAudioFile {
        let url = try XCTUnwrap(Bundle.main.url(forResource: asset, withExtension: "m4a"), asset)
        return try AVAudioFile(forReading: url)
    }

    func testEveryBundledTrackMatchesItsSource() throws {
        let tracks = try bundledTracks()
        XCTAssertEqual(tracks.count, 32)
        let data = try Data(contentsOf: sourceDirectory.appendingPathComponent("manifest.json"))
        let entries = try JSONDecoder().decode([SourceEntry].self, from: data)
        let sources = Dictionary(uniqueKeysWithValues: entries.map { ($0.file, $0) })

        for (asset, track) in tracks.sorted(by: { $0.key < $1.key }) {
            let file = "\(track.source).m4a"
            let source = try XCTUnwrap(sources[file], asset)
            XCTAssertEqual(track.loopStartFrame, source.loopStartFrame, asset)
            XCTAssertEqual(track.loopFrames, source.loopFrames, asset)
            XCTAssertLessThanOrEqual(track.loopStartFrame + AVAudioFramePosition(track.loopFrames),
                                     try bundledFile(asset).length, asset)

            let url = try XCTUnwrap(Bundle.main.url(forResource: asset, withExtension: "m4a"), asset)
            let original = try Data(contentsOf: sourceDirectory.appendingPathComponent(file))
            XCTAssertFalse(original.starts(with: Data("version https://git-lfs".utf8)),
                           "\(file) is an LFS pointer")
            XCTAssertTrue(try Data(contentsOf: url) == original, "\(asset) differs from \(file)")
        }
    }

    func testEveryBiomeLayerPairSharesFormatAndRegion() throws {
        let tracks = try bundledTracks()
        for biome in ["surface", "mine", "coal", "flooded", "frozen", "fungal", "ember", "crystallab"] {
            let base = try XCTUnwrap(tracks["music-\(biome)-base"], biome)
            let layer = try XCTUnwrap(tracks["music-\(biome)-layer1"], biome)
            XCTAssertEqual(base.loopStartFrame, layer.loopStartFrame, biome)
            XCTAssertEqual(base.loopFrames, layer.loopFrames, biome)
            XCTAssertEqual(try bundledFile("music-\(biome)-base").processingFormat,
                           try bundledFile("music-\(biome)-layer1").processingFormat, biome)
        }
    }

    /// The audio before the region's end continues into the region's start.
    func testEveryLoopSeamMatchesItsLeadIn() throws {
        for (asset, track) in try bundledTracks().sorted(by: { $0.key < $1.key }) {
            let file = try bundledFile(asset)
            let lead = try samples(of: file, from: track.loopStartFrame - 2048, count: 4096)
            let tail = try samples(of: file,
                                   from: track.loopStartFrame + AVAudioFramePosition(track.loopFrames) - 2048,
                                   count: 4096)
            XCTAssertGreaterThan(correlation(lead, tail), 0.9, asset)
        }
    }

    func testMusicNeverGoesThroughTheFullDecodeLoader() {
        XCTAssertNil(AudioAssetLoader().load(named: "music-coal-base"))
    }

    // MARK: - Helpers

    /// All channels of `count` frames from `position`, one after another.
    private func samples(of file: AVAudioFile, from position: AVAudioFramePosition,
                         count: AVAudioFrameCount) throws -> [Float] {
        file.framePosition = position
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count))
        try file.read(into: buffer, frameCount: count)
        XCTAssertEqual(buffer.frameLength, count)
        let data = try XCTUnwrap(buffer.floatChannelData)
        return (0..<Int(buffer.format.channelCount)).flatMap {
            UnsafeBufferPointer(start: data[$0], count: Int(buffer.frameLength))
        }
    }

    private func correlation(_ first: [Float], _ second: [Float]) -> Double {
        let meanFirst = first.reduce(0) { $0 + Double($1) } / Double(first.count)
        let meanSecond = second.reduce(0) { $0 + Double($1) } / Double(second.count)
        var product = 0.0, powerFirst = 0.0, powerSecond = 0.0
        for (a, b) in zip(first, second) {
            let x = Double(a) - meanFirst, y = Double(b) - meanSecond
            product += x * y
            powerFirst += x * x
            powerSecond += y * y
        }
        return product / (powerFirst * powerSecond).squareRoot()
    }
}
