import XCTest
@testable import Noirpx

final class VocalPitchVariationTests: XCTestCase {

    private let minRate = powf(2.0, -1.0/12.0)
    private let maxRate = powf(2.0, 1.0/12.0)

    /// Same inputs must yield exactly the same rate.
    func testDeterminism() {
        let id: UInt64 = 12345
        let tick: UInt64 = 987654
        let r1 = VocalPitchVariation.vocalRate(creatureId: id, tick: tick, isDeath: false)
        let r2 = VocalPitchVariation.vocalRate(creatureId: id, tick: tick, isDeath: false)
        XCTAssertEqual(r1, r2, "vocalRate must be deterministic for identical inputs")
    }

    /// 10,000 distinct (creatureId, tick, isDeath) all land inside the semitone range.
    func testRange() {
        for i in 0..<10_000 {
            let creatureId = UInt64(i * 3 + 7)
            let tick = UInt64(i * 5 + 11)
            let isDeath = (i & 1) == 1
            let rate = VocalPitchVariation.vocalRate(creatureId: creatureId, tick: tick, isDeath: isDeath)
            XCTAssertGreaterThanOrEqual(rate, minRate, "rate \(rate) below min at index \(i)")
            XCTAssertLessThanOrEqual(rate, maxRate, "rate \(rate) above max at index \(i)")
        }
    }

    /// 10,000 distinct inputs produce more than one distinct value.
    func testDiversity() {
        var seen = Set<Float>()
        for i in 0..<10_000 {
            let creatureId = UInt64(i * 7 + 13)
            let tick = UInt64(i * 11 + 17)
            let isDeath = (i & 2) != 0
            let rate = VocalPitchVariation.vocalRate(creatureId: creatureId, tick: tick, isDeath: isDeath)
            seen.insert(rate)
        }
        XCTAssertGreaterThan(seen.count, 1, "vocalRate must produce more than one distinct value across varied inputs")
    }

    /// Same creatureId and tick, different isDeath flag → different rates.
    func testDeathVsHurtDiffers() {
        let id: UInt64 = 42
        let tick: UInt64 = 1000
        let hurtRate = VocalPitchVariation.vocalRate(creatureId: id, tick: tick, isDeath: false)
        let deathRate = VocalPitchVariation.vocalRate(creatureId: id, tick: tick, isDeath: true)
        XCTAssertNotEqual(hurtRate, deathRate, "death and hurt must yield different rates for the same creature/tick")
    }
}
