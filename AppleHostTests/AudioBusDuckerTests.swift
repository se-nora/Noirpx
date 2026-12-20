import XCTest
@testable import Noirpx

final class AudioBusDuckerTests: XCTestCase {

    // MARK: - Helpers

    private let duckedBuses: [AudioRouter.Bus] = [.music, .ambient, .voice]

    private func target(_ bus: AudioRouter.Bus) throws -> Float {
        try XCTUnwrap(BusDucker.profile(for: bus)).target
    }

    private func attackRate(_ bus: AudioRouter.Bus) throws -> Float {
        let profile = try XCTUnwrap(BusDucker.profile(for: bus))
        return (1 - profile.target) / Float(profile.attackSteps)
    }

    /// A ducker triggered once and stepped `steps` times.
    private func ducker(triggeredThenStepped steps: Int) -> BusDucker {
        var ducker = BusDucker()
        ducker.noteTrigger()
        for _ in 0..<steps { ducker.step() }
        return ducker
    }

    /// Step counts after which `noteTrigger()` is called, including a few
    /// retriggers during the release of the earlier ones.
    private let triggerSchedule: Set<Int> = [0, 10, 50, 75, 120, 121, 200, 260, 300]

    /// Gains of every bus after each step of 400 steps of `triggerSchedule`.
    private func scheduledGains() -> [[Float]] {
        var ducker = BusDucker()
        var gains: [[Float]] = []
        for count in 0...400 {
            if triggerSchedule.contains(count) { ducker.noteTrigger() }
            gains.append(AudioRouter.Bus.allCases.map { ducker.gain(for: $0) })
            ducker.step()
        }
        return gains
    }

    // MARK: - Rest and trigger

    func testFreshDuckerIsAtRestAtUnity() {
        let ducker = BusDucker()
        XCTAssertTrue(ducker.isAtRest)
        XCTAssertNil(ducker.age)
        for bus in AudioRouter.Bus.allCases {
            XCTAssertEqual(ducker.gain(for: bus), 1.0)
        }
        var stepped = ducker
        for _ in 0..<200 { stepped.step() }
        XCTAssertEqual(stepped, ducker, "steps without a trigger change nothing")
    }

    func testNoteTriggerMovesNoGain() {
        var ducker = BusDucker()
        ducker.noteTrigger()
        for bus in AudioRouter.Bus.allCases {
            XCTAssertEqual(ducker.gain(for: bus), 1.0)
        }
        XCTAssertFalse(ducker.isAtRest, "a trigger within idleSteps is not rest")
        XCTAssertEqual(ducker.age, 0)
    }

    // MARK: - Attack

    func testMusicReachesTargetExactlyAtStepThree() {
        var ducker = BusDucker()
        ducker.noteTrigger()
        ducker.step()
        XCTAssertEqual(ducker.gain(for: .music), 0.7333, accuracy: 1e-4)
        ducker.step()
        XCTAssertEqual(ducker.gain(for: .music), 0.4667, accuracy: 1e-4)
        XCTAssertGreaterThan(ducker.gain(for: .music), 0.2)
        ducker.step()
        XCTAssertEqual(ducker.gain(for: .music), 0.2)
        for step in 4...30 {
            ducker.step()
            XCTAssertEqual(ducker.gain(for: .music), 0.2, "music holds at step \(step)")
        }
    }

    func testAmbientReachesTargetExactlyAtStepSix() {
        var ducker = BusDucker()
        ducker.noteTrigger()
        for _ in 0..<5 { ducker.step() }
        XCTAssertGreaterThan(ducker.gain(for: .ambient), 0.5)
        ducker.step()
        XCTAssertEqual(ducker.gain(for: .ambient), 0.5)
    }

    func testVoiceReachesTargetExactlyAtStepTwelve() {
        var ducker = BusDucker()
        ducker.noteTrigger()
        for _ in 0..<11 { ducker.step() }
        XCTAssertGreaterThan(ducker.gain(for: .voice), 0.7)
        ducker.step()
        XCTAssertEqual(ducker.gain(for: .voice), 0.7)
    }

    // MARK: - Hold and release

    func testReleaseStartsAtStepThirtyOne() {
        var ducker = ducker(triggeredThenStepped: 12)
        for step in 13...30 {
            ducker.step()
            XCTAssertEqual(ducker.gain(for: .music), 0.2, "music holds at step \(step)")
            XCTAssertEqual(ducker.gain(for: .ambient), 0.5, "ambient holds at step \(step)")
            XCTAssertEqual(ducker.gain(for: .voice), 0.7, "voice holds at step \(step)")
        }
        ducker.step()
        XCTAssertEqual(ducker.gain(for: .music), 0.2133, accuracy: 1e-4)
        XCTAssertGreaterThan(ducker.gain(for: .ambient), 0.5)
        XCTAssertGreaterThan(ducker.gain(for: .voice), 0.7)
    }

    func testReleaseTotalsCountedFromStepThirty() {
        // The goal's "music back at 1.0 after 60 more steps" is read as 60
        // release moves counted from step 30: first move at step 31, 1.0 at
        // step 90 (ambient 150, voice 60).
        let music89 = ducker(triggeredThenStepped: 89).gain(for: .music)
        XCTAssertEqual(music89, 0.9867, accuracy: 1e-4)
        XCTAssertLessThan(music89, 1.0)
        XCTAssertEqual(ducker(triggeredThenStepped: 90).gain(for: .music), 1.0)

        XCTAssertLessThan(ducker(triggeredThenStepped: 149).gain(for: .ambient), 1.0)
        XCTAssertEqual(ducker(triggeredThenStepped: 150).gain(for: .ambient), 1.0)

        XCTAssertLessThan(ducker(triggeredThenStepped: 59).gain(for: .voice), 1.0)
        XCTAssertEqual(ducker(triggeredThenStepped: 60).gain(for: .voice), 1.0)
    }

    func testIsAtRestFlipsAtStepOneHundredFifty() {
        for steps in 0..<150 {
            XCTAssertFalse(ducker(triggeredThenStepped: steps).isAtRest, "not at rest after \(steps) steps")
        }
        for steps in 150...160 {
            XCTAssertTrue(ducker(triggeredThenStepped: steps).isAtRest, "at rest after \(steps) steps")
        }
    }

    // MARK: - Retrigger

    func testHoldsAtTargetUnderRetriggerEveryThirtySteps() {
        var ducker = BusDucker()
        ducker.noteTrigger()
        for count in 1...300 {
            ducker.step()
            if count >= 12 {
                XCTAssertEqual(ducker.gain(for: .music), 0.2, "music at step \(count)")
                XCTAssertEqual(ducker.gain(for: .ambient), 0.5, "ambient at step \(count)")
                XCTAssertEqual(ducker.gain(for: .voice), 0.7, "voice at step \(count)")
            }
            if count % 30 == 0 { ducker.noteTrigger() }
        }
    }

    func testRetriggerDuringReleaseContinuesFromCurrentGain() {
        var ducker = ducker(triggeredThenStepped: 70)
        let released = ducker.gain(for: .music)
        XCTAssertEqual(released, 0.7333, accuracy: 1e-4, "40 release moves into the music release")
        ducker.noteTrigger()
        XCTAssertEqual(ducker.gain(for: .music), released, "the trigger itself moves no gain")
        ducker.step()
        XCTAssertEqual(ducker.gain(for: .music), 0.4667, accuracy: 1e-4,
                       "the attack continues from the released gain, not from unity or the target")
    }

    // MARK: - Bounds and determinism

    func testPerStepChangeNeverExceedsAttackRate() throws {
        let gains = scheduledGains()
        XCTAssertEqual(gains.count, 401)
        for bus in duckedBuses {
            let column = try XCTUnwrap(AudioRouter.Bus.allCases.firstIndex(of: bus))
            let bound = try attackRate(bus) + 0.001
            for index in 1..<gains.count {
                let change = abs(gains[index][column] - gains[index - 1][column])
                XCTAssertLessThanOrEqual(change, bound, "\(bus) step \(index)")
            }
        }
    }

    func testGainsStayWithinTargetAndOne() throws {
        let gains = scheduledGains()
        for bus in duckedBuses {
            let column = try XCTUnwrap(AudioRouter.Bus.allCases.firstIndex(of: bus))
            let lowest = try target(bus)
            for (index, row) in gains.enumerated() {
                XCTAssertGreaterThanOrEqual(row[column], lowest, "\(bus) step \(index)")
                XCTAssertLessThanOrEqual(row[column], 1.0, "\(bus) step \(index)")
            }
        }
    }

    func testIdenticalSequencesGiveIdenticalGains() {
        XCTAssertEqual(scheduledGains(), scheduledGains())
    }

    func testSfxGainIsAlwaysOne() throws {
        XCTAssertNil(BusDucker.profile(for: .sfx))
        let sfxColumn = try XCTUnwrap(AudioRouter.Bus.allCases.firstIndex(of: .sfx))
        for row in scheduledGains() {
            XCTAssertEqual(row[sfxColumn], 1.0)
        }
        XCTAssertEqual(ducker(triggeredThenStepped: 20).gain(for: .sfx), 1.0)
    }

    // MARK: - Music hold

    /// Music gain after the first release move from the target.
    private let firstReleaseGain: Float = 0.2 + 0.8 / 60

    /// Checks an N-step hold: music at the target from step 3 through step N,
    /// the first release move at N+1, unity and rest at N+60.
    private func assertMusicHoldCurve(steps holdSteps: Int, file: StaticString = #filePath, line: UInt = #line) {
        var ducker = BusDucker()
        ducker.noteMusicHold(steps: holdSteps)
        XCTAssertEqual(ducker.musicHoldStepsRemaining, holdSteps, file: file, line: line)
        XCTAssertEqual(ducker.gain(for: .music), 1.0, "the hold itself moves no gain", file: file, line: line)
        for count in 1...(holdSteps + 60) {
            ducker.step()
            let gain = ducker.gain(for: .music)
            if (3...holdSteps).contains(count) {
                XCTAssertEqual(gain, 0.2, "music holds at step \(count)", file: file, line: line)
            }
            if count == holdSteps {
                XCTAssertEqual(ducker.musicHoldStepsRemaining, 0, file: file, line: line)
            }
            if count == holdSteps + 1 {
                XCTAssertEqual(gain, firstReleaseGain, accuracy: 1e-6, "first release move", file: file, line: line)
            }
            if count < holdSteps + 60 {
                XCTAssertFalse(ducker.isAtRest, "not at rest after \(count) steps", file: file, line: line)
            }
        }
        XCTAssertEqual(ducker.gain(for: .music), 1.0, file: file, line: line)
        XCTAssertTrue(ducker.isAtRest, file: file, line: line)
    }

    func testMusicHoldOf600StepsHoldsTheTargetThroughStep600ThenReleases() {
        assertMusicHoldCurve(steps: 600)
    }

    func testMusicHoldOf840StepsHoldsTheTargetThroughStep840ThenReleases() {
        assertMusicHoldCurve(steps: 840)
    }

    func testMusicHoldLeavesAmbientAndVoiceAtUnity() {
        var ducker = BusDucker()
        ducker.noteMusicHold(steps: 600)
        for count in 1...660 {
            ducker.step()
            XCTAssertEqual(ducker.gain(for: .ambient), 1.0, "ambient at step \(count)")
            XCTAssertEqual(ducker.gain(for: .voice), 1.0, "voice at step \(count)")
            XCTAssertEqual(ducker.gain(for: .sfx), 1.0, "sfx at step \(count)")
        }
        XCTAssertNil(ducker.age, "a hold is not a trigger")
    }

    func testEndMusicHoldReleasesOnTheNextStep() {
        var ducker = BusDucker()
        ducker.noteMusicHold(steps: 600)
        for _ in 0..<100 { ducker.step() }
        XCTAssertEqual(ducker.gain(for: .music), 0.2)
        ducker.endMusicHold()
        XCTAssertEqual(ducker.musicHoldStepsRemaining, 0)
        XCTAssertEqual(ducker.gain(for: .music), 0.2, "ending the hold moves no gain")
        ducker.step()
        XCTAssertEqual(ducker.gain(for: .music), firstReleaseGain, accuracy: 1e-6)
        for _ in 0..<59 { ducker.step() }
        XCTAssertEqual(ducker.gain(for: .music), 1.0)
        XCTAssertTrue(ducker.isAtRest)
    }

    func testExplosionDuringMusicHoldKeepsTheExplosionCurveOnAmbientAndVoice() {
        var held = BusDucker()
        held.noteMusicHold(steps: 600)
        for _ in 0..<100 { held.step() }
        held.noteTrigger()
        var triggered = BusDucker()
        triggered.noteTrigger()
        for count in 1...200 {
            held.step()
            triggered.step()
            XCTAssertEqual(held.gain(for: .ambient), triggered.gain(for: .ambient), "ambient at step \(count)")
            XCTAssertEqual(held.gain(for: .voice), triggered.gain(for: .voice), "voice at step \(count)")
            XCTAssertEqual(held.gain(for: .music), 0.2, "the hold keeps music ducked at step \(count)")
        }
        XCTAssertEqual(held.age, triggered.age)
    }

    func testMusicHoldKeepsTheDuckerAwake() {
        var ducker = BusDucker()
        ducker.noteMusicHold(steps: 600)
        XCTAssertFalse(ducker.isAtRest, "a hold not yet stepped is not rest")
        ducker.noteTrigger()
        for _ in 0..<150 { ducker.step() }
        XCTAssertTrue(self.ducker(triggeredThenStepped: 150).isAtRest, "a trigger alone rests after 150 steps")
        XCTAssertFalse(ducker.isAtRest, "the hold keeps the ducker awake past the trigger's rest")
        XCTAssertEqual(ducker.musicHoldStepsRemaining, 450)
    }

    // MARK: - Trigger set

    func testTriggersDuckingSetIsExplosionMediumAndHigh() {
        XCTAssertEqual(Set(AudioRouter.SoundID.allCases.filter(\.triggersDucking)),
                       [.explosionMedium, .explosionHigh])
    }
}
