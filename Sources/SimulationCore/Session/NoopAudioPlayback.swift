/// No-op `AudioPlayback` implementation for testing and headless runs.
public struct NoopAudioPlayback: AudioPlayback {
    public init() {}
    public func play(_ event: AudioEvent) {}
}