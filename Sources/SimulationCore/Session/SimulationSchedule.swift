/// How `Simulation.advance` runs its material pass.
///
/// `scan` visits every active cell in one global y-then-x order on the calling
/// thread and draws from the sequential seeded stream; it is the reference
/// rule set that the golden digests pin. `phased(workers:)` splits the
/// material pass into four checkerboard phases of 32 x 32 tiles; tiles of one
/// phase are at least 32 cells apart and a cell reaches at most four cells, so
/// a fixed number of workers can update them concurrently. Its draws are
/// keyed by tick, cell and draw index instead of stream position, so a phased
/// run is reproducible for any worker count, but it is a different rule set
/// from `scan`: the two schedules produce different digests for the same seed.
///
/// The schedule is a property of the running session only. It is not part of
/// snapshots, digests or saves; a restored session takes the schedule its
/// host passes in.
public struct SimulationSchedule: Equatable, Sendable {
    /// Largest worker count `phased(workers:)` accepts.
    public static let maximumWorkerCount = 64

    /// The serial reference schedule.
    public static let scan = SimulationSchedule(phasedWorkerCount: nil)

    /// The four-phase checkerboard schedule on `workers` concurrent workers.
    /// - Throws: `SimulationError.invalidWorkerCount` unless
    ///   `1...maximumWorkerCount` contains `workers`.
    public static func phased(workers: Int) throws -> SimulationSchedule {
        guard (1...maximumWorkerCount).contains(workers) else {
            throw SimulationError.invalidWorkerCount(workers)
        }
        return SimulationSchedule(phasedWorkerCount: workers)
    }

    /// The worker count of a phased schedule; nil for `scan`.
    public let phasedWorkerCount: Int?

    private init(phasedWorkerCount: Int?) {
        self.phasedWorkerCount = phasedWorkerCount
    }
}
