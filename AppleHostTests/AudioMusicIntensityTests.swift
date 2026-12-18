import XCTest
@testable import Noirpx

final class AudioMusicIntensityTests: XCTestCase {

    // MARK: - Helpers

    /// Step counts after which `add(0.5)` is called, including a few adds
    /// during the fall of the earlier ones.
    private let addSchedule: Set<Int> = [0, 10, 50, 75, 120, 121, 200, 260, 300]

    /// Gain after each of `steps` steps of `addSchedule`, starting with the
    /// gain before the first step.
    private func scheduledGains(steps: Int = 800) -> [Float] {
        var intensity = MusicIntensity()
        var gains: [Float] = []
        for count in 0...steps {
            if addSchedule.contains(count) { intensity.add(0.5) }
            gains.append(intensity.gain)
            intensity.step()
        }
        return gains
    }

    /// An intensity that got `add(amount)` and then `steps` steps.
    private func intensity(added amount: Float, thenStepped steps: Int) -> MusicIntensity {
        var intensity = MusicIntensity()
        intensity.add(amount)
        for _ in 0..<steps { intensity.step() }
        return intensity
    }

    // MARK: - Rest and add

    func testFreshIntensityIsAtRestAndStepsChangeNothing() {
        let intensity = MusicIntensity()
        XCTAssertTrue(intensity.isAtRest)
        XCTAssertEqual(intensity.gain, 0)
        XCTAssertNil(intensity.stepsSinceAdd)
        var stepped = intensity
        for _ in 0..<200 { stepped.step() }
        XCTAssertEqual(stepped, intensity, "steps without an add change nothing")
    }

    func testAddZeroIsANoOp() {
        var fresh = MusicIntensity()
        fresh.add(0)
        XCTAssertEqual(fresh, MusicIntensity())

        var raised = intensity(added: 0.5, thenStepped: 40)
        let before = raised
        raised.add(0)
        XCTAssertEqual(raised, before, "a zero add neither raises the target nor restarts the hold")
    }

    // MARK: - Rise, hold, fall

    func testAddHalfReachesHalfExactlyAtStepFifteen() {
        var intensity = MusicIntensity()
        intensity.add(0.5)
        XCTAssertEqual(intensity.gain, 0, "add moves no gain")
        for step in 1...180 {
            intensity.step()
            XCTAssertLessThanOrEqual(intensity.gain, 0.5, "step \(step)")
            if step == 14 { XCTAssertLessThan(intensity.gain, 0.5) }
            if step == 15 { XCTAssertEqual(intensity.gain, 0.5) }
        }
    }

    func testHoldsThroughStepOneHundredEighty() {
        var intensity = MusicIntensity()
        intensity.add(0.5)
        for step in 1...180 {
            intensity.step()
            if step >= 15 { XCTAssertEqual(intensity.gain, 0.5, "step \(step)") }
        }
        intensity.step()
        XCTAssertLessThan(intensity.gain, 0.5, "step 181")
    }

    func testFallsToRestWithinThreeHundredStepsAfterHold() {
        var intensity = MusicIntensity()
        intensity.add(0.5)
        var previous: Float = 0
        for step in 1...480 {
            intensity.step()
            if step > 180 {
                XCTAssertEqual(previous - intensity.gain, 1.0 / 600.0, accuracy: 1e-6, "step \(step)")
            }
            if step == 479 { XCTAssertFalse(intensity.isAtRest) }
            previous = intensity.gain
        }
        XCTAssertEqual(intensity.gain, 0)
        XCTAssertTrue(intensity.isAtRest)
    }

    // MARK: - Clamp and re-add

    func testAddClampsAtOne() {
        var tripled = MusicIntensity()
        tripled.add(0.5)
        tripled.add(0.5)
        tripled.add(0.5)
        var huge = MusicIntensity()
        huge.add(5)
        for var intensity in [tripled, huge] {
            for step in 1...180 {
                intensity.step()
                if step >= 30 { XCTAssertEqual(intensity.gain, 1.0, "step \(step)") }
            }
            intensity.step()
            XCTAssertLessThan(intensity.gain, 1.0, "the hold ends after step 180")
        }
    }

    func testAddDuringFallRaisesFromCurrentTarget() {
        var intensity = intensity(added: 0.5, thenStepped: 330)
        XCTAssertEqual(intensity.gain, 0.25, "150 steps into the fall")
        intensity.add(0.5)
        for step in 1...180 {
            intensity.step()
            if step >= 15 { XCTAssertEqual(intensity.gain, 0.75, "step \(step)") }
        }
    }

    // MARK: - Step size and determinism

    func testPerStepRiseNeverExceedsOneThirtieth() {
        let gains = scheduledGains()
        for (earlier, later) in zip(gains, gains.dropFirst()) {
            XCTAssertLessThanOrEqual(abs(later - earlier), 1.0 / 30.0 + 1e-6)
        }
    }

    func testIdenticalSequencesGiveIdenticalGains() {
        XCTAssertEqual(scheduledGains(), scheduledGains())
    }

    // MARK: - Contribution table

    func testMusicIntensityContributionTable() {
        let expected: [AudioRouter.SoundID: Float] = [
            .explosionHigh: 0.5,
            .explosionMedium: 0.3,
            .creatureDeath: 0.3,
            .creatureHurt: 0.2,
        ]
        for soundID in AudioRouter.SoundID.allCases {
            XCTAssertEqual(soundID.musicIntensityContribution, expected[soundID] ?? 0, "\(soundID)")
        }
    }
}
