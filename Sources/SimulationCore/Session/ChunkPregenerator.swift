import Dispatch
import Foundation

/// Generates streamed chunks ahead of the tick on background workers.
///
/// The tick thread owns the requests: once per streaming step it passes the
/// chunks it expects to install soon (`Core.update(requests:)`), and each
/// install that does not come from the store first takes a cached chunk
/// (`Core.take(_:)`). Workers generate requested chunks with the world's pure
/// generator, each with its creature spawn plan, into a cache bounded by
/// `capacity`, counting cached and in-flight chunks; a result whose chunk is
/// no longer requested is discarded. The tick never waits for a worker: a
/// chunk that is not cached is generated on the tick, with the same content.
///
/// Workers capture only `core`. Releasing the last reference to the
/// pregenerator shuts the core down; a worker then finishes at most the chunk
/// it is generating, discards it and exits.
final class ChunkPregenerator: Sendable {
    /// A pre-generated chunk: `StreamedWorldGenerator.simulationChunkContent(at:)`
    /// and `creatureSpawns(in:)`, from one generation of its terrain.
    struct Generated {
        let content: ChunkSnapshot
        let creatureSpawns: [StreamedCreatureSpawn]
    }

    /// What the workers did since the core was made.
    struct Counters: Equatable {
        /// Worker results inserted into the cache.
        var workerGenerations = 0
        /// Worker results dropped because their chunk was no longer requested
        /// (or already cached) when they finished, or the core was shut down.
        var discardedGenerations = 0
        /// Most chunks cached at once.
        var peakCachedChunks = 0
    }

    /// The state shared by the tick thread and the workers. Every mutable
    /// field is read and written under `condition` only; the generator runs
    /// outside it. The core reads no clock: the test waits take a deadline.
    final class Core: @unchecked Sendable {
        /// Most chunks cached or in flight at once.
        let capacity: Int
        /// Most workers running at once.
        let maxWorkers: Int
        private let generator: StreamedWorldGenerator
        private let condition = NSCondition()
        private var cache: [ChunkPosition: Generated] = [:]
        /// Requested chunks neither cached nor in flight, in request order.
        private var pending: [ChunkPosition] = []
        private var requested: Set<ChunkPosition> = []
        private var inFlight: Set<ChunkPosition> = []
        private var runningWorkers = 0
        /// Running workers waiting at the test gate.
        private var parkedWorkers = 0
        private var isShutDown = false
        /// Test gate: while set, a worker that claimed a chunk waits before
        /// generating it.
        private var isHeld = false
        /// Requests of the last update, before the capacity cut.
        private var requestCountBeforeCut = 0
        private var tally = Counters()

        init(generator: StreamedWorldGenerator, capacity: Int, maxWorkers: Int) {
            precondition(capacity >= 1, "pre-generation capacity must be at least 1")
            precondition(maxWorkers >= 1, "pre-generation needs at least one worker")
            self.generator = generator
            self.capacity = capacity
            self.maxWorkers = maxWorkers
        }

        // MARK: Tick thread

        /// Removes and returns the cached chunk at `position`, if any.
        func take(_ position: ChunkPosition) -> Generated? {
            locked { cache.removeValue(forKey: position) }
        }

        /// Replaces the requests with the first `capacity` of `requests`
        /// (most wanted first), drops cached chunks no longer requested and
        /// starts workers for the rest. Does nothing after `shutdown()`.
        func update(requests: [ChunkPosition]) {
            let kept = Array(requests.prefix(capacity))
            let keptSet = Set(kept)
            var dropped: [Generated] = []
            condition.lock()
            guard !isShutDown else {
                condition.unlock()
                return
            }
            requested = keptSet
            requestCountBeforeCut = requests.count
            for position in cache.keys.filter({ !keptSet.contains($0) }) {
                if let chunk = cache.removeValue(forKey: position) {
                    dropped.append(chunk)
                }
            }
            pending = kept.filter { cache[$0] == nil && !inFlight.contains($0) }
            let starting = min(maxWorkers - runningWorkers, claimableChunks)
            runningWorkers += starting
            condition.unlock()
            for _ in 0..<starting {
                DispatchQueue.global(qos: .utility).async { [self] in
                    runWorker()
                }
            }
            // The dropped chunks are freed here, outside the lock.
            withExtendedLifetime(dropped) {}
        }

        /// Stops the workers and empties the cache; later updates do nothing.
        func shutdown() {
            condition.lock()
            isShutDown = true
            pending.removeAll()
            requested.removeAll()
            let dropped = cache
            cache.removeAll()
            condition.broadcast()
            condition.unlock()
            withExtendedLifetime(dropped) {}
        }

        /// Cached chunks now.
        var cachedChunkCount: Int { locked { cache.count } }

        var counters: Counters { locked { tally } }

        // MARK: Workers

        /// Chunks a new claim could take now. Caller holds the lock.
        private var claimableChunks: Int {
            min(pending.count, max(0, capacity - cache.count - inFlight.count))
        }

        private func runWorker() {
            condition.lock()
            while true {
                guard !isShutDown, claimableChunks > 0 else {
                    runningWorkers -= 1
                    condition.broadcast()
                    condition.unlock()
                    return
                }
                let position = pending.removeFirst()
                inFlight.insert(position)
                parkedWorkers += 1
                condition.broadcast()
                while isHeld && !isShutDown {
                    condition.wait()
                }
                parkedWorkers -= 1
                condition.unlock()
                let pair = generator.simulationChunkContentAndCreatureSpawns(at: position)
                let generated = Generated(content: pair.content, creatureSpawns: pair.creatureSpawns)
                condition.lock()
                inFlight.remove(position)
                if !isShutDown, requested.contains(position), cache[position] == nil {
                    cache[position] = generated
                    tally.workerGenerations += 1
                    tally.peakCachedChunks = max(tally.peakCachedChunks, cache.count)
                } else {
                    tally.discardedGenerations += 1
                }
            }
        }

        private func locked<Result>(_ body: () -> Result) -> Result {
            condition.lock()
            defer { condition.unlock() }
            return body()
        }

        // MARK: Test seams

        /// Closes the gate: workers that claim a chunk wait before generating.
        func hold() {
            locked { isHeld = true }
        }

        /// Opens the gate and wakes the waiting workers.
        func open() {
            locked {
                isHeld = false
                condition.broadcast()
            }
        }

        /// Waits until no worker runs. Returns false at `deadline`, or at
        /// once while the gate is held (held workers never finish).
        func waitUntilIdle(deadline: Date) -> Bool {
            locked {
                while runningWorkers > 0 {
                    if isHeld && !isShutDown {
                        return false
                    }
                    if !condition.wait(until: deadline) {
                        return runningWorkers == 0
                    }
                }
                return true
            }
        }

        /// Waits until every running worker waits at the gate (true at once
        /// when none runs). Returns false at `deadline`.
        func waitUntilParked(deadline: Date) -> Bool {
            locked {
                while parkedWorkers != runningWorkers {
                    if !condition.wait(until: deadline) {
                        return parkedWorkers == runningWorkers
                    }
                }
                return true
            }
        }

        var runningWorkerCount: Int { locked { runningWorkers } }

        var parkedWorkerCount: Int { locked { parkedWorkers } }

        var inFlightPositions: Set<ChunkPosition> { locked { inFlight } }

        var cachedPositions: Set<ChunkPosition> { locked { Set(cache.keys) } }

        /// Requests of the last update, before the capacity cut.
        var lastRequestCount: Int { locked { requestCountBeforeCut } }

        var isShutDownForTesting: Bool { locked { isShutDown } }
    }

    let core: Core

    init(generator: StreamedWorldGenerator, capacity: Int, maxWorkers: Int) {
        core = Core(generator: generator, capacity: capacity, maxWorkers: maxWorkers)
    }

    deinit {
        core.shutdown()
    }
}
