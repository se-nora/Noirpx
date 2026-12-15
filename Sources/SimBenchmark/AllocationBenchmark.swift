/// `SimBenchmark --allocations`: heap allocations per simulation tick for every
/// regular scene under the scan schedule and the phased schedule on one and four
/// workers.
///
/// Each run follows `runScene` step for step (prepare, warm-up, viewport, input,
/// active chunks, advance, publish, rasterize) with the same seeds, scripts and
/// 600 scripted ticks, but counts allocations instead of timing: only
/// `advanceTick` is inside the meter's window, and the warm-up plus the first
/// `allocationUncountedScriptedTicks` scripted ticks stay uncounted. The loop is
/// a deliberate copy of `runScene`'s, so the timed modes stay byte-identical;
/// `SimBenchmarkAllocationRunTests` pins that both end on the same digest.
///
/// With `--audio-sink` every run gets its own `CountingAudioPlayback`, attached
/// before `prepare()` as `runScene` does, so the counts include the
/// simulation's audio contact sink; each measured line then ends with
/// `AUDIO_EVENTS=<n>`.

import Foundation
import GamePresentation
import SimulationCore

/// Worker counts of the phased runs, in print order.
let allocationBenchmarkWorkerCounts = [1, 4]

/// Scripted ticks at the start of each run that advance without being counted,
/// after the scene's warm-up.
let allocationUncountedScriptedTicks = 60

/// The regular scenes in `--digest` order, built for a schedule.
let allocationBenchmarkScenes: [@Sendable (SimulationSchedule) throws -> any BenchmarkScene] = [
    { try SandAvalancheScene(schedule: $0) },
    { try WaterOilPoolScene(schedule: $0) },
    { try FireOilBurnScene(schedule: $0) },
    { try IdleCaveScene(schedule: $0) },
    { try CaveRunScene(schedule: $0) },
    { try IdleCave512x256Scene(schedule: $0) },
    { try CaveRun512x256Scene(schedule: $0) },
    { try IdleCave1024x512Scene(schedule: $0) },
    { try CaveRun1024x512Scene(schedule: $0) },
]

/// Scenes whose run may leave `.playing` and then print an unavailable line
/// instead of failing the mode.
///
/// `cave_run_1024x512` already leaves `.playing` on `main`, under every
/// schedule; the goal bench-cave-run-1024-outcome fixes the scene and removes
/// this exemption. Never extend the set: a newly failing scene goes back to the
/// product owner.
let allocationNotPlayingExemptScenes: Set<String> = ["cave_run_1024x512"]

/// Why an allocation run cannot start.
enum AllocationBenchmarkError: Error, CustomStringConvertible {
    /// The uncounted scripted ticks leave no tick to count.
    case noCountedTicks(scene: String, scriptedTicks: Int, uncountedScriptedTicks: Int)

    var description: String {
        switch self {
        case .noCountedTicks(let scene, let scriptedTicks, let uncountedScriptedTicks):
            return "\(scene): \(scriptedTicks) scripted ticks with \(uncountedScriptedTicks) uncounted leave none to count"
        }
    }
}

/// `MODE=` and `WORKERS=` fields of an allocation line.
private func modeFields(_ schedule: SimulationSchedule) -> String {
    let mode = schedule.phasedWorkerCount == nil ? "scan" : "phased"
    return "MODE=\(mode) WORKERS=\(schedule.phasedWorkerCount ?? 0)"
}

/// One counted run of a scene under one schedule.
struct AllocationBenchmarkRun {
    let sceneName: String
    let schedule: SimulationSchedule
    /// Warm-up ticks plus uncounted scripted ticks.
    let uncountedTicks: Int
    /// Allocations on any thread during each counted `advanceTick`.
    let perTickCounts: [UInt64]
    let digest: UInt64
    /// Audio events the run played, warm-up included; nil without `--audio-sink`.
    var audioEvents: UInt64? = nil

    var meanPerTick: Double {
        Double(perTickCounts.reduce(0, +)) / Double(perTickCounts.count)
    }

    var maxPerTick: UInt64 {
        perTickCounts.max() ?? 0
    }

    var line: String {
        "SCENE=\(sceneName) \(modeFields(schedule)) " +
            "UNCOUNTED_TICKS=\(uncountedTicks) TICKS=\(perTickCounts.count) " +
            "ALLOCS_PER_TICK_MEAN=\(String(format: "%.2f", meanPerTick)) ALLOCS_PER_TICK_MAX=\(maxPerTick) " +
            "DIGEST=\(String(format: "%016llx", digest))" +
            (audioEvents.map { " AUDIO_EVENTS=\($0)" } ?? "")
    }
}

/// What `--allocations` prints for one scene under one schedule.
enum AllocationBenchmarkResult {
    case measured(AllocationBenchmarkRun)
    /// An exempt scene left `.playing` at `atTick`; its partial counts are
    /// discarded.
    case unavailable(sceneName: String, schedule: SimulationSchedule, atTick: UInt64)

    var line: String {
        switch self {
        case .measured(let run):
            return run.line
        case .unavailable(let sceneName, let schedule, let atTick):
            return "SCENE=\(sceneName) \(modeFields(schedule)) UNAVAILABLE=not_playing AT_TICK=\(atTick)"
        }
    }
}

/// Runs `run` and wraps its result. Only `BenchmarkError.sceneNotPlaying` for
/// `sceneName` itself, with `sceneName` in `exemptScenes`, becomes an
/// unavailable result; every other error is rethrown unchanged.
func allocationResult(sceneName: String, schedule: SimulationSchedule,
                      exemptScenes: Set<String> = allocationNotPlayingExemptScenes,
                      run: () throws -> AllocationBenchmarkRun) throws -> AllocationBenchmarkResult {
    do {
        return .measured(try run())
    } catch BenchmarkError.sceneNotPlaying(let scene, let tick)
                where scene == sceneName && exemptScenes.contains(sceneName) {
        return .unavailable(sceneName: sceneName, schedule: schedule, atTick: tick)
    }
}

/// What differs between a scene's phased runs on one and four workers, for the
/// error message, or nil when they agree: both measured with the same digest
/// and the same audio events (both nil without `--audio-sink`), or both
/// unavailable at the same tick.
func phasedAllocationDisagreement(_ one: AllocationBenchmarkResult, _ four: AllocationBenchmarkResult) -> String? {
    switch (one, four) {
    case (.measured(let oneRun), .measured(let fourRun)):
        var differing: [String] = []
        if oneRun.digest != fourRun.digest {
            differing.append("digest")
        }
        if oneRun.audioEvents != fourRun.audioEvents {
            differing.append("audioEvents")
        }
        return differing.isEmpty ? nil : differing.joined(separator: " and ")
    case (.unavailable(_, _, let oneTick), .unavailable(_, _, let fourTick)):
        return oneTick == fourTick ? nil : "unavailable tick"
    case (.measured, .unavailable), (.unavailable, .measured):
        return "availability"
    }
}

/// Runs `scene` for `scriptedTicks` (default its `measuredCount`) after its
/// warm-up, counting the allocations of every `advanceTick` from scripted tick
/// `uncountedScriptedTicks` on. `schedule` labels the run; the scene was built
/// with it. `audioPlayback`, when given, is attached before `prepare()` and its
/// event count becomes the run's `audioEvents`.
/// - Throws: `AllocationBenchmarkError.noCountedTicks` when no tick would be
///   counted, or what the scene or the meter throws.
func runAllocationScene(_ scene: any BenchmarkScene, schedule: SimulationSchedule, meter: AllocationMeter,
                        scriptedTicks: Int? = nil,
                        uncountedScriptedTicks: Int = allocationUncountedScriptedTicks,
                        audioPlayback: CountingAudioPlayback? = nil) throws -> AllocationBenchmarkRun {
    let scriptedTicks = scriptedTicks ?? scene.measuredCount
    guard uncountedScriptedTicks >= 0, scriptedTicks > uncountedScriptedTicks else {
        throw AllocationBenchmarkError.noCountedTicks(scene: scene.name, scriptedTicks: scriptedTicks,
                                                      uncountedScriptedTicks: uncountedScriptedTicks)
    }
    if let audioPlayback {
        scene.setAudioPlayback(audioPlayback)
    }
    try scene.prepare()

    for i in 0..<scene.warmUpCount {
        let input = scene.input(for: i)
        let viewport = try scene.currentViewport()
        try scene.advanceTick(horizontal: input.horizontal, jump: input.jump,
                              activeChunks: scene.activeChunks(for: viewport))
    }

    var perTickCounts = [UInt64]()
    perTickCounts.reserveCapacity(scriptedTicks - uncountedScriptedTicks)

    var viewport: FixtureViewport?
    if !scene.recreatesViewportEachTick {
        viewport = try scene.currentViewport()
    }

    for index in 0..<scriptedTicks {
        let input = scene.input(for: index)
        if scene.recreatesViewportEachTick {
            viewport = try scene.currentViewport()
        }
        let activeChunks = scene.activeChunks(for: viewport!)

        if index >= uncountedScriptedTicks {
            let count = try meter.count {
                try scene.advanceTick(horizontal: input.horizontal, jump: input.jump,
                                      activeChunks: activeChunks)
            }
            perTickCounts.append(count.total)
        } else {
            try scene.advanceTick(horizontal: input.horizontal, jump: input.jump,
                                  activeChunks: activeChunks)
        }
        let snapshot = scene.snapshot
        let (pixels, _) = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport!,
                                                  character: scene.character)
        _ = pixels // keep rasterization work live, as runScene does
    }

    try scene.validate()
    return AllocationBenchmarkRun(sceneName: scene.name, schedule: schedule,
                                  uncountedTicks: scene.warmUpCount + uncountedScriptedTicks,
                                  perTickCounts: perTickCounts, digest: scene.finalDigest,
                                  audioEvents: audioPlayback?.eventCount)
}

/// Runs every scene under scan, phased-1 and phased-4 and prints one line per
/// run once all runs finished and the meter recalibrated. Any failing run,
/// except an exempt scene leaving `.playing`, or a failing final calibration
/// throws before a line is printed. Exits 1 after printing every line when a
/// scene's phased runs on one and four workers disagree, naming what differed.
/// With `audioSink` each run gets a fresh `CountingAudioPlayback`.
func runAllocationsMode(audioSink: Bool) throws {
    let meter = try AllocationMeter()
    defer { meter.remove() }

    var schedules: [SimulationSchedule] = [.scan]
    for workers in allocationBenchmarkWorkerCounts {
        schedules.append(try .phased(workers: workers))
    }

    var results: [AllocationBenchmarkResult] = []
    var disagreeingScenes: [String] = []
    for makeScene in allocationBenchmarkScenes {
        var phasedResults: [AllocationBenchmarkResult] = []
        var sceneName = ""
        for schedule in schedules {
            let scene = try makeScene(schedule)
            sceneName = scene.name
            let audioPlayback = audioSink ? CountingAudioPlayback() : nil
            let result = try allocationResult(sceneName: scene.name, schedule: schedule) {
                try runAllocationScene(scene, schedule: schedule, meter: meter, audioPlayback: audioPlayback)
            }
            results.append(result)
            if schedule.phasedWorkerCount != nil {
                phasedResults.append(result)
            }
        }
        if let disagreement = phasedAllocationDisagreement(phasedResults[0], phasedResults[1]) {
            disagreeingScenes.append("\(sceneName) (\(disagreement))")
        }
    }

    try meter.verifyCalibration()
    meter.remove()

    for result in results {
        print(result.line)
    }
    if !disagreeingScenes.isEmpty {
        let message = "Error: phased results differ between worker counts in \(disagreeingScenes.joined(separator: ", "))\n"
        FileHandle.standardError.write(message.data(using: .utf8)!)
        exit(1)
    }
}
