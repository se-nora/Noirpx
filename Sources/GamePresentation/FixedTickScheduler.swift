/// Converts host-provided monotonic timestamps into fixed simulation steps.
public struct FixedTickScheduler {
    /// Fixed simulation interval in seconds (e.g., 1/60).
    public let interval: Double
    private let maximumSteps: Int
    private var previousTime: Double?
    private var accumulated = 0.0

    /// Total simulation steps executed since the last reset (for sim/vs-wall ratio).
    public private(set) var totalSteps: UInt64 = 0
    /// Total wall-clock seconds elapsed since the last reset (for sim/vs-wall ratio).
    public private(set) var totalWallTime: Double = 0
    /// Sim-vs-wall clock ratio = totalSimulatedSeconds / totalWallSeconds.
    /// 1.0 means simulation time matches wall-clock time. Less than 1.0 means
    /// the scheduler capped step execution behind real time.
    public var simulatedToWallRatio: Double {
        guard totalWallTime > 0 else { return 0 }
        return Double(totalSteps) * interval / totalWallTime
    }

    /// Seconds until the next tick is due given currently accumulated time.
    /// Bounded to [0, interval].
    public var timeUntilNextStep: Double {
        max(0, interval - accumulated)
    }

    public init(ticksPerSecond: Double = 60, maximumSteps: Int = 4) {
        precondition(ticksPerSecond.isFinite && ticksPerSecond > 0)
        precondition(maximumSteps > 0)
        interval = 1 / ticksPerSecond
        self.maximumSteps = maximumSteps
    }

    /// Clears the timing baseline and any unprocessed time on lifecycle changes.
    public mutating func reset() {
        previousTime = nil
        accumulated = 0
        totalSteps = 0
        totalWallTime = 0
    }

    public mutating func steps(at time: Double) -> Int {
        precondition(time.isFinite)
        guard let previousTime else {
            self.previousTime = time
            return 0
        }
        guard time >= previousTime else {
            reset()
            self.previousTime = time
            return 0
        }
        let delta = time - previousTime
        self.previousTime = time
        accumulated += delta
        totalWallTime += delta
        let tolerance = max(time.ulp, previousTime.ulp) * 2
        let available = ((accumulated + tolerance) / interval).rounded(.down)
        let steps = available >= Double(maximumSteps) ? maximumSteps : Int(available)
        // Drop excess elapsed time instead of skipping simulation ticks.
        if available > Double(maximumSteps) {
            accumulated.formTruncatingRemainder(dividingBy: interval)
            if accumulated + tolerance >= interval {
                accumulated = 0
            }
        } else {
            accumulated = max(0, accumulated - Double(steps) * interval)
        }
        totalSteps += UInt64(steps)
        return steps
    }
}
