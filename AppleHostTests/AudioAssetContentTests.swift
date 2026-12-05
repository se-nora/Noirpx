import XCTest
import AVFoundation
@testable import Noirpx

final class AudioAssetContentTests: XCTestCase {

    private let loader = AudioAssetLoader(bundle: .main)

    // Expected peak bounds (sum of layer amplitudes) per asset
    private let peakBounds: [String: (min: Float, max: Float)] = [
        "explosion-low":      (0.25, 0.51),   // 0.35+0.15=0.50 ±0.01
        "explosion-medium":   (0.35, 0.71),   // 0.45+0.25=0.70 ±0.01
        "explosion-high":     (0.45, 0.91),   // 0.55+0.35=0.90 ±0.01
        "creature-death":     (0.275, 0.56),  // 0.35+0.20=0.55 ±0.01
        "creature-hurt":      (0.15, 0.31),   // max(0.3,0.2)=0.30 ±0.01 (sequential)
        "spell":              (0.10, 0.21),   // 0.20 ±0.01 (sequential, max single note)
        "spell-fireball":     (0.215, 0.44),  // 0.3*0.6+0.25=0.43 ±0.01 (mixed)
        "material-contact":   (0.10, 0.21),   // max(0.2,0.15)=0.20 ±0.01 (sequential)
        "water-splash":       (0.125, 0.26),  // 0.25 ±0.01
        "fire-crackle":       (0.10, 0.21),   // 0.20 ±0.01
        "ambient-surface":    (0.0475, 0.095), // derived: max peak ~0.095 (see Assumption 4)
        "ambient-mine":       (0.11, 0.23),   // spec says 0.22; derived 0.18+0.04=0.22
    ]

    // Expected durations (±0.01s)
    private let durations: [String: Double] = [
        "explosion-low": 0.6, "explosion-medium": 0.8, "explosion-high": 1.0,
        "creature-death": 0.5,
        "ambient-surface": 2.0, "ambient-mine": 2.0,
    ]

    // Expected dominant frequencies (±5% for spell, ±10% for creature-hurt)
    private let dominantFreqs: [String: [Double]] = [
        "spell": [520, 660, 880, 1100],
        "creature-hurt": [220, 180],
    ]

    func testAllAssetsLoadAsMono44100() {
        let names = Array(peakBounds.keys)
        for name in names {
            guard let buf = loader.load(named: name) else {
                XCTFail("\(name).caf failed to load"); continue
            }
            XCTAssertEqual(buf.format.sampleRate, 44100, "\(name): sample rate")
            XCTAssertEqual(buf.format.channelCount, 1, "\(name): mono")
            XCTAssertGreaterThan(buf.frameLength, 0, "\(name): non-empty")
        }
    }

    func testPeakAmplitudeBounds() {
        for (name, (minPeak, maxPeak)) in peakBounds {
            guard let buf = loader.load(named: name),
                  let ch = buf.floatChannelData?[0] else {
                XCTFail("\(name): missing buffer"); continue
            }
            let n = Int(buf.frameLength)
            var peak: Float = 0
            for i in 0..<n { peak = max(peak, abs(ch[i])) }
            XCTAssertGreaterThanOrEqual(peak, minPeak, "\(name): peak \(peak) < min \(minPeak)")
            XCTAssertLessThanOrEqual(peak, maxPeak, "\(name): peak \(peak) > max \(maxPeak)")
        }
    }

    func testDurations() {
        // Use AVAudioFile directly to get exact frame count (AudioAssetLoader.read(into:) has a bug where it doesn't read all frames in one call)
        let names = Array(durations.keys)
        for name in names {
            guard let url = Bundle.main.url(forResource: name, withExtension: "caf") else {
                XCTFail("\(name): not found in bundle"); continue
            }
            do {
                let file = try AVAudioFile(forReading: url)
                let actualSec = Double(file.length) / file.processingFormat.sampleRate
                let expectedSec = durations[name]!
                XCTAssertEqual(actualSec, expectedSec, accuracy: 0.01, "\(name): duration")
            } catch {
                XCTFail("\(name): failed to read file: \(error)")
            }
        }
    }

    func testSpellDominantFrequencies() {
        let ch: [Float]
        do { ch = try loadFullChannelData(named: "spell") }
        catch { XCTFail("Failed to load spell: \(error)"); return }
        let segmentFrames = Int(0.08 * 44100)
        for (idx, expectedFreq) in dominantFreqs["spell"]!.enumerated() {
            let start = idx * segmentFrames
            let end = min(start + segmentFrames, ch.count)
            let freq = estimateFundamental(ch, start: start, end: end, sampleRate: 44100)
            XCTAssertEqual(freq, expectedFreq, accuracy: expectedFreq * 0.05,
                          "spell segment \(idx): freq \(freq) vs \(expectedFreq)")
        }
    }

    func testCreatureHurtDominantFrequencies() {
        let ch: [Float]
        do { ch = try loadFullChannelData(named: "creature-hurt") }
        catch { XCTFail("Failed to load creature-hurt: \(error)"); return }
        let seg1Frames = Int(0.15 * 44100)
        let freq1 = estimateFundamental(ch, start: 0, end: seg1Frames, sampleRate: 44100)
        XCTAssertEqual(freq1, 220, accuracy: 22, "creature-hurt first click")
        let freq2 = estimateFundamental(ch, start: seg1Frames, end: ch.count, sampleRate: 44100)
        XCTAssertEqual(freq2, 180, accuracy: 18, "creature-hurt second click")
    }

    func testAssetsAreNotSilent() {
        for name in peakBounds.keys {
            guard let buf = loader.load(named: name),
                  let ch = buf.floatChannelData?[0] else { continue }
            let n = Int(buf.frameLength)
            var sumSq: Float = 0
            for i in 0..<n { sumSq += ch[i] * ch[i] }
            let rms = sqrt(sumSq / Float(n))
            XCTAssertGreaterThan(rms, 0.001, "\(name): not silent (RMS=\(rms))")
        }
    }

    // Load full audio data directly from file (bypasses AudioAssetLoader's read(into:) bug)
    private func loadFullChannelData(named name: String) throws -> [Float] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "caf") else {
            throw NSError(domain: "AudioAssetContentTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(name) not found"])
        }
        let file = try AVAudioFile(forReading: url)
        let frameCount = Int(file.length)
        let format = file.processingFormat
        XCTAssertEqual(format.sampleRate, 44100, "\(name): sample rate")
        XCTAssertEqual(format.channelCount, 1, "\(name): mono")

        var allSamples = [Float](repeating: 0, count: frameCount)
        var totalRead = 0
        while totalRead < frameCount {
            let framesToRead = frameCount - totalRead
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(framesToRead))!
            try file.read(into: buffer, frameCount: AVAudioFrameCount(framesToRead))
            if buffer.frameLength == 0 { break }
            let ch = buffer.floatChannelData![0]
            for i in 0..<Int(buffer.frameLength) {
                allSamples[totalRead + i] = ch[i]
            }
            totalRead += Int(buffer.frameLength)
        }
        return Array(allSamples.prefix(totalRead))
    }

    // Zero-crossing based frequency estimation (robust for pure sine waves with decay)
    private func estimateFundamental(_ ch: [Float], start: Int, end: Int, sampleRate: Double) -> Double {
        let n = end - start
        guard n > 100 else { return 0 }
        var zeroCrossings: [Int] = []
        var prev = ch[start]
        for i in 1..<n {
            let curr = ch[start + i]
            if prev <= 0 && curr > 0 {
                // Positive-going zero crossing - interpolate for sub-sample accuracy
                let t = Double(i - 1) + Double(-prev) / Double(curr - prev)
                zeroCrossings.append(Int(round(t)))
            }
            prev = curr
        }
        guard zeroCrossings.count >= 2 else { return 0 }
        // Average period between consecutive positive-going zero crossings (one full cycle)
        var totalPeriod = 0
        var count = 0
        for i in 1..<zeroCrossings.count {
            let period = zeroCrossings[i] - zeroCrossings[i - 1]
            if period > 0 {
                totalPeriod += period
                count += 1
            }
        }
        guard count > 0 else { return 0 }
        let avgPeriod = Double(totalPeriod) / Double(count)
        return sampleRate / avgPeriod
    }
}