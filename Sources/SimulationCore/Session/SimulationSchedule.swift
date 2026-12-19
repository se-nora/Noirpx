/// How `Simulation.advance` runs its material pass.
///
/// The material pass runs in four checkerboard phases of 32 x 32 tiles; tiles
/// of one phase are at least 32 cells apart and a cell reaches at most four
/// cells, so a fixed number of workers can update them concurrently. Draws are
/// keyed by tick, cell and draw index instead of stream position, so a run is
/// reproducible for any worker count: the worker count changes speed, never
/// the digest.
///
/// The schedule is a property of the running session only. It is not part of
/// snapshots, digests or saves; a restored session takes the schedule its
/// host passes in.
public struct SimulationSchedule: Equatable, Sendable {
    /// Largest worker count `phased(workers:)` accepts.
    public static let maximumWorkerCount = 64

    /// The phased schedule on the calling thread alone; the default of every
    /// session initializer.
    public static let singleWorker = SimulationSchedule(phasedWorkerCount: 1)

    /// The four-phase checkerboard schedule on `workers` concurrent workers.
    /// - Throws: `SimulationError.invalidWorkerCount` unless
    ///   `1...maximumWorkerCount` contains `workers`.
    public static func phased(workers: Int) throws -> SimulationSchedule {
        guard (1...maximumWorkerCount).contains(workers) else {
            throw SimulationError.invalidWorkerCount(workers)
        }
        return SimulationSchedule(phasedWorkerCount: workers)
    }

    /// The number of workers that run the tiles of one phase.
    public let phasedWorkerCount: Int

    private init(phasedWorkerCount: Int) {
        self.phasedWorkerCount = phasedWorkerCount
    }
}
