/// SimBenchmark command-line parsing. Pure, so the accepted flag combinations
/// are pinned by tests; `main.swift` is the only caller.

/// What one SimBenchmark invocation runs.
enum CommandLineMode: Equatable {
    /// The regular scenes, or only the warmed 10,000-cell motion workload with
    /// `--motion-10k`. `--digest` adds each scene's final digest line. The two
    /// flags combine.
    case scenes(motionOnly: Bool, printsDigests: Bool)
    /// `--incremental`: one incremental-snapshot JSON line per scene. Exclusive.
    case incremental
    /// `--phased`: the dense scenes under the scan schedule and the phased
    /// schedule on one and four workers. Exclusive.
    case phased

    /// Parses the arguments after the program name. Flags may repeat; the
    /// first unknown argument is rejected.
    static func parse(arguments: [String]) -> Result<CommandLineMode, CommandLineUsageError> {
        var printsDigests = false
        var motionOnly = false
        var incremental = false
        var phased = false
        for argument in arguments {
            switch argument {
            case "--digest":
                printsDigests = true
            case "--motion-10k":
                motionOnly = true
            case "--incremental":
                incremental = true
            case "--phased":
                phased = true
            default:
                return .failure(.unknownArgument(argument))
            }
        }
        if phased {
            guard !printsDigests, !motionOnly, !incremental else {
                return .failure(.phasedNotExclusive)
            }
            return .success(.phased)
        }
        guard incremental else {
            return .success(.scenes(motionOnly: motionOnly, printsDigests: printsDigests))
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
    /// `--phased` combined with any other flag.
    case phasedNotExclusive
}
