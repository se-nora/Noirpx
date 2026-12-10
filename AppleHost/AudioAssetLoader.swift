import AVFoundation
import Foundation

/// Protocol for loading audio assets, enabling test doubles that track
/// load calls without disk I/O.
protocol AudioAssetLoading: Sendable {
    /// Load a `.caf` asset by name (extension omitted). Returns nil if the
    /// asset is missing or cannot be decoded. Results may be cached.
    func load(named name: String) -> AVAudioPCMBuffer?

    /// One sound-effect take as a mono float32 44.1 kHz buffer with `gain`
    /// applied to its samples, or nil if it cannot be decoded in full. Cached
    /// or shared source buffers are never scaled in place.
    func loadTake(_ take: SoundCatalog.Take, gain: Float) -> AVAudioPCMBuffer?

    /// File URL of a streamed music asset (extension omitted), or nil when the
    /// loader has none. Music is never decoded through `load(named:)`.
    func streamingURL(forMusic name: String) -> URL?
}

extension AudioAssetLoading {
    func loadTake(_ take: SoundCatalog.Take, gain: Float) -> AVAudioPCMBuffer? {
        load(named: (take.resource as NSString).deletingPathExtension)?.monoCopy(gain: gain)
    }

    func streamingURL(forMusic name: String) -> URL? { nil }
}

extension AVAudioPCMBuffer {
    /// A new mono float32 44.1 kHz buffer holding the average of the channels
    /// times `gain`. Nil unless the receiver is a non-empty float32 buffer at
    /// that rate.
    func monoCopy(gain: Float) -> AVAudioPCMBuffer? {
        guard format.sampleRate == 44_100, frameLength > 0, let source = floatChannelData,
              let monoFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1),
              let copy = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: frameLength),
              let target = copy.floatChannelData?[0] else { return nil }
        let channelCount = Int(format.channelCount)
        let scale = gain / Float(channelCount)
        for frame in 0..<Int(frameLength) {
            var sum: Float = 0
            for channel in 0..<channelCount { sum += source[channel][frame * stride] }
            target[frame] = sum * scale
        }
        copy.frameLength = frameLength
        return copy
    }
}

/// Decoded takes, shared by every `AudioAssetLoader` in the process so that
/// each take is decoded and held once. Failed decodes are not remembered.
private final class TakeCache: @unchecked Sendable {
    static let shared = TakeCache()

    private let lock = NSLock()
    private var buffers: [String: AVAudioPCMBuffer] = [:]

    func buffer(forKey key: String, decode: () -> AVAudioPCMBuffer?) -> AVAudioPCMBuffer? {
        if let cached = lock.withLock({ buffers[key] }) { return cached }
        guard let decoded = decode() else { return nil }
        return lock.withLock {
            if let first = buffers[key] { return first }
            buffers[key] = decoded
            return decoded
        }
    }
}

/// Loads audio assets from the app bundle into `AVAudioPCMBuffer` instances.
/// Buffers are cached after first load.
///
/// Buffer creation happens on a serial queue; the returned buffer is an
/// immutable value type safe to share across threads. Callers (e.g. the
/// fixed simulation tick via `AudioEngine.play`) must not mutate the buffer.
public final class AudioAssetLoader: AudioAssetLoading, @unchecked Sendable {
    let bundle: Bundle
    private let queue = DispatchQueue(label: "noirpx.audio.asset-loader", qos: .userInitiated)
    private var cache: [String: AVAudioPCMBuffer] = [:]

    public init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    /// Load a `.caf` asset by name (extension omitted, looked up at bundle
    /// root). Returns nil if the asset is missing or cannot be decoded, and for
    /// every `music-` name: music is streamed. Results are cached.
    public func load(named name: String) -> AVAudioPCMBuffer? {
        guard !name.hasPrefix("music-") else { return nil }
        return queue.sync {
            if let cached = cache[name] {
                return cached
            }
            // Assets are copied to bundle root (Contents/Resources/) by the
            // Resources build phase; no subdirectory needed.
            guard let url = bundle.url(forResource: name, withExtension: "caf") else {
                return nil
            }
            guard let buffer = bufferFromURL(url) else {
                return nil
            }
            cache[name] = buffer
            return buffer
        }
    }

    /// A `.caf` take is the whole file; an `.m4a` take is its region of the
    /// file at `take.resource` below the resource directory.
    func loadTake(_ take: SoundCatalog.Take, gain: Float) -> AVAudioPCMBuffer? {
        let key = "\(bundle.bundlePath)|\(take.resource)|\(take.startFrame ?? 0)|\(take.frames ?? 0)|\(gain)"
        let buffer = TakeCache.shared.buffer(forKey: key) {
            switch (take.resource as NSString).pathExtension {
            case "caf":
                return load(named: (take.resource as NSString).deletingPathExtension)?.monoCopy(gain: gain)
            case "m4a":
                return decodeRegion(of: take)?.monoCopy(gain: gain)
            default:
                return nil
            }
        }
        if buffer == nil {
            print("[AudioEngine] Cannot decode take '\(take.resource)'")
        }
        return buffer
    }

    /// URL of a bundled file named by its path below the resource directory.
    func url(forResource relativePath: String) -> URL? {
        guard let url = bundle.resourceURL?.appendingPathComponent(relativePath),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// Bundle URL of the `.m4a` file for a music asset.
    func streamingURL(forMusic name: String) -> URL? {
        bundle.url(forResource: name, withExtension: "m4a")
    }

    /// Clear the cache (mainly for tests).
    func clearCache() {
        queue.sync { cache.removeAll() }
    }

    /// Exactly `take.frames` frames from `take.startFrame`, or nil: a file at
    /// another sample rate or too short for the region is rejected.
    private func decodeRegion(of take: SoundCatalog.Take) -> AVAudioPCMBuffer? {
        guard let start = take.startFrame, let frames = take.frames,
              let url = url(forResource: take.resource),
              let file = try? AVAudioFile(forReading: url),
              file.processingFormat.sampleRate == 44_100,
              start + Int64(frames) <= file.length,
              let region = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames) else {
            return nil
        }
        file.framePosition = start
        do {
            try file.read(into: region, frameCount: frames)
        } catch {
            return nil
        }
        return region.frameLength == frames ? region : nil
    }

    private func bufferFromURL(_ url: URL) -> AVAudioPCMBuffer? {
        do {
            let file = try AVAudioFile(forReading: url)
            let frameCount = AVAudioFrameCount(file.length)
            guard frameCount > 0,
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frameCount) else {
                return nil
            }
            try file.read(into: buffer)
            return buffer
        } catch {
            return nil
        }
    }
}
