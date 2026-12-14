import AVFoundation

/// Changes the pitch of a short sound by resampling its whole buffer with
/// linear interpolation. A pure function of buffer and rate.
enum AudioRateResampler {
    static let rateRange: ClosedRange<Float> = 0.25...4.0

    /// A new buffer in the input's format holding `buffer` played `rate` times
    /// as fast: `floor(frameLength / rate)` frames, at least one. Nil for a
    /// rate outside `rateRange` or not finite, for a buffer that is empty or
    /// not float32, and when the output cannot be allocated.
    static func resample(_ buffer: AVAudioPCMBuffer, rate: Float) -> AVAudioPCMBuffer? {
        guard rate.isFinite, rateRange.contains(rate),
              buffer.format.commonFormat == .pcmFormatFloat32,
              buffer.frameLength > 0,
              let input = buffer.floatChannelData else { return nil }
        let inputFrames = Int(buffer.frameLength)
        let outputFrames = max(1, Int((Double(inputFrames) / Double(rate)).rounded(.down)))
        guard outputFrames <= Int(UInt32.max),
              let output = AVAudioPCMBuffer(pcmFormat: buffer.format,
                                            frameCapacity: AVAudioFrameCount(outputFrames)),
              let target = output.floatChannelData else { return nil }
        let lastIndex = inputFrames - 1
        for channel in 0..<Int(buffer.format.channelCount) {
            let source = input[channel]
            let destination = target[channel]
            for frame in 0..<outputFrames {
                // Multiplied, not accumulated, so the error does not grow.
                let position = Double(frame) * Double(rate)
                let index = Int(position)
                let sample: Float
                if index >= lastIndex {
                    sample = source[lastIndex * buffer.stride]
                } else {
                    let a = source[index * buffer.stride]
                    let b = source[(index + 1) * buffer.stride]
                    sample = a + (b - a) * Float(position - Double(index))
                }
                destination[frame * output.stride] = sample
            }
        }
        output.frameLength = AVAudioFrameCount(outputFrames)
        return output
    }
}
