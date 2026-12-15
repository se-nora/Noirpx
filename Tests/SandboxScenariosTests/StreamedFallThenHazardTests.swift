@testable import SandboxScenarios
@testable import SimulationCore
import GamePresentation
import XCTest

final class StreamedFallThenHazardTests: XCTestCase {
    private let scenario = SandboxScenario.streamedFallThenHazard
    /// The completed tick of the landing, as measured.
    private let landingTick = 185
    /// The fall distance of that landing in cells, as measured.
    private let fallDistance = 47
    /// The completed tick of the creature bite, as measured.
    private let biteTick = 358
    /// Hit points the bite takes.
    private let biteDamage = 6

    /// Health is untouched until the landing, drops by the fall damage on it,
    /// stays there until the creature's bite, drops by the bite, and the
    /// character is alive when the time box ends.
    func testFallThenBiteAtTheMeasuredTicks() throws {
        XCTAssertEqual(scenario.runKind, .streamed)
        XCTAssertTrue(scenario.showsPlayerHealth)
        let fallHealth = 100 - PlayerVitals.fallDamage(fallDistanceCells: fallDistance)
        XCTAssertTrue((25...200).contains(fallDistance))
        for number in [landingTick, fallDistance, biteTick] {
            XCTAssertTrue(scenario.durationRationale.contains(String(number)), "\(number)")
        }
        XCTAssertTrue(landingTick < biteTick && biteTick < scenario.durationTicks)

        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        while runner.tick < landingTick - 1 {
            try runner.step()
            XCTAssertEqual(runner.run.vitals.health, 100, "tick \(runner.tick)")
        }
        try runner.step()
        XCTAssertTrue(runner.run.character.landedThisTick)
        XCTAssertEqual(runner.run.character.lastLandingFallDistance, fallDistance)
        XCTAssertEqual(runner.run.vitals.lastDamageCause, .fallDamage)
        XCTAssertEqual(runner.run.vitals.health, fallHealth)

        while runner.tick < biteTick - 1 {
            try runner.step()
            XCTAssertEqual(runner.run.vitals.health, fallHealth, "tick \(runner.tick)")
        }
        try runner.step()
        XCTAssertEqual(runner.run.vitals.lastDamageCause, .contact)
        XCTAssertEqual(runner.run.vitals.health, fallHealth - biteDamage)

        while !runner.isFinished {
            try runner.step()
        }
        XCTAssertEqual(runner.run.vitals.outcome, .playing)
        XCTAssertEqual(runner.run.vitals.health, fallHealth - biteDamage)
    }

    func testTimeBoxIsTheBitePlusTheHold() {
        XCTAssertEqual(scenario.durationTicks, biteTick + 30)
        XCTAssertTrue(SandboxCatalog.all.contains { $0.id == scenario.id })
    }

    func testFingerprintIsRecorded() throws {
        let path = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ScenarioFingerprints/\(scenario.id).txt").path
        XCTAssertTrue(FileManager.default.fileExists(atPath: path), path)
    }

    func testTwoFreshRunnersEndEqual() throws {
        var first = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var second = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        while !first.isFinished {
            try first.step()
            try second.step()
            XCTAssertEqual(first.run.stateDigest, second.run.stateDigest, "tick \(first.tick)")
        }
        XCTAssertEqual(first.run.vitals, second.run.vitals)
        XCTAssertEqual(first.fingerprint, second.fingerprint)
    }
}
