/// `SimBenchmark --snapshot-attribution`: where the heap bytes of the
/// `--snapshot-churn` publish path come from, for information.
///
/// It drives the churn scenes under the `app` retention model with the same
/// warm-up, counted ticks and run checks as `--snapshot-churn`, but opens one
/// `AllocationMeter` window per phase of each counted tick instead of one per
/// tick:
/// - cave: advance, snapshot, incrementalSnapshot, drain, retention;
/// - streamed: advance (which holds the run's own `world.snapshot` build),
///   incrementalSnapshot, retention.
///
/// After the last counted tick's publish, one more snapshot build runs in a
/// window of its own (the probe) and gives the cost of one build. Its first two
/// requested sizes (the build's position lookup and its position array, both
/// sized by the live chunk count) form a signature; counting the signature in
/// the advance window's size sequence gives the snapshot builds inside
/// advance. The signature holds only for the snapshot getter it was written
/// against: a rewritten getter prints `matched=-` or a count that no longer
/// means builds.
///
/// Exits 0 unless the meter or a run check fails; nothing is budgeted.

import Foundation
import SimulationCore

/// One metered window of a churn scene's step and publish.
enum SnapshotAttributionPhase: String, CaseIterable {
    case advance
    case snapshot
    case incrementalSnapshot
    case drain
    case retention

    /// How many of the last counted tick's requested sizes the output lists.
    var recordedSizeCapacity: Int {
        self == .advance ? 16_384 : 4_096
    }
}

enum SnapshotAttributionBenchmark {
    /// The one meter's capacity: the largest window's. A process holds one
    /// meter at a time, so every window shares it and lists at most its own
    /// `recordedSizeCapacity` sizes.
    static let meterRecordedSizeCapacity = SnapshotAttributionPhase.allCases
        .map(\.recordedSizeCapacity).max() ?? 0
    static let probeRecordedSizeCapacity = 4_096

    /// Snapshot builds the scene's advance makes on every tick, by reading the
    /// sources: cave `CaveRun.advanceCreatures` (`let tick =
    /// simulation.snapshot.tick`) and `character.advance(snapshot:)` in
    /// `CaveRun.advance` (reads that only run on some ticks, such as gold
    /// collection, are not counted); streamed `snapshot = world.snapshot` in
    /// `StreamedRun.advance`.
    static func advanceBuildCallSites(_ kind: SnapshotChurnBenchmark.SceneKind) -> Int {
        switch kind {
        case .cave: return 2
        case .streamed: return 1
        }
    }

    /// One phase's counts summed over the counted ticks, with the last counted
    /// tick's requested sizes on the owning thread.
    struct WindowTotals {
        var windows = 0
        var callingThreadAllocations: UInt64 = 0
        var otherThreadAllocations: UInt64 = 0
        var bytes: UInt64 = 0
        var lastSizes: [UInt] = []
        var lastTruncated = false
    }

    /// The probe build of the last counted tick.
    struct ProbeBuild {
        let allocations: UInt64
        let bytes: UInt64
        let chunks: Int
        let dirty: Int
        let sizes: [UInt]
        let truncated: Bool
    }

    struct SceneReport {
        let scene: SnapshotChurnBenchmark.SceneKind
        let ticks: Int
        let windows: [SnapshotAttributionPhase: WindowTotals]
        let probe: ProbeBuild
        /// Ticks whose published live chunk set differs from the previous
        /// tick's.
        let countedLiveSetChanges: Int
        let warmupLiveSetChanges: Int

        var totalBytes: UInt64 {
            windows.values.reduce(0) { $0 + $1.bytes }
        }

        /// Occurrences of the probe's first two sizes, in order, in the last
        /// counted tick's advance sizes; nil when the probe made fewer than two
        /// allocations.
        var matchedAdvanceBuilds: Int? {
            guard probe.sizes.count >= 2 else {
                return nil
            }
            let advance = windows[.advance]?.lastSizes ?? []
            guard advance.count >= 2 else {
                return 0
            }
            return (0..<(advance.count - 1)).filter {
                advance[$0] == probe.sizes[0] && advance[$0 + 1] == probe.sizes[1]
            }.count
        }

        var lines: [String] {
            let prefix = "snapshot-attribution \(scene.rawValue)"
            let total = totalBytes
            func perTick(_ value: UInt64) -> String {
                String(format: "%.2f", Double(value) / Double(ticks))
            }
            func sizes(_ list: [UInt]) -> String {
                "[" + list.map(String.init).joined(separator: ",") + "]"
            }
            let measured = SnapshotAttributionPhase.allCases.compactMap { phase in
                windows[phase].map { (phase, $0) }
            }
            var lines = measured.map { phase, window in
                let share = total == 0 ? 0 : Double(window.bytes) / Double(total) * 100
                return "\(prefix) phase=\(phase.rawValue) allocsPerTick=\(perTick(window.callingThreadAllocations)) "
                    + "bytesPerTick=\(perTick(window.bytes)) "
                    + "otherThreadAllocsPerTick=\(perTick(window.otherThreadAllocations)) "
                    + "share=\(String(format: "%.2f", share))%"
            }
            lines.append("\(prefix) total bytesPerTick=\(perTick(total))")
            lines.append("\(prefix) probe-build allocs=\(probe.allocations) bytes=\(probe.bytes) "
                + "chunks=\(probe.chunks) dirty=\(probe.dirty)")
            lines.append("\(prefix) builds-in-advance matched=\(matchedAdvanceBuilds.map(String.init) ?? "-") "
                + "callSites=\(SnapshotAttributionBenchmark.advanceBuildCallSites(scene)) "
                + "truncated=\(windows[.advance]?.lastTruncated ?? false)")
            lines.append("\(prefix) live-set-changes counted=\(countedLiveSetChanges) warmup=\(warmupLiveSetChanges)")
            for (phase, window) in measured {
                lines.append("\(prefix) sizes phase=\(phase.rawValue) \(sizes(window.lastSizes))"
                    + (window.lastTruncated ? " truncated=true" : ""))
            }
            lines.append("\(prefix) sizes phase=probe-build \(sizes(probe.sizes))"
                + (probe.truncated ? " truncated=true" : ""))
            return lines
        }
    }

    /// Runs one scene under the `app` retention model, metering every phase of
    /// every counted tick and the probe build after the last one.
    /// - Throws: `SnapshotChurnError` when the scene cannot vouch for the
    ///   numbers, `AllocationMeterError`, or what the scene throws.
    static func run(_ kind: SnapshotChurnBenchmark.SceneKind, meter: AllocationMeter,
                    warmupTicks: Int = SnapshotChurnBenchmark.warmupTicks,
                    countedTicks: Int = SnapshotChurnBenchmark.countedTicks) throws -> SceneReport {
        precondition(warmupTicks > 0 && countedTicks > 0, "the attribution needs warm-up and counted ticks")
        precondition(meter.recordedSizeCapacity >= meterRecordedSizeCapacity,
                     "the meter records every size a window lists")
        let lastIndex = warmupTicks + countedTicks - 1
        var windows: [SnapshotAttributionPhase: WindowTotals] = [:]
        var probe: ProbeBuild?
        var previousLiveSet: Set<ChunkPosition>?
        var countedLiveSetChanges = 0
        var warmupLiveSetChanges = 0

        _ = try SnapshotChurnBenchmark.driveSteps(kind, retention: .app, warmupTicks: warmupTicks,
                                                  countedTicks: countedTicks) { scene, retention, index in
            if index < warmupTicks {
                retention.publish(try scene.publish(), atTick: index)
            } else {
                func measure(_ phase: SnapshotAttributionPhase, _ body: () throws -> Void) throws {
                    let count = try meter.count(body)
                    var window = windows[phase] ?? WindowTotals()
                    window.windows += 1
                    window.callingThreadAllocations += count.callingThread
                    window.otherThreadAllocations += count.otherThreads
                    window.bytes += count.bytes
                    if index == lastIndex {
                        window.lastSizes = Array(meter.recordedSizes.prefix(phase.recordedSizeCapacity))
                        window.lastTruncated = count.callingThread > UInt64(phase.recordedSizeCapacity)
                    }
                    windows[phase] = window
                }
                let published = try scene.publishPhased(measure: measure)
                try measure(.retention) {
                    retention.publish(published, atTick: index)
                }
                if index == lastIndex {
                    var snapshot: SimulationSnapshot?
                    let count = try meter.count { snapshot = scene.probeSnapshot() }
                    guard let snapshot else {
                        preconditionFailure("the probe builds a snapshot")
                    }
                    probe = ProbeBuild(allocations: count.callingThread, bytes: count.bytes,
                                       chunks: snapshot.chunks.allCount, dirty: snapshot.chunks.dirty.count,
                                       sizes: Array(meter.recordedSizes.prefix(probeRecordedSizeCapacity)),
                                       truncated: count.callingThread > UInt64(probeRecordedSizeCapacity))
                }
            }
            guard let liveSet = retention.front?.incremental.allKeys else {
                preconditionFailure("a step publishes")
            }
            if let previousLiveSet, previousLiveSet != liveSet {
                if index < warmupTicks {
                    warmupLiveSetChanges += 1
                } else {
                    countedLiveSetChanges += 1
                }
            }
            previousLiveSet = liveSet
        }
        guard let probe else {
            preconditionFailure("the last counted tick runs the probe")
        }
        precondition(windows.values.allSatisfy { $0.windows == countedTicks }, "every phase runs once a tick")
        return SceneReport(scene: kind, ticks: countedTicks, windows: windows, probe: probe,
                           countedLiveSetChanges: countedLiveSetChanges, warmupLiveSetChanges: warmupLiveSetChanges)
    }
}

/// Runs `--snapshot-attribution`: prints every scene's lines once the meter
/// has passed its closing calibration.
/// - Returns: the exit status, 1 when the meter or a run check fails.
func runSnapshotAttributionMode() -> Int32 {
    do {
        let meter = try AllocationMeter(recordedSizeCapacity: SnapshotAttributionBenchmark.meterRecordedSizeCapacity)
        defer { meter.remove() }
        let reports = try SnapshotChurnBenchmark.SceneKind.allCases.map {
            try SnapshotAttributionBenchmark.run($0, meter: meter)
        }
        try meter.verifyCalibration()
        for report in reports {
            for line in report.lines {
                print(line)
            }
        }
        return 0
    } catch {
        FileHandle.standardError.write(Data("Error: \(error)\n".utf8))
        return 1
    }
}
