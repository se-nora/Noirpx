/// `SimBenchmark --phased`: five scenes (three dense plus idle_cave and
/// cave_run_512x256) under the scan schedule and under the phased schedule on
/// one, two and four workers, with unchanged seeds, geometry and tick counts.
///
/// Each run prints one line with its tick timings, final acting-cell count,
/// final digest, instructions retired and material counts; each scene then prints the P50 ratios (phased-1 over phased-2,
/// phased-1 over phased-4, scan over phased-1/2/4) and whether all phased runs
/// ended on the same digest as phased-1. The two schedules are different rule
/// sets, so scan digests are reported, not compared. With `--audio-sink` every
/// run line, the scan one included, ends with the run's audio event count.

import Foundation
import SimulationCore

/// Worker counts of the phased runs, in print order.
let phasedBenchmarkWorkerCounts = [1, 2, 4]

/// One measured run of a dense scene under one schedule.
struct PhasedBenchmarkRun {
    let sceneName: String
    let schedule: SimulationSchedule
    let tickCount: Int
    let tick: (p50: UInt64, p95: UInt64, max: UInt64)
    /// Acting cells in the scene's active region at its final tick.
    let actingCells: Int
    let digest: UInt64
    /// Instructions the whole process retired over the run (see `runPhasedMode`).
    let instructions: UInt64
    let materialCounts: [(material: Material, count: Int)]
    /// Audio events the run played, warm-up included; nil without `--audio-sink`.
    var audioEvents: UInt64? = nil

    var line: String {
        let mode = schedule.phasedWorkerCount == nil ? "scan" : "phased"
        let counts = materialCounts.map { "\($0.material):\($0.count)" }.joined(separator: ",")
        return "SCENE=\(sceneName) MODE=\(mode) WORKERS=\(schedule.phasedWorkerCount ?? 0) " +
            "TICKS=\(tickCount) P50_TICK_US=\(tick.p50) P95_TICK_US=\(tick.p95) MAX_TICK_US=\(tick.max) " +
            "ACTING_CELLS=\(actingCells) DIGEST=\(String(format: "%016llx", digest)) INSTRUCTIONS=\(instructions) COUNTS=\(counts)" +
            (audioEvents.map { " AUDIO_EVENTS=\($0)" } ?? "")
    }
}

/// `scan` or `phased-<workers>`: the schedule's name in a failed run's error.
func phasedScheduleLabel(_ schedule: SimulationSchedule) -> String {
    schedule.phasedWorkerCount.map { "phased-\($0)" } ?? "scan"
}

/// A run's instructions-retired figure could not be taken; the benchmark
/// fails rather than print a run line without it.
struct PhasedInstructionsError: Error, Equatable, CustomStringConvertible {
    let sceneName: String
    let scheduleLabel: String
    let reason: String

    var description: String {
        "no instructions-retired count for SCENE=\(sceneName) schedule \(scheduleLabel): \(reason)"
    }
}

/// Runs `section` between two reads of the process work counters and returns
/// its value with the instructions retired in between. A failed read, a counter
/// that went backwards and a zero delta throw `PhasedInstructionsError`; the
/// section does not run when the first read fails, and its own errors pass
/// through unwrapped. There is no time-based fallback.
func measuringInstructions<Value>(
    sceneName: String,
    scheduleLabel: String,
    read: () throws -> StreamingBenchmark.ProcessWorkCounters = StreamingBenchmark.ProcessWorkCounters.current,
    section: () throws -> Value
) throws -> (value: Value, instructions: UInt64) {
    func failure(_ reason: String) -> PhasedInstructionsError {
        PhasedInstructionsError(sceneName: sceneName, scheduleLabel: scheduleLabel, reason: reason)
    }
    let before: StreamingBenchmark.ProcessWorkCounters
    do {
        before = try read()
    } catch {
        throw failure("counter read failed before the section: \(error)")
    }
    let value = try section()
    let after: StreamingBenchmark.ProcessWorkCounters
    do {
        after = try read()
    } catch {
        throw failure("counter read failed after the section: \(error)")
    }
    guard after.instructions >= before.instructions else {
        throw failure("the instruction counter went backwards (before \(before.instructions), after \(after.instructions))")
    }
    let instructions = after.instructions - before.instructions
    guard instructions > 0 else {
        throw failure("proc_pid_rusage reported 0 instructions retired; no wall-clock fallback")
    }
    return (value, instructions)
}

/// Non-empty cell counts of every published chunk, by material raw value.
func materialCounts(_ snapshot: SimulationSnapshot) -> [(material: Material, count: Int)] {
    var counts: [Material: Int] = [:]
    for chunk in snapshot.fullChunks {
        for material in chunk.cells where material != .empty {
            counts[material, default: 0] += 1
        }
    }
    return Material.allCases.compactMap { material in
        counts[material].map { (material, $0) }
    }
}

/// `numerator / denominator` with two decimals, for the ratio columns.
/// The denominator is clamped to at least 1, so a zero denominator divides by 1.
func formattedRatio(_ numerator: UInt64, _ denominator: UInt64) -> String {
    String(format: "%.2f", Double(numerator) / Double(max(denominator, 1)))
}

/// The per-scene comparison line `runPhasedMode` prints after a scene's runs.
func summaryLine(sceneName: String, scanP50: UInt64, oneWorkerP50: UInt64, twoWorkerP50: UInt64,
                 fourWorkerP50: UInt64, digestsMatch: Bool) -> String {
    "SCENE=\(sceneName) SPEEDUP_P1_OVER_P2=\(formattedRatio(oneWorkerP50, twoWorkerP50)) " +
        "SPEEDUP_P1_OVER_P4=\(formattedRatio(oneWorkerP50, fourWorkerP50)) " +
        "SCAN_OVER_P1=\(formattedRatio(scanP50, oneWorkerP50)) " +
        "SCAN_OVER_P2=\(formattedRatio(scanP50, twoWorkerP50)) " +
        "SCAN_OVER_P4=\(formattedRatio(scanP50, fourWorkerP50)) " +
        "PHASED_DIGEST_MATCH=\(digestsMatch ? "yes" : "no")"
}

/// Runs every scene under scan, phased-1, phased-2 and phased-4 and
/// prints the run and scene lines. Exits 1 after printing every line when a
/// scene's phased runs end on different digests from phased-1.
///
/// Each run line's `INSTRUCTIONS` is the process-wide `ri_instructions` delta
/// (all threads) over `runScene`: prepare, warm-up, the measured ticks
/// (rasterisation included) and the final checks. Scene construction is
/// outside it. There is no time fallback: a failed or zero counter read throws,
/// and the top-level handler exits 1.
func runPhasedMode(audioSink: Bool) throws {
    let scenes: [(SimulationSchedule) throws -> any BenchmarkScene] = [
        { try SandAvalancheScene(schedule: $0) },
        { try WaterOilPoolScene(schedule: $0) },
        { try FireOilBurnScene(schedule: $0) },
        { try IdleCaveScene(schedule: $0) },
        { try CaveRun512x256Scene(schedule: $0) },
    ]
    var mismatchedScenes: [String] = []
    for makeScene in scenes {
        var schedules: [SimulationSchedule] = [.scan]
        for workers in phasedBenchmarkWorkerCounts {
            schedules.append(try .phased(workers: workers))
        }
        var runs: [PhasedBenchmarkRun] = []
        for schedule in schedules {
            let scene = try makeScene(schedule)
            let audioPlayback = audioSink ? CountingAudioPlayback() : nil
            let (result, instructions) = try measuringInstructions(
                sceneName: scene.name, scheduleLabel: phasedScheduleLabel(schedule),
                section: {
                    try runScene(scene, measuredTicks: scene.measuredCount, audioPlayback: audioPlayback)
                })
            let run = PhasedBenchmarkRun(
                sceneName: scene.name,
                schedule: schedule,
                tickCount: result.tickSamples.count,
                tick: Metrics.percentiles(result.tickSamples),
                actingCells: result.actingCells,
                digest: scene.finalDigest,
                instructions: instructions,
                materialCounts: materialCounts(scene.snapshot),
                audioEvents: audioPlayback?.eventCount
            )
            print(run.line)
            runs.append(run)
        }
        let scan = runs[0]
        let oneWorker = runs[1]
        let twoWorkers = runs[2]
        let fourWorkers = runs[3]
        let digestsMatch =
            oneWorker.digest == twoWorkers.digest && twoWorkers.digest == fourWorkers.digest
        if !digestsMatch {
            mismatchedScenes.append(scan.sceneName)
        }
        print(summaryLine(sceneName: scan.sceneName, scanP50: scan.tick.p50,
                          oneWorkerP50: oneWorker.tick.p50, twoWorkerP50: twoWorkers.tick.p50,
                          fourWorkerP50: fourWorkers.tick.p50, digestsMatch: digestsMatch))
    }
    if !mismatchedScenes.isEmpty {
        let message = "Error: phased digests differ between worker counts in \(mismatchedScenes.joined(separator: ", "))\n"
        FileHandle.standardError.write(message.data(using: .utf8)!)
        exit(1)
    }
}
