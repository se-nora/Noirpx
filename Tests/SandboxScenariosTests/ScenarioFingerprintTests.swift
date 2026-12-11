@testable import CaptureComparison
@testable import SandboxScenarios
import Foundation
import GamePresentation
import XCTest

/// The committed fingerprints match the code, which lets the merge report find
/// changed end states from `git diff` alone, without running the old version.
final class ScenarioFingerprintTests: XCTestCase {
    private let committed = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("ScenarioFingerprints", isDirectory: true)
    private let howToRecord = "if the change is intended, run: "
        + "swift run -c release CaptureComparison --record-fingerprints Tests/ScenarioFingerprints"

    func testCommittedFingerprintsMatchEveryCatalogScenario() throws {
        for scenario in SandboxCatalog.all {
            let url = committed.appendingPathComponent("\(scenario.id).txt")
            let recorded = try? String(contentsOf: url, encoding: .utf8)
            let actual = try scenario.endStateFingerprint(streamedResidency: StreamedRunCamera())
            XCTAssertEqual(recorded, actual + "\n", "end state of \(scenario.id); \(howToRecord)")
        }
    }

    func testNoFingerprintOutlivesItsScenario() throws {
        let files = try FileManager.default.contentsOfDirectory(atPath: committed.path)
            .filter { !$0.hasPrefix(".") }
        XCTAssertEqual(Set(files), Set(SandboxCatalog.all.map { "\($0.id).txt" }), howToRecord)
    }

    func testFingerprintFollowsStateTheMaterialDigestLeavesOut() throws {
        let base = SandboxScenario.lavaMeetsWater
        let cave = try XCTUnwrap(base.cave)
        let player = cave.layout.player
        let moved = SandboxScenario(
            id: base.id, title: base.title, summary: base.summary,
            durationTicks: base.durationTicks, durationRationale: base.durationRationale,
            worldWidth: cave.worldWidth, worldHeight: cave.worldHeight, seed: base.seed,
            layout: SandboxLayout(shapes: cave.layout.shapes,
                                  player: .init(x: player.x + 1, y: player.y),
                                  creatures: cave.layout.creatures, spells: cave.layout.spells),
            inputs: base.inputs, camera: cave.camera)
        let first = try SandboxRunner(scenario: base)
        let second = try SandboxRunner(scenario: moved)
        XCTAssertEqual(first.run.sessionDigest, second.run.sessionDigest)
        XCTAssertNotEqual(first.fingerprint, second.fingerprint)
        XCTAssertEqual(first.fingerprint, try SandboxRunner(scenario: base).fingerprint)
    }

    func testRecorderWritesStaleRemovesAndSparesOtherFiles() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("fingerprints-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try "0123456789abcdef\n".write(to: directory.appendingPathComponent("retired.txt"),
                                       atomically: true, encoding: .utf8)
        try "keep me\n".write(to: directory.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)

        let scenarios = [SandboxScenario.explosionFlash]
        XCTAssertEqual(try FingerprintRecorder.record(into: directory.path, scenarios: scenarios),
                       ["explosion-flash.txt", "retired.txt"])
        XCTAssertEqual(try FingerprintRecorder.record(into: directory.path, scenarios: scenarios), [])
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: directory.path)),
                       ["explosion-flash.txt", "notes.txt"])
        XCTAssertThrowsError(try FingerprintRecorder.record(into: directory.path + "/missing", scenarios: scenarios))
    }

    func testRecordCommandParsesExactlyOneDirectory() throws {
        XCTAssertEqual(try ScenarioCommand.parse(["--record-fingerprints", "dir"]), .recordFingerprints(directory: "dir"))
        for arguments in [["--record-fingerprints"], ["--record-fingerprints", "--out"],
                          ["--record-fingerprints", "dir", "--scenario"]] {
            XCTAssertThrowsError(try ScenarioCommand.parse(arguments))
        }
    }
}
