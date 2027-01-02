/// Unit tests for SimBenchmark's command-line mode selection.
import XCTest
@testable import SimBenchmark

final class SimBenchmarkCommandLineModeTests: XCTestCase {
    func testSceneFlagsCombineIntoSceneModes() {
        let cases: [(arguments: [String], motionOnly: Bool, printsDigests: Bool, audioSink: Bool)] = [
            ([], false, false, false),
            (["--digest"], false, true, false),
            (["--motion-10k"], true, false, false),
            (["--digest", "--motion-10k"], true, true, false),
            (["--motion-10k", "--digest"], true, true, false),
            (["--audio-sink"], false, false, true),
            (["--audio-sink", "--digest", "--motion-10k"], true, true, true),
            (["--motion-10k", "--audio-sink"], true, false, true),
        ]
        for testCase in cases {
            XCTAssertEqual(CommandLineMode.parse(arguments: testCase.arguments),
                           .success(.scenes(motionOnly: testCase.motionOnly, printsDigests: testCase.printsDigests,
                                            audioSink: testCase.audioSink)),
                           "arguments \(testCase.arguments)")
        }
    }

    func testAudioSinkOutsideSceneModesIsRejected() {
        for other in ["--incremental", "--streaming", "--streaming-priority"] {
            for arguments in [["--audio-sink", other], [other, "--audio-sink"]] {
                XCTAssertEqual(CommandLineMode.parse(arguments: arguments), .failure(.audioSinkRequiresSceneMode),
                               "arguments \(arguments)")
            }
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
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--phased"]), .success(.phased(audioSink: false)))
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--phased", "--phased"]),
                       .success(.phased(audioSink: false)))
    }

    func testPhasedAcceptsAudioSinkInEitherOrder() {
        for arguments in [["--phased", "--audio-sink"], ["--audio-sink", "--phased"]] {
            XCTAssertEqual(CommandLineMode.parse(arguments: arguments), .success(.phased(audioSink: true)),
                           "arguments \(arguments)")
        }
    }

    func testPhasedWithAudioSinkStillRejectsDigest() {
        for arguments in [["--phased", "--audio-sink", "--digest"], ["--digest", "--audio-sink", "--phased"]] {
            XCTAssertEqual(CommandLineMode.parse(arguments: arguments), .failure(.phasedNotExclusive),
                           "arguments \(arguments)")
        }
    }

    func testPhasedCombinedWithSceneOrIncrementalFlagIsRejected() {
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

    func testAllocationsAloneParses() {
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--allocations"]), .success(.allocations(audioSink: false)))
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--allocations", "--allocations"]),
                       .success(.allocations(audioSink: false)))
    }

    func testAllocationsAcceptsAudioSinkInEitherOrder() {
        for arguments in [["--allocations", "--audio-sink"], ["--audio-sink", "--allocations"],
                          ["--allocations", "--audio-sink", "--audio-sink"]] {
            XCTAssertEqual(CommandLineMode.parse(arguments: arguments), .success(.allocations(audioSink: true)),
                           "arguments \(arguments)")
        }
    }

    /// Every flag except `--audio-sink`, which `--allocations` accepts.
    private static let flagsRejectedByAllocations = [
        ["--digest"], ["--motion-10k"], ["--incremental"], ["--phased"], ["--streaming"],
        ["--streaming-priority"], ["--screenshots", "d"],
    ]

    func testAllocationsCombinedWithAnyOtherFlagIsRejected() {
        XCTAssertEqual(Self.flagsRejectedByAllocations.count, 7)
        for other in Self.flagsRejectedByAllocations {
            for arguments in [["--allocations"] + other, other + ["--allocations"]] {
                XCTAssertEqual(CommandLineMode.parse(arguments: arguments), .failure(.allocationsNotExclusive),
                               "arguments \(arguments)")
            }
        }
    }

    func testAllocationsWithAudioSinkStillRejectsOtherFlags() {
        for other in Self.flagsRejectedByAllocations {
            for arguments in [["--allocations", "--audio-sink"] + other, other + ["--audio-sink", "--allocations"]] {
                XCTAssertEqual(CommandLineMode.parse(arguments: arguments), .failure(.allocationsNotExclusive),
                               "arguments \(arguments)")
            }
        }
    }

    func testSnapshotChurnAloneParses() {
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--snapshot-churn"]), .success(.snapshotChurn))
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--snapshot-churn", "--snapshot-churn"]),
                       .success(.snapshotChurn))
    }

    func testSnapshotChurnCombinedWithAnyOtherFlagIsRejected() {
        let others = [["--digest"], ["--motion-10k"], ["--incremental"], ["--phased"], ["--streaming"],
                      ["--streaming-priority"], ["--allocations"], ["--audio-sink"], ["--screenshots", "d"]]
        for other in others {
            for arguments in [["--snapshot-churn"] + other, other + ["--snapshot-churn"]] {
                XCTAssertEqual(CommandLineMode.parse(arguments: arguments), .failure(.snapshotChurnNotExclusive),
                               "arguments \(arguments)")
            }
        }
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--snapshot-churn", "--allocations", "--audio-sink"]),
                       .failure(.snapshotChurnNotExclusive))
    }

    func testSnapshotAttributionAloneParses() {
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--snapshot-attribution"]), .success(.snapshotAttribution))
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--snapshot-attribution", "--snapshot-attribution"]),
                       .success(.snapshotAttribution))
    }

    func testSnapshotAttributionCombinedWithAnyOtherFlagIsRejected() {
        let others = [["--digest"], ["--motion-10k"], ["--incremental"], ["--phased"], ["--streaming"],
                      ["--streaming-priority"], ["--allocations"], ["--audio-sink"], ["--snapshot-churn"],
                      ["--screenshots", "d"]]
        for other in others {
            for arguments in [["--snapshot-attribution"] + other, other + ["--snapshot-attribution"]] {
                XCTAssertEqual(CommandLineMode.parse(arguments: arguments),
                               .failure(.snapshotAttributionNotExclusive), "arguments \(arguments)")
            }
        }
    }

    func testThermalIdleAloneParses() {
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--thermal-idle"]), .success(.thermalIdle))
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--thermal-idle", "--thermal-idle"]), .success(.thermalIdle))
    }

    func testThermalIdleCombinedWithAnyOtherFlagIsRejected() {
        let others = [["--digest"], ["--motion-10k"], ["--incremental"], ["--phased"], ["--streaming"],
                      ["--streaming-priority"], ["--allocations"], ["--audio-sink"], ["--snapshot-churn"],
                      ["--snapshot-attribution"], ["--tick-passes"], ["--screenshots", "d"]]
        for other in others {
            for arguments in [["--thermal-idle"] + other, other + ["--thermal-idle"]] {
                XCTAssertEqual(CommandLineMode.parse(arguments: arguments),
                               .failure(.thermalIdleNotExclusive), "arguments \(arguments)")
            }
        }
    }

    func testTickPassesAloneParses() {
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--tick-passes"]), .success(.tickPasses))
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--tick-passes", "--tick-passes"]), .success(.tickPasses))
    }

    func testTickPassesCombinedWithAnyOtherFlagIsRejected() {
        let others = [["--digest"], ["--motion-10k"], ["--incremental"], ["--phased"], ["--streaming"],
                      ["--streaming-priority"], ["--allocations"], ["--audio-sink"], ["--snapshot-churn"],
                      ["--snapshot-attribution"], ["--screenshots", "d"]]
        for other in others {
            for arguments in [["--tick-passes"] + other, other + ["--tick-passes"]] {
                XCTAssertEqual(CommandLineMode.parse(arguments: arguments),
                               .failure(.tickPassesNotExclusive), "arguments \(arguments)")
            }
        }
    }

    func testHeldBrushAloneParses() {
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--held-brush"]), .success(.heldBrush))
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--held-brush", "--held-brush"]), .success(.heldBrush))
    }

    func testHeldBrushCombinedWithAnyOtherFlagIsRejected() {
        let others = [["--digest"], ["--motion-10k"], ["--incremental"], ["--phased"], ["--streaming"],
                      ["--streaming-priority"], ["--allocations"], ["--audio-sink"], ["--snapshot-churn"],
                      ["--snapshot-attribution"], ["--tick-passes"], ["--screenshots", "d"]]
        for other in others {
            for arguments in [["--held-brush"] + other, other + ["--held-brush"]] {
                XCTAssertEqual(CommandLineMode.parse(arguments: arguments),
                               .failure(.heldBrushNotExclusive), "arguments \(arguments)")
            }
        }
    }

    func testDiscoveryScanAloneParses() {
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--discovery-scan"]), .success(.discoveryScan))
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--discovery-scan", "--discovery-scan"]),
                       .success(.discoveryScan))
    }

    func testDiscoveryScanCombinedWithAnyOtherFlagIsRejected() {
        let others = [["--digest"], ["--motion-10k"], ["--incremental"], ["--phased"], ["--streaming"],
                      ["--streaming-priority"], ["--allocations"], ["--audio-sink"], ["--snapshot-churn"],
                      ["--snapshot-attribution"], ["--thermal-idle"], ["--tick-passes"], ["--held-brush"],
                      ["--screenshots", "d"]]
        for other in others {
            for arguments in [["--discovery-scan"] + other, other + ["--discovery-scan"]] {
                XCTAssertEqual(CommandLineMode.parse(arguments: arguments),
                               .failure(.discoveryScanNotExclusive), "arguments \(arguments)")
            }
        }
    }
}
