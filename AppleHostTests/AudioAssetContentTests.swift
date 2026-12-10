import XCTest
import AVFoundation
@testable import Noirpx

final class AudioAssetContentTests: XCTestCase {

    private let loader = AudioAssetLoader(bundle: .main)

    func testMaterialContactIsMono44100() {
        guard let buf = loader.load(named: "material-contact") else {
            XCTFail("material-contact.caf failed to load"); return
        }
        XCTAssertEqual(buf.format.sampleRate, 44100)
        XCTAssertEqual(buf.format.channelCount, 1)
        XCTAssertGreaterThan(buf.frameLength, 0)
    }

    func testMaterialContactPeakAndLevel() {
        guard let buf = loader.load(named: "material-contact"),
              let ch = buf.floatChannelData?[0] else {
            XCTFail("material-contact: missing buffer"); return
        }
        let n = Int(buf.frameLength)
        var peak: Float = 0
        var sumSq: Float = 0
        for i in 0..<n {
            peak = max(peak, abs(ch[i]))
            sumSq += ch[i] * ch[i]
        }
        // Two sequential clicks of amplitude 0.2 and 0.15.
        XCTAssertGreaterThanOrEqual(peak, 0.10, "peak \(peak)")
        XCTAssertLessThanOrEqual(peak, 0.21, "peak \(peak)")
        let rms = sqrt(sumSq / Float(n))
        XCTAssertGreaterThan(rms, 0.001, "not silent (RMS=\(rms))")
    }
}
