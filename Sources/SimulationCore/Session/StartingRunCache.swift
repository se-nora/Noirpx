import Synchronization

/// Keeps the most recently used new cave runs, so that asking for the same
/// starting run again copies the stored one instead of generating it.
///
/// Every run it returns is detached: it shares no mutable storage with the
/// stored run or with another returned run, so each may live on its own thread.
/// A caller that builds the same inputs twice to compare the two results must
/// not use the cache, or it compares a run with a copy of itself.
public final class StartingRunCache: Sendable {
    /// Everything that affects a new run. It holds every parameter of
    /// `CaveRun.init` except the progress callback, which only observes: a
    /// parameter added there is added here too.
    struct Inputs: Equatable, Sendable {
        let seed: UInt64
        let width: Int
        let height: Int
        let level: Int
        /// The config the run is generated with, never "the level's default".
        let biomeConfig: CaveBiomeConfig
        let modifiers: RunModifiers
        let schedule: SimulationSchedule
    }

    /// Unchecked because `CaveRun` is not `Sendable`: copies of a run share
    /// chunk storage and a snapshot cache that reads write to. It is sound
    /// because `run` comes from `detachedCopy()`, so its storage is reachable
    /// through this entry alone, and an entry has one user at a time: the lock
    /// holder while it is stored, or the caller it was detached for.
    private struct Entry: @unchecked Sendable {
        let inputs: Inputs
        let run: CaveRun
        /// The events the generation of `run` sent, in order.
        let progress: [SimulationProgress]

        init(inputs: Inputs, detaching run: CaveRun, progress: [SimulationProgress]) {
            self.inputs = inputs
            self.run = run.detachedCopy()
            self.progress = progress
        }
    }

    /// Collects the events of one generation.
    private final class ProgressLog: Sendable {
        private let log = Mutex<[SimulationProgress]>([])

        var events: [SimulationProgress] { log.withLock { $0 } }

        func append(_ event: SimulationProgress) {
            log.withLock { $0.append(event) }
        }
    }

    private let capacity: Int
    /// Least recently used first.
    private let entries = Mutex<[Entry]>([])

    /// - Parameter capacity: The most runs it keeps; storing one more drops the
    ///   least recently used run. Must be positive.
    public init(capacity: Int = 10) {
        precondition(capacity > 0, "a starting run cache needs room for at least one run")
        self.capacity = capacity
    }

    /// Returns the run `CaveRun.init` creates for the same arguments, from the
    /// cache when it is stored and stored afterwards when it is not.
    /// - Parameter skipCache: Generates the run, and neither reads nor changes
    ///   the cache.
    /// - Parameter progressCallback: Receives the events of `CaveRun.init` on
    ///   the calling thread, also when the run comes from the cache.
    /// - Throws: What `CaveRun.init` throws; a failure is not stored.
    public func run(seed: UInt64, width: Int = 1024, height: Int = 512, level: Int = 1,
                    biomeConfig: CaveBiomeConfig? = nil, modifiers: RunModifiers = .none,
                    schedule: SimulationSchedule = .singleWorker, skipCache: Bool = false,
                    progressCallback: (@Sendable (SimulationProgress) -> Void)? = nil) throws -> CaveRun {
        let inputs = Inputs(seed: seed, width: width, height: height, level: level,
                            biomeConfig: biomeConfig ?? CaveBiomeRoster.config(forLevel: level, height: height),
                            modifiers: modifiers, schedule: schedule)
        if skipCache { return try Self.generate(inputs, progressCallback: progressCallback) }
        if let served = serve(inputs) {
            if let progressCallback { served.progress.forEach(progressCallback) }
            return served.run
        }
        // Generated outside the lock, so two callers missing the same inputs
        // both generate and `store` keeps the first.
        let log = ProgressLog()
        let generated = try Self.generate(inputs) { event in
            log.append(event)
            progressCallback?(event)
        }
        store(generated, progress: log.events, for: inputs)
        return generated
    }

    private static func generate(_ inputs: Inputs,
                                 progressCallback: (@Sendable (SimulationProgress) -> Void)?) throws -> CaveRun {
        try CaveRun(seed: inputs.seed, width: inputs.width, height: inputs.height, level: inputs.level,
                    biomeConfig: inputs.biomeConfig, modifiers: inputs.modifiers,
                    progressCallback: progressCallback, schedule: inputs.schedule)
    }

    /// A detached copy of the stored entry, which becomes the most recently used.
    private func serve(_ inputs: Inputs) -> Entry? {
        entries.withLock { entries in
            guard let index = entries.firstIndex(where: { $0.inputs == inputs }) else { return nil }
            let entry = entries.remove(at: index)
            entries.append(entry)
            return Entry(inputs: inputs, detaching: entry.run, progress: entry.progress)
        }
    }

    private func store(_ generated: CaveRun, progress: [SimulationProgress], for inputs: Inputs) {
        entries.withLock { entries in
            guard !entries.contains(where: { $0.inputs == inputs }) else { return }
            entries.append(Entry(inputs: inputs, detaching: generated, progress: progress))
            if entries.count > capacity { entries.removeFirst() }
        }
    }
}
