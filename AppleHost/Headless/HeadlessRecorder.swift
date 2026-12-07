#if os(macOS)
import AVFoundation
import Metal

/// Writes the host's frames to an H.264 MP4 with real-time timestamps: one
/// sample per drawn frame, stamped with the time it was drawn.
@MainActor
final class HeadlessRecorder {
    let url: URL
    let textureWidth: Int
    let textureHeight: Int
    private(set) var sampleCount = 0

    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let startTime = ProcessInfo.processInfo.systemUptime
    private var lastTime = CMTime.invalid
    private var failure: Error?

    /// `width`/`height` are the frame texture's; H.264 needs even sides, so an
    /// odd last row or column is left out.
    init(url: URL, width: Int, height: Int) throws {
        self.url = url
        textureWidth = width
        textureHeight = height
        let videoWidth = width & ~1, videoHeight = height & ~1
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: videoWidth,
            AVVideoHeightKey: videoHeight,
        ]
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
            throw HeadlessError.io("H.264 cannot encode \(videoWidth)x\(videoHeight)")
        }
        input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: videoWidth,
            kCVPixelBufferHeightKey as String: videoHeight,
        ])
        writer.add(input)
        guard writer.startWriting() else {
            throw HeadlessError.io("cannot record \(url.path): \(writer.error?.localizedDescription ?? "unknown error")")
        }
        writer.startSession(atSourceTime: .zero)
    }

    /// Appends `texture` (BGRA, GPU work finished) at the current time. A
    /// sample the encoder is not ready for is dropped; other failures are
    /// reported by `finish`.
    func append(_ texture: MTLTexture) {
        guard failure == nil else { return }
        guard texture.width == textureWidth, texture.height == textureHeight else {
            failure = HeadlessError.io("the frame size changed while recording")
            return
        }
        let time = CMTime(seconds: ProcessInfo.processInfo.systemUptime - startTime, preferredTimescale: 1_000_000)
        guard input.isReadyForMoreMediaData, !lastTime.isValid || time > lastTime else { return }
        guard let pool = adaptor.pixelBufferPool else {
            failure = writer.error ?? HeadlessError.io("no pixel buffer pool")
            return
        }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else {
            failure = HeadlessError.io("cannot allocate a video frame")
            return
        }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let base = CVPixelBufferGetBaseAddress(buffer) {
            texture.getBytes(base, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                             from: MTLRegionMake2D(0, 0, textureWidth & ~1, textureHeight & ~1), mipmapLevel: 0)
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        guard adaptor.append(buffer, withPresentationTime: time) else {
            failure = writer.error ?? HeadlessError.io("cannot append a video frame")
            return
        }
        lastTime = time
        sampleCount += 1
    }

    /// Finalises the file and returns its duration in seconds.
    func finish() async throws -> Double {
        input.markAsFinished()
        await writer.finishWriting()
        if let failure { throw failure }
        guard writer.status == .completed, sampleCount > 0 else {
            throw HeadlessError.io("recording \(url.lastPathComponent) failed: "
                + (writer.error?.localizedDescription ?? "no frames were written"))
        }
        return lastTime.seconds
    }
}
#endif
