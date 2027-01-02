/// SimBenchmark command-line parsing. Pure, so the accepted flag combinations
/// are pinned by tests; `main.swift` is the only caller.

/// What one SimBenchmark invocation runs.
enum CommandLineMode: Equatable {
    /// The regular scenes, or only the warmed 10,000-cell motion workload with
    /// `--motion-10k`. `--digest` adds each scene's final digest line. The two
    /// flags combine. `--audio-sink` counts each scene's audio events.
    case scenes(motionOnly: Bool, printsDigests: Bool, audioSink: Bool)
    /// `--incremental`: one incremental-snapshot JSON line per scene. Exclusive.
    case incremental
    /// `--phased`: the dense scenes under the phased schedule on one, two and
    /// four workers. Combines only with `--audio-sink`, which counts each run's
    /// audio events.
    case phased(audioSink: Bool)
    /// `--streaming [--screenshots <dir>]`: the streamed-world descent and
    /// traverse, with PNG screenshots written into the directory when given.
    /// Exclusive of every other mode flag.
    case streaming(screenshotsDirectory: String?)
    /// `--streaming-priority`: the streamed-world descent under priority-driven
    /// residency. Exclusive of every other flag.
    case streamingPriority
    /// `--allocations`: heap allocations per tick for the regular scenes under
    /// phased on one and four workers. Combines only with
    /// `--audio-sink`, which attaches a counting sink to every run and appends
    /// `AUDIO_EVENTS=<n>` to each measured line.
    case allocations(audioSink: Bool)
    /// `--snapshot-churn`: chunk-array allocations per tick on the publish path
    /// of a cave and a streamed scene, checked against the budget. Exclusive of
    /// every other flag.
    case snapshotChurn
    /// `--snapshot-attribution`: heap bytes per tick of each window of the
    /// churn scenes' publish path, for information. Exclusive of every other
    /// flag.
    case snapshotAttribution
    /// `--thermal-idle`: phase changes, acting-cell peak and save size of an
    /// idle streamed run at two spots. Exclusive of every other flag.
    case thermalIdle
    /// `--tick-passes`: the `--phased` scenes on four workers, timed pass by
    /// pass with a counting audio sink always attached. Exclusive of every
    /// other flag, `--audio-sink` included.
    case tickPasses
    /// `--held-brush`: what a held material brush adds to a Cave Run tick, in
    /// instructions, per brush arm. Exclusive of every other flag,
    /// `--audio-sink` included.
    case heldBrush
    /// `--discovery-scan`: times and counts the host's material discovery scan
    /// against the loop it replaced. Exclusive of every other flag,
    /// `--audio-sink` included.
    case discoveryScan

    /// Parses the arguments after the program name. Mode flags may repeat;
    /// `--screenshots` takes the next argument as its directory and may appear
    /// once. The first unknown argument is rejected.
    static func parse(arguments: [String]) -> Result<CommandLineMode, CommandLineUsageError> {
        var printsDigests = false
        var motionOnly = false
        var incremental = false
        var phased = false
        var streaming = false
        var streamingPriority = false
        var screenshotsDirectory: String?
        var audioSink = false
        var allocations = false
        var snapshotChurn = false
        var snapshotAttribution = false
        var thermalIdle = false
        var tickPasses = false
        var heldBrush = false
        var discoveryScan = false
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
            case "--digest":
                printsDigests = true
            case "--motion-10k":
                motionOnly = true
            case "--incremental":
                incremental = true
            case "--phased":
                phased = true
            case "--streaming":
                streaming = true
            case "--streaming-priority":
                streamingPriority = true
            case "--screenshots":
                guard screenshotsDirectory == nil else {
                    return .failure(.duplicateScreenshotsDirectory)
                }
                guard index + 1 < arguments.count, !arguments[index + 1].hasPrefix("--") else {
                    return .failure(.missingScreenshotsDirectory)
                }
                index += 1
                screenshotsDirectory = arguments[index]
            case "--audio-sink":
                audioSink = true
            case "--allocations":
                allocations = true
            case "--snapshot-churn":
                snapshotChurn = true
            case "--snapshot-attribution":
                snapshotAttribution = true
            case "--thermal-idle":
                thermalIdle = true
            case "--tick-passes":
                tickPasses = true
            case "--held-brush":
                heldBrush = true
            case "--discovery-scan":
                discoveryScan = true
            default:
                return .failure(.unknownArgument(argument))
            }
            index += 1
        }
        if discoveryScan {
            guard arguments.allSatisfy({ $0 == "--discovery-scan" }) else {
                return .failure(.discoveryScanNotExclusive)
            }
            return .success(.discoveryScan)
        }
        if thermalIdle {
            guard !printsDigests, !motionOnly, !incremental, !phased, !streaming, !streamingPriority,
                  !audioSink, !allocations, !snapshotChurn, !snapshotAttribution, !tickPasses,
                  screenshotsDirectory == nil else {
                return .failure(.thermalIdleNotExclusive)
            }
            return .success(.thermalIdle)
        }
        if heldBrush {
            guard !printsDigests, !motionOnly, !incremental, !phased, !streaming, !streamingPriority,
                  !audioSink, !allocations, !snapshotChurn, !snapshotAttribution, !tickPasses,
                  screenshotsDirectory == nil else {
                return .failure(.heldBrushNotExclusive)
            }
            return .success(.heldBrush)
        }
        if tickPasses {
            guard !printsDigests, !motionOnly, !incremental, !phased, !streaming, !streamingPriority,
                  !audioSink, !allocations, !snapshotChurn, !snapshotAttribution,
                  screenshotsDirectory == nil else {
                return .failure(.tickPassesNotExclusive)
            }
            return .success(.tickPasses)
        }
        if snapshotAttribution {
            guard !printsDigests, !motionOnly, !incremental, !phased, !streaming, !streamingPriority,
                  !audioSink, !allocations, !snapshotChurn, screenshotsDirectory == nil else {
                return .failure(.snapshotAttributionNotExclusive)
            }
            return .success(.snapshotAttribution)
        }
        if snapshotChurn {
            guard !printsDigests, !motionOnly, !incremental, !phased, !streaming, !streamingPriority,
                  !audioSink, !allocations, screenshotsDirectory == nil else {
                return .failure(.snapshotChurnNotExclusive)
            }
            return .success(.snapshotChurn)
        }
        if allocations {
            guard !printsDigests, !motionOnly, !incremental, !phased, !streaming, !streamingPriority,
                  screenshotsDirectory == nil else {
                return .failure(.allocationsNotExclusive)
            }
            return .success(.allocations(audioSink: audioSink))
        }
        if audioSink && (incremental || streaming || streamingPriority) {
            return .failure(.audioSinkRequiresSceneMode)
        }
        if streamingPriority {
            guard !printsDigests, !motionOnly, !incremental, !phased, !streaming, screenshotsDirectory == nil else {
                return .failure(.streamingPriorityNotExclusive)
            }
            return .success(.streamingPriority)
        }
        if streaming {
            guard !printsDigests, !motionOnly, !incremental, !phased else {
                return .failure(.streamingNotExclusive)
            }
            return .success(.streaming(screenshotsDirectory: screenshotsDirectory))
        }
        guard screenshotsDirectory == nil else {
            return .failure(.screenshotsRequireStreaming)
        }
        if phased {
            guard !printsDigests, !motionOnly, !incremental else {
                return .failure(.phasedNotExclusive)
            }
            return .success(.phased(audioSink: audioSink))
        }
        guard incremental else {
            return .success(.scenes(motionOnly: motionOnly, printsDigests: printsDigests, audioSink: audioSink))
        }
        guard !printsDigests, !motionOnly else {
            return .failure(.incrementalNotExclusive)
        }
        return .success(.incremental)
    }
}

/// Why the arguments were rejected; SimBenchmark prints usage and exits 1.
enum CommandLineUsageError: Error, Equatable {
    case unknownArgument(String)
    /// `--incremental` combined with `--digest` or `--motion-10k`.
    case incrementalNotExclusive
    /// `--phased` combined with `--digest`, `--motion-10k` or `--incremental`.
    case phasedNotExclusive
    /// `--streaming` combined with any other mode flag.
    case streamingNotExclusive
    /// `--streaming-priority` combined with any other flag.
    case streamingPriorityNotExclusive
    /// `--screenshots` without `--streaming`.
    case screenshotsRequireStreaming
    /// `--screenshots` as the last argument or followed by another flag.
    case missingScreenshotsDirectory
    /// `--screenshots` given more than once.
    case duplicateScreenshotsDirectory
    /// `--audio-sink` combined with a mode that times no scenes (`--incremental`,
    /// `--streaming`, `--streaming-priority`).
    case audioSinkRequiresSceneMode
    /// `--allocations` combined with any flag other than `--audio-sink`.
    case allocationsNotExclusive
    /// `--snapshot-churn` combined with any other flag.
    case snapshotChurnNotExclusive
    /// `--snapshot-attribution` combined with any other flag.
    case snapshotAttributionNotExclusive
    /// `--thermal-idle` combined with any other flag.
    case thermalIdleNotExclusive
    /// `--tick-passes` combined with any other flag.
    case tickPassesNotExclusive
    /// `--held-brush` combined with any other flag.
    case heldBrushNotExclusive
    /// `--discovery-scan` combined with any other flag.
    case discoveryScanNotExclusive
}
