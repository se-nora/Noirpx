/// SimBenchmark - Repeatable Release simulation benchmark for Noirpx.
///
/// Runs seeded scenes for 600 measured ticks each and prints one
/// machine-readable line per scene with p50/p95/max tick time, snapshot
/// publish time, and FixturePixels rasterization time. Pass --digest to also
/// print each scene's final snapshot digest as 16 hex characters. Pass
/// --audio-sink to count each scene's audio events and append AUDIO_EVENTS=<n>
/// to its SCENE line.
/// Pass --incremental alone to run sand_avalanche and cave_run for 1000 ticks
/// each and print one JSON line per scene with incremental-snapshot metrics.
/// Pass --phased, optionally with --audio-sink, to run the seven phased-benchmark
/// scenes (three dense, idle_cave, cave_run_512x256, thermal_stress and
/// lava_band) under the phased schedule on one, two and four workers; each run line
/// carries the run's final acting-cell count and INSTRUCTIONS=<n>, the
/// instructions the whole process retired over the run (prepare, warm-up,
/// measured ticks, all threads); a failed or zero counter read exits 1
/// (PhasedBenchmark.swift).
/// Pass --streaming alone, optionally with --screenshots <dir>, to drive the
/// streamed world's descent, traverse and per-band dwell
/// (StreamingBenchmark.swift).
/// Pass --streaming-priority alone to drive the streamed world's descent with
/// priority-driven residency (StreamingPriorityBenchmark.swift).
/// Pass --allocations, optionally with --audio-sink, to count heap allocations
/// per tick for the regular scenes under phased on one and four workers
/// (AllocationBenchmark.swift).
/// Pass --snapshot-churn alone to check chunk-array allocations per tick on the
/// publish path against their budget; exits 1 when a scene is over it
/// (SnapshotChurnBenchmark.swift).
/// Pass --snapshot-attribution alone to print the heap bytes per tick of each
/// window of the same publish path, for information
/// (SnapshotAttributionBenchmark.swift).
/// Pass --thermal-idle alone to print the phase changes, acting-cell peak and
/// save size of an idle streamed run at two spots; exits 1 when a peak is over
/// the acting-cell budget (ThermalIdleBenchmark.swift).
/// Pass --tick-passes alone to time the --phased scenes on four workers pass by
/// pass, always with a counting audio sink; exits 1 when the pass hook changes
/// a digest (TickPassBenchmark.swift).
/// Pass --held-brush alone to measure what a held material brush adds to a Cave
/// Run tick, in instructions, per brush arm; exits 1 when an arm cannot be
/// measured, paints nothing or the pass hook changes a digest
/// (HeldBrushBenchmark.swift).
/// Pass --discovery-scan alone to print the time and heap allocations of the
/// host's material discovery scan and of the loop it replaced on the same
/// snapshots of a cave run and a moving streamed world; exits non-zero when
/// they find different materials (DiscoveryScanBenchmark.swift).
///
/// Usage: SimBenchmark [--digest] [--motion-10k] [--audio-sink] | --incremental | --phased [--audio-sink]
///        | --streaming [--screenshots <dir>] | --streaming-priority | --allocations [--audio-sink]
///        | --snapshot-churn | --snapshot-attribution | --thermal-idle | --tick-passes | --held-brush
///        | --discovery-scan
//
// The simulation core stays independent of clocks; this harness owns the
// wall-clock timing used only for benchmark reporting.

import Foundation
import GamePresentation
import SimulationCore

/// Monotonic wall-clock microseconds, for benchmark reporting only.
func nowMicroseconds() -> UInt64 {
    DispatchTime.now().uptimeNanoseconds / 1_000
}

func runScene(_ scene: any BenchmarkScene, measuredTicks: Int,
              audioPlayback: CountingAudioPlayback? = nil) throws -> (
    tickSamples: [UInt64], publishSamples: [UInt64], rasterSamples: [UInt64],
    genTimeMs: UInt64, snapshotBytes: UInt64, peakMemoryMiB: UInt64,
    activeChunkCount: Int, allocatedChunkCount: Int,
    activeMaterialCells: Int, activeMotionCells: Int,
    motionBytes: UInt64, actingCells: Int
) {
    // Generation time: wall-clock around scene init is outside this function;
    // measure init-to-first-tick here as world-gen + stamping cost.
    if let audioPlayback {
        scene.setAudioPlayback(audioPlayback)
    }
    let genStart = nowMicroseconds()
    try scene.prepare()
    let genTimeMs = (nowMicroseconds() - genStart) / 1_000

    // Un-timed warm-up ticks bring the scene to a steady state before measuring.
    // The viewport is rebuilt before every warm-up advance too, so warm-up runs
    // through the same viewport/activeChunks path as measured ticks.
    for i in 0..<scene.warmUpCount {
        let input = scene.input(for: i)
        let viewport = try scene.currentViewport()
        try scene.advanceTick(horizontal: input.horizontal, jump: input.jump,
                              activeChunks: scene.activeChunks(for: viewport))
    }

    var tickSamples = [UInt64]()
    tickSamples.reserveCapacity(measuredTicks)
    var publishSamples = [UInt64]()
    publishSamples.reserveCapacity(measuredTicks)
    var rasterSamples = [UInt64]()
    rasterSamples.reserveCapacity(measuredTicks)

    var viewport: FixtureViewport?
    if !scene.recreatesViewportEachTick {
        viewport = try scene.currentViewport()
    }

    for index in 0..<measuredTicks {
        let input = scene.input(for: index)
        if scene.recreatesViewportEachTick {
            viewport = try scene.currentViewport()
        }
        // The viewport is fixed before t0: its activeChunks bound the advance,
        // and its creation cost stays outside every measured region.
        let activeChunks = scene.activeChunks(for: viewport!)

        let t0 = nowMicroseconds()
        try scene.advanceTick(horizontal: input.horizontal, jump: input.jump,
                              activeChunks: activeChunks)
        let t1 = nowMicroseconds()
        let snapshot = scene.snapshot
        let t2 = nowMicroseconds()
        let pixels = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport!,
                                             character: scene.character).pixels
        _ = pixels // keep rasterization work live
        let t3 = nowMicroseconds()

        tickSamples.append(t1 - t0)
        publishSamples.append(t2 - t1)
        rasterSamples.append(t3 - t2)
    }

    let finalSnapshot = scene.snapshot
    let activeChunks = scene.activeChunks(for: viewport!)
    let snapshotBytes = SnapshotMetrics.estimatedBytes(finalSnapshot)
    let peakMemoryMiB = SnapshotMetrics.peakMemoryMiB()
    let activeMotionCells = SnapshotMetrics.activeMotionCellCount(finalSnapshot, in: activeChunks)
    let activeMaterialCells = SnapshotMetrics.activeMaterialCellCount(finalSnapshot, in: activeChunks)
    let allocatedChunkCount = finalSnapshot.fullChunks.count
    let motionBytes = SnapshotMetrics.motionBytes(finalSnapshot)
    let actingCells = StreamedWorld.actingCellCount(in: finalSnapshot, region: activeChunks)

    try scene.validate()
    return (tickSamples, publishSamples, rasterSamples,
            genTimeMs, snapshotBytes, peakMemoryMiB, activeChunks.chunkCount,
            allocatedChunkCount, activeMaterialCells, activeMotionCells, motionBytes, actingCells)
}

/// Runs sand_avalanche then cave_run for `incrementalMeasuredTicks` each and
/// prints one JSON line per scene. Exits 1 after printing every line when any
/// scene's incremental reconstruction does not match its full snapshot.
func runIncrementalMode() throws {
    let scenes: [any IncrementalPublishingScene] = [
        try SandAvalancheScene(),
        try CaveRunScene(),
    ]
    var firstMismatch: (scene: String, sample: DigestInvarianceSample)?
    for scene in scenes {
        let run = try runIncrementalScene(scene, ticks: incrementalMeasuredTicks,
                                          verifiesDigests: true, measuresDrawProxy: true)
        print(try run.result().jsonLine())
        if firstMismatch == nil, let sample = run.digestSamples.first(where: { !$0.matches }) {
            firstMismatch = (run.sceneName, sample)
        }
    }
    if let mismatch = firstMismatch {
        let message = "Error: digest mismatch in \(mismatch.scene): \(mismatch.sample.diagnostic)\n"
        FileHandle.standardError.write(message.data(using: .utf8)!)
        exit(1)
    }
}

func printUsage() {
    let stderr = FileHandle.standardError
    let msg = """
Usage: SimBenchmark [--digest] [--motion-10k] [--audio-sink] | --incremental | --phased [--audio-sink]
                    | --streaming [--screenshots <dir>] | --streaming-priority | --allocations [--audio-sink]
                    | --snapshot-churn | --snapshot-attribution | --thermal-idle | --tick-passes | --held-brush
                    | --discovery-scan
  --digest  Also print each scene's final snapshot digest (16 hex chars)
  --motion-10k   Run only the warmed 10,000-cell material-motion workload
  --audio-sink   Count each scene's audio events and append AUDIO_EVENTS=<n> to its SCENE line (scene, --phased and --allocations modes)
  --incremental   Print incremental-snapshot JSON lines for sand_avalanche and cave_run (exclusive)
  --phased   Time the three dense scenes, idle_cave, cave_run_512x256, thermal_stress and lava_band under phased on 1, 2 and 4 workers; each run line carries its final ACTING_CELLS=<n> and INSTRUCTIONS=<n>, the instructions the whole process retired over the run (prepare, warm-up, measured ticks, all threads); a failed or zero counter read exits 1 (combines only with --audio-sink)
  --streaming   Drive the streamed world's descent and traverse against its budget (exclusive)
  --screenshots <dir>   With --streaming, also write PNG views of the live snapshot into <dir>
  --streaming-priority   Drive the streamed world's descent with priority-driven residency (exclusive)
  --allocations   Count heap allocations per tick for the regular scenes under phased on 1 and 4 workers (combines only with --audio-sink)
  --snapshot-churn   Check chunk-array allocations per tick on the publish path of a cave and a streamed scene against the budget (exclusive)
  --snapshot-attribution   Print heap allocations and bytes per tick of each window of that publish path, with the size sequences of the last tick (exclusive, informational)
  --thermal-idle   Print the phase changes, acting-cell peak and save size of a streamed run idling 600 ticks on the spawn pad and in the Frozen Vault corridor; a peak over the acting-cell budget exits 1 (exclusive)
  --tick-passes   Time the --phased scenes on 4 workers pass by pass; the counting audio sink is always on; exits 1 when the pass hook changes a digest (exclusive)
  --held-brush   Measure cave_run_512x256 on 4 phased workers with no brush, held sand of radius 1 and 16 and held water of radius 16, in instructions per tick; exits 1 when an arm cannot be measured, paints nothing or the pass hook changes a digest (exclusive)
  --discovery-scan   Compare the material discovery scan with the loop it replaced, in time and heap allocations per scan, on a walking cave run and a moving streamed world (exclusive)
"""
    stderr.write(msg.data(using: .utf8)!)
}

/// Counts the audio events a scene plays, for `--audio-sink`. `play` makes no
/// heap allocation (pinned by a test), so `--allocations --audio-sink` counts
/// only the simulation's own sink cost.
final class CountingAudioPlayback: AudioPlayback, @unchecked Sendable {
    private let lock = NSLock()
    private var count: UInt64 = 0

    func play(_ event: AudioEvent) {
        lock.lock()
        count &+= 1
        lock.unlock()
    }

    var eventCount: UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

func main() throws {
    let digestEnabled: Bool
    let motionOnly: Bool
    let audioSink: Bool
    switch CommandLineMode.parse(arguments: Array(CommandLine.arguments.dropFirst())) {
    case .failure(.audioSinkRequiresSceneMode):
        FileHandle.standardError.write(Data(("SimBenchmark: --audio-sink counts audio events of timed scenes; "
            + "it does not combine with --incremental, --streaming or --streaming-priority\n").utf8))
        printUsage()
        exit(1)
    case .failure:
        printUsage()
        exit(1)
    case .success(.incremental):
        try runIncrementalMode()
        return
    case .success(.phased(let audioSink)):
        try runPhasedMode(audioSink: audioSink)
        return
    case .success(.streaming(let screenshotsDirectory)):
        try runStreamingMode(screenshotsDirectory: screenshotsDirectory)
        return
    case .success(.streamingPriority):
        try runStreamingPriorityMode()
        return
    case .success(.allocations(let audioSink)):
        try runAllocationsMode(audioSink: audioSink)
        return
    case .success(.snapshotChurn):
        try runSnapshotChurnMode()
        return
    case .success(.thermalIdle):
        try runThermalIdleMode()
        return
    case .success(.snapshotAttribution):
        let status = runSnapshotAttributionMode()
        guard status == 0 else {
            exit(status)
        }
        return
    case .success(.tickPasses):
        try runTickPassMode()
        return
    case .success(.heldBrush):
        let status = runHeldBrushMode()
        guard status == 0 else {
            exit(status)
        }
        return
    case .success(.discoveryScan):
        try runDiscoveryScanMode()
        return
    case .success(.scenes(let motionOnlyFlag, let printsDigests, let audioSinkEnabled)):
        digestEnabled = printsDigests
        motionOnly = motionOnlyFlag
        audioSink = audioSinkEnabled
    }

    let regularScenes: [any BenchmarkScene] = [
        try SandAvalancheScene(),
        try WaterOilPoolScene(),
        try FireOilBurnScene(),
        try IdleCaveScene(),
        try CaveRunScene(),
        try IdleCave512x256Scene(),
        try CaveRun512x256Scene(),
        try IdleCave1024x512Scene(),
        try CaveRun1024x512Scene(),
    ]
    let scenes: [any BenchmarkScene] = motionOnly ? [MaterialMotion10KScene()] : regularScenes

    for scene in scenes {
        let audioPlayback = audioSink ? CountingAudioPlayback() : nil
        let (tickSamples, publishSamples, rasterSamples,
             genTimeMs, snapshotBytes, peakMemoryMiB,
             activeChunkCount, allocatedChunkCount, activeMaterialCells, activeMotionCells, motionBytes,
             actingCells) =
            try runScene(scene, measuredTicks: scene.measuredCount,
                     audioPlayback: audioPlayback)
        let tick = Metrics.percentiles(tickSamples)
        let publish = Metrics.percentiles(publishSamples)
        let raster = Metrics.percentiles(rasterSamples)
        print(
            "SCENE=\(scene.name) TICKS=\(tickSamples.count) P50_TICK_US=\(tick.p50) " +
            "P95_TICK_US=\(tick.p95) MAX_TICK_US=\(tick.max) " +
            "PUBLISH_US=\(publish.p50) RASTER_US=\(raster.p50) " +
            "GEN_TIME_MS=\(genTimeMs) SNAPSHOT_BYTES=\(snapshotBytes) PEAK_MEM_MIB=\(peakMemoryMiB) " +
            "ACTIVE_CHUNKS=\(activeChunkCount) ALLOCATED_CHUNKS=\(allocatedChunkCount) " +
            "ACTIVE_MATERIAL_CELLS=\(activeMaterialCells) ACTIVE_MOTION_CELLS=\(activeMotionCells) " +
            "MOTION_BYTES=\(motionBytes) ACTING_CELLS=\(actingCells)" +
            (audioPlayback.map { " AUDIO_EVENTS=\($0.eventCount)" } ?? "")
        )
        if digestEnabled {
            print("SCENE=\(scene.name) DIGEST=\(String(format: "%016llx", scene.finalDigest))")
        }
    }
}

do {
    try main()
} catch {
    let stderr = FileHandle.standardError
    stderr.write(("Error: \(error)\n").data(using: .utf8)!)
    exit(1)
}
