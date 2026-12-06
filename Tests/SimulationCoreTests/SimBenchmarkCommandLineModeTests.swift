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
                           .success(.scenes(motionOnly: testCase.motionOnly, printsDigests: testCase.printsDigests)),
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

    func testUnknownArgumentIsRejected() {
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--bogus"]), .failure(.unknownArgument("--bogus")))
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--digest", "--bogus"]),
                       .failure(.unknownArgument("--bogus")))
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--incremental", "extra"]),
                       .failure(.unknownArgument("extra")))
    }
}
