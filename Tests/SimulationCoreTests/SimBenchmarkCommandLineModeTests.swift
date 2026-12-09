/// Unit tests for SimBenchmark's command-line mode selection.
import XCTest
@testable import SimBenchmark

final class SimBenchmarkCommandLineModeTests: XCTestCase {
    func testSceneFlagsCombineIntoSceneModes() {
        let cases: [(arguments: [String], motionOnly: Bool, printsDigests: Bool)] = [
            ([], false, false),
            (["--digest"], false, true),
            (["--motion-10k"], true, false),
            (["--digest", "--motion-10k"], true, true),
            (["--motion-10k", "--digest"], true, true),
        ]
        for testCase in cases {
            XCTAssertEqual(CommandLineMode.parse(arguments: testCase.arguments),
                           .success(.scenes(motionOnly: testCase.motionOnly, printsDigests: testCase.printsDigests, audioSink: false)),
                           "arguments \(testCase.arguments)")
        }
    }

    func testIncrementalAloneSelectsIncrementalMode() {
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--incremental"]), .success(.incremental))
    }

    func testIncrementalCombinedWithSceneFlagIsRejected() {
        for arguments in [["--incremental", "--digest"], ["--digest", "--incremental"],
                          ["--incremental", "--motion-10k"], ["--motion-10k", "--incremental"]] {
            XCTAssertEqual(CommandLineMode.parse(arguments: arguments), .failure(.incrementalNotExclusive),
                           "arguments \(arguments)")
        }
    }

    func testPhasedAloneSelectsPhasedMode() {
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--phased"]), .success(.phased))
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--phased", "--phased"]), .success(.phased))
    }

    func testPhasedCombinedWithAnyOtherFlagIsRejected() {
        for other in ["--digest", "--motion-10k", "--incremental"] {
            for arguments in [["--phased", other], [other, "--phased"]] {
                XCTAssertEqual(CommandLineMode.parse(arguments: arguments), .failure(.phasedNotExclusive),
                               "arguments \(arguments)")
            }
        }
    }

    func testStreamingAloneSelectsStreamingMode() {
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--streaming"]),
                       .success(.streaming(screenshotsDirectory: nil)))
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--streaming", "--streaming"]),
                       .success(.streaming(screenshotsDirectory: nil)))
    }

    func testStreamingWithScreenshotsDirectoryInEitherOrder() {
        for arguments in [["--streaming", "--screenshots", ".goal/shots"], ["--screenshots", ".goal/shots", "--streaming"]] {
            XCTAssertEqual(CommandLineMode.parse(arguments: arguments),
                           .success(.streaming(screenshotsDirectory: ".goal/shots")), "arguments \(arguments)")
        }
    }

    func testScreenshotsWithoutStreamingIsRejected() {
        for arguments in [["--screenshots", "dir"], ["--digest", "--screenshots", "dir"]] {
            XCTAssertEqual(CommandLineMode.parse(arguments: arguments), .failure(.screenshotsRequireStreaming),
                           "arguments \(arguments)")
        }
    }

    func testScreenshotsWithoutValueIsRejected() {
        for arguments in [["--streaming", "--screenshots"], ["--screenshots", "--streaming"]] {
            XCTAssertEqual(CommandLineMode.parse(arguments: arguments), .failure(.missingScreenshotsDirectory),
                           "arguments \(arguments)")
        }
    }

    func testDuplicateScreenshotsIsRejected() {
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--streaming", "--screenshots", "a", "--screenshots", "b"]),
                       .failure(.duplicateScreenshotsDirectory))
    }

    func testStreamingCombinedWithAnyOtherModeIsRejected() {
        for other in ["--digest", "--motion-10k", "--incremental", "--phased"] {
            for arguments in [["--streaming", other], [other, "--streaming"]] {
                XCTAssertEqual(CommandLineMode.parse(arguments: arguments), .failure(.streamingNotExclusive),
                               "arguments \(arguments)")
            }
        }
    }

    func testUnknownArgumentIsRejected() {
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--bogus"]), .failure(.unknownArgument("--bogus")))
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--digest", "--bogus"]),
                       .failure(.unknownArgument("--bogus")))
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--incremental", "extra"]),
                       .failure(.unknownArgument("extra")))
    }
}
