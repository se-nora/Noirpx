/// Protocol for playing simulation audio events.
///
/// Implementations are provided by the host (e.g. AVFoundation on Apple
/// platforms). The simulation core provides a no-op default for testing and
/// headless runs.
///
/// `play(_:)` is called from the fixed simulation tick. It MUST be
/// non-blocking: enqueue work to an audio engine or ring buffer and return
/// immediately. Do not wait for playback to start or finish.
public protocol AudioPlayback: Sendable {
    /// Play an audio event. Non-blocking, safe to call from the simulation tick.
    func play(_ event: AudioEvent)
}

/// No-op `AudioPlayback` implementation for testing and headless runs.
public struct NoopAudioPlayback: AudioPlayback {
    public init() {}
    public func play(_ event: AudioEvent) {}
}