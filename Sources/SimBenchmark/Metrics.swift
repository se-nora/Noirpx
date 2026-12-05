/// Pure percentile computation for benchmark sample analysis.
///
/// All functions are pure: they sort a copy of the input and never read
/// wall-clock time, randomness, or platform state, so results are fully
/// deterministic for a given input array.
import Darwin
import Foundation
import SimulationCore

public struct Metrics {
    public init() {}

    /// Returns the p50, p95, and max of `values` after sorting ascending.
    ///
    /// - p50 is the element at 0-based index `count / 2`.
    /// - p95 is the element at 0-based index `Int(Double(count) * 0.95)`.
    /// - max is the last element.
    ///
    /// Both percentile indices are clamped to a valid range `[0, count - 1]`,
    /// so small samples (including a single sample) always resolve to index 0.
    public static func percentiles(_ values: [UInt64]) -> (p50: UInt64, p95: UInt64, max: UInt64) {
        guard !values.isEmpty else {
            return (0, 0, 0)
        }
        let sorted = values.sorted()
        let count = sorted.count
        let p50Index = min(max(count / 2, 0), count - 1)
        let p95Index = min(max(Int(Double(count) * 0.95), 0), count - 1)
        return (sorted[p50Index], sorted[p95Index], sorted[count - 1])
    }

    /// Returns the p50, p95, and max of `values` after sorting ascending.
    ///
    /// - p50 is the element at 0-based index `count / 2`.
    /// - p95 is the element at 0-based index `Int(Double(count) * 0.95)`.
    /// - max is the last element.
    ///
    /// Both percentile indices are clamped to a valid range `[0, count - 1]`,
    /// so small samples (including a single sample) always resolve to index 0.
    public static func percentilesDouble(_ values: [Double]) -> (p50: Double, p95: Double, max: Double) {
        guard !values.isEmpty else {
            return (0, 0, 0)
        }
        let sorted = values.sorted()
        let count = sorted.count
        let p50Index = min(max(count / 2, 0), count - 1)
        let p95Index = min(max(Int(Double(count) * 0.95), 0), count - 1)
        return (sorted[p50Index], sorted[p95Index], sorted[count - 1])
    }
}

/// Snapshot size estimation for benchmark reporting.
public struct SnapshotMetrics {
    /// Returns the estimated byte size of a SimulationSnapshot.
    /// Sums cells + thermalStates across all published chunks.
    public static func estimatedBytes(_ snapshot: SimulationSnapshot) -> UInt64 {
        var totalCells: UInt64 = 0
        var totalThermal: UInt64 = 0
        for chunk in snapshot.fullChunks {
            totalCells += UInt64(chunk.cells.count)
            totalThermal += UInt64(chunk.thermalStates.count)
        }
        let totalMotion = totalCells * 8
        return totalCells + totalThermal + totalMotion
    }

    public static func motionBytes(_ snapshot: SimulationSnapshot) -> UInt64 {
        UInt64(snapshot.fullChunks.count * Simulation.chunkWidth * Simulation.chunkWidth * 8)
    }

    public static func activeMotionCellCount(_ snapshot: SimulationSnapshot, in region: ChunkRegion) -> Int {
        snapshot.fullChunks.reduce(into: 0) { count, chunk in
            guard region.contains(chunk.position) else { return }
            for index in chunk.cells.indices where chunk.cells[index] != .empty {
                if chunk.velocityYQ8[index] != 0 || chunk.travelRemainderQ8[index] != 0 {
                    count += 1
                }
            }
        }
    }

    public static func activeMaterialCellCount(_ snapshot: SimulationSnapshot, in region: ChunkRegion) -> Int {
        snapshot.fullChunks.reduce(into: 0) { count, chunk in
            guard region.contains(chunk.position) else { return }
            count += chunk.cells.reduce(into: 0) { total, material in
                if material == .sand || material == .water || material == .steam {
                    total += 1
                }
            }
        }
    }

    /// Returns peak resident memory in MiB (macOS: task_info RSS).
    public static func peakMemoryMiB() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size)
        let kerr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        if kerr == KERN_SUCCESS {
            return UInt64(info.resident_size) / (1024 * 1024)
        }
        return 0
    }
}
