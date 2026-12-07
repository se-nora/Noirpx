import AVFoundation
import Foundation

/// Protocol for loading audio assets, enabling test doubles that track
/// load calls without disk I/O.
public protocol AudioAssetLoading: Sendable {
    /// Load a `.caf` asset by name (extension omitted). Returns nil if the
    /// asset is missing or cannot be decoded. Results may be cached.
    func load(named name: String) -> AVAudioPCMBuffer?
}

/// Loads `.caf` audio assets from the app bundle into `AVAudioPCMBuffer`
/// instances. Buffers are cached after first load.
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
    /// root). Returns nil if the asset is missing or cannot be decoded.
    /// Results are cached.
    public func load(named name: String) -> AVAudioPCMBuffer? {
        queue.sync {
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

    /// Clear the cache (mainly for tests).
    func clearCache() {
        queue.sync { cache.removeAll() }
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