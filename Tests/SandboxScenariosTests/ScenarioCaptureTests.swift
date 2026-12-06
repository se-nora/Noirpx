@testable import CaptureComparison
import Foundation
import GamePresentation
import SandboxScenarios
import SimulationCore
import XCTest

final class ScenarioCaptureTests: XCTestCase {
    private var outDirectory: String { NSTemporaryDirectory() }

    private func assertParseFails(_ arguments: [String], _ expected: ScenarioCommandError,
                                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try ScenarioCommand.parse(arguments), file: file, line: line) { error in
            XCTAssertEqual(error as? ScenarioCommandError, expected, file: file, line: line)
            XCTAssertFalse(String(describing: error).isEmpty, file: file, line: line)
        }
    }

    // MARK: - Argument parsing

    /// Without a scenario flag the legacy `--ref` capture path runs unchanged.
    func testLegacyArgumentsAreNotAScenarioCommand() throws {
        XCTAssertNil(try ScenarioCommand.parse([]))
        XCTAssertNil(try ScenarioCommand.parse(["--ref", "main", "--ticks", "30", "--world-type", "cave", "--out", "x.mp4"]))
    }

    func testListParses() throws {
        XCTAssertEqual(try ScenarioCommand.parse(["--list-scenarios"]), .list)
        assertParseFails(["--list-scenarios", "--width", "100"], .listTakesNoArguments)
        assertParseFails(["--list-scenarios", "--scenario", "lava-meets-water"], .conflictingModes)
    }

    func testRenderParsesWithDefaultsAndExplicitSize() throws {
        let out = outDirectory + "/x.mp4"
        XCTAssertEqual(try ScenarioCommand.parse(["--scenario", "lava-meets-water", "--out", out]),
                       .render(id: "lava-meets-water", outPath: out, width: 800, height: 450))
        XCTAssertEqual(try ScenarioCommand.parse(["--out", out, "--height", "180", "--scenario", "a", "--width", "320"]),
                       .render(id: "a", outPath: out, width: 320, height: 180))
    }

    func testMissingScenarioIdRejected() {
        assertParseFails(["--scenario"], .missingScenarioId)
        assertParseFails(["--scenario", "--out", outDirectory + "/x.mp4"], .missingScenarioId)
    }

    func testScenarioWithRefRejected() {
        assertParseFails(["--scenario", "lava-meets-water", "--out", outDirectory + "/x.mp4", "--ref", "main"], .scenarioWithRef)
        assertParseFails(["--ref", "main", "--scenario", "lava-meets-water"], .scenarioWithRef)
    }

    func testOutValidated() {
        assertParseFails(["--scenario", "a"], .missingOut)
        assertParseFails(["--scenario", "a", "--out"], .missingOut)
        assertParseFails(["--scenario", "a", "--out", outDirectory + "/x.png"], .outNotMP4(outDirectory + "/x.png"))
        let missing = outDirectory + "/no-such-directory-\(UUID().uuidString)"
        assertParseFails(["--scenario", "a", "--out", missing + "/x.mp4"], .outDirectoryMissing(missing))
    }

    func testSizeAndUnknownArgumentsRejected() {
        let out = outDirectory + "/x.mp4"
        assertParseFails(["--scenario", "a", "--out", out, "--width", "321"], .invalidSize("--width", "321"))
        assertParseFails(["--scenario", "a", "--out", out, "--height", "0"], .invalidSize("--height", "0"))
        assertParseFails(["--scenario", "a", "--out", out, "--height", "-2"], .invalidSize("--height", "-2"))
        assertParseFails(["--scenario", "a", "--out", out, "--width"], .invalidSize("--width", nil))
        assertParseFails(["--scenario", "a", "--out", out, "--ticks", "30"], .unknownArgument("--ticks"))
        assertParseFails(["--scenario", "a", "--out", out, "--scenario", "b"], .repeatedArgument("--scenario"))
    }

    /// An unknown id fails before ffmpeg starts, so no output file appears.
    func testUnknownScenarioFailsWithoutCreatingAFile() throws {
        let out = outDirectory + "/unknown-\(UUID().uuidString).mp4"
        let command = try XCTUnwrap(ScenarioCommand.parse(["--scenario", "no-such-scenario", "--out", out]))
        XCTAssertThrowsError(try command.execute()) { error in
            XCTAssertEqual(error as? ScenarioCommandError, .unknownScenario("no-such-scenario"))
            XCTAssertTrue(String(describing: error).contains("--list-scenarios"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: out))
    }

    // MARK: - Render

    /// Renders every catalog scenario into a counting sink: exactly
    /// ceil(durationTicks / 2) frames of the requested size, a caption band
    /// with white text, and a final digest equal to a plain runner's at two
    /// output sizes (rendering only reads state). Frames are not retained.
    func testRenderStreamsCeilHalfDurationFramesAndKeepsTheDigest() throws {
        for scenario in SandboxCatalog.all {
            var plain = try SandboxRunner(scenario: scenario)
            while !plain.isFinished { try plain.step() }

            var frames = 0
            var captionHasWhite = false
            let small = try ScenarioRender.render(scenario, width: 160, height: 90) { frame in
                XCTAssertEqual(frame.count, 160 * 90 * 4)
                if frames == 0 {
                    for y in 0..<20 {
                        for x in 0..<160 {
                            let i = (y * 160 + x) * 4
                            if frame[i] == 255 && frame[i + 1] == 255 && frame[i + 2] == 255 { captionHasWhite = true }
                        }
                    }
                }
                frames += 1
            }
            XCTAssertEqual(frames, (scenario.durationTicks + 1) / 2, scenario.id)
            XCTAssertEqual(small.frameCount, frames, scenario.id)
            XCTAssertTrue(captionHasWhite, "\(scenario.id): caption text is drawn")
            XCTAssertEqual(small.finalSessionDigest, plain.run.sessionDigest, scenario.id)

            let large = try ScenarioRender.render(scenario, width: 320, height: 180) { _ in }
            XCTAssertEqual(large.finalSessionDigest, plain.run.sessionDigest, scenario.id)
        }
    }

    func testOddAndSingleTickDurationsEndOnTheFinalFrame() throws {
        for (ticks, expected) in [(1, 1), (2, 1), (5, 3)] {
            let result = try ScenarioRender.render(SandboxFixture.scenario(durationTicks: ticks), width: 64, height: 64) { _ in }
            XCTAssertEqual(result.frameCount, expected, "\(ticks) ticks")
        }
    }

    func testCaptionFallsBackToScaleOneWhenTooWide() {
        let title = String(repeating: "W", count: 48)
        let narrow = ScenarioRender.captionList(title: title, width: 320, height: 180)
        let wide = ScenarioRender.captionList(title: title, width: 800, height: 450)
        func scale(_ list: DisplayList) -> Int? {
            for item in list.items {
                if case .text(_, let runs, _) = item { return runs.first?.scale }
            }
            return nil
        }
        XCTAssertEqual(scale(narrow), 1)
        XCTAssertEqual(scale(wide), 2)
    }
}
