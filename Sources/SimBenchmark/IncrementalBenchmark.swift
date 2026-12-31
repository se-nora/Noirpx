/// Incremental snapshot measurement for `SimBenchmark --incremental` and
/// `IncrementalSnapshotTests`.
///
/// Gated values (dirty counts, ratios, precision tallies, digests) depend only
/// on the scene's seed and input script. Publish and draw timings are
/// wall-clock proxies for reporting only and are never asserted.

import Foundation
import GamePresentation
import SimulationCore

/// Measured ticks per scene in `--incremental` mode and the dirty-precision gates.
let incrementalMeasuredTicks = 1000

/// A benchmark scene that publishes incremental snapshots and drains them, which
/// the app host does not. Exactly two conformers (SandAvalancheScene, CaveRunScene); no
/// default implementations.
protocol IncrementalPublishingScene: BenchmarkScene {
    /// The incremental payload of the completed tick; read after `snapshot`.
    var incrementalSnapshot: IncrementalSnapshot { get }
    /// `takeDirtyChunks()` + `takeRemovedChunks()`; read both snapshots first.
    func drainIncrementalChanges()
}

enum IncrementalBenchmarkError: Error, CustomStringConvertible {
    case emptyActiveRegion(scene: String, tick: UInt64)
    case emptyLiveSet(scene: String, tick: UInt64)
    case sampleCountMismatch(scene: String, expected: Int, actual: Int)
    case noDirtyTicks(scene: String)
    case noComparableDirtyChunks(scene: String)
    case digestsNotVerified(scene: String)
    case drawProxyNotMeasured(scene: String)

    var description: String {
        switch self {
        case .emptyActiveRegion(let scene, let tick):
            return "\(scene): active region has no chunks before advancing past last published tick \(tick); dirty/active ratio undefined"
        case .emptyLiveSet(let scene, let tick):
            return "\(scene): no live chunks at tick \(tick); dirty/live ratio undefined"
        case .sampleCountMismatch(let scene, let expected, let actual):
            return "\(scene): expected \(expected) per-tick samples, got \(actual)"
        case .noDirtyTicks(let scene):
            return "\(scene): no tick published a dirty chunk; measurement is vacuous"
        case .noComparableDirtyChunks(let scene):
            return "\(scene): no dirty chunk had a previous published chunk; precision gate is vacuous"
        case .digestsNotVerified(let scene):
            return "\(scene): run did not verify digests; digestMatch cannot be reported"
        case .drawProxyNotMeasured(let scene):
            return "\(scene): run did not measure the draw proxy; rendererDrawTime cannot be reported"
        }
    }
}

/// Per-tick samples and totals of one `runIncrementalScene` call.
struct IncrementalRun {
    let sceneName: String
    let ticks: Int
    /// dirty.count / activeChunks.chunkCount (tripwire).
    let dirtyRatios: [Double]
    /// dirty.count / allKeys.count (reported).
    let dirtyLiveRatios: [Double]
    /// incremental.dirty.count (live positions only).
    let dirtyChunkCounts: [Int]
    /// activeChunks.chunkCount, the same value passed to `advanceTick`.
    let activeChunkCounts: [Int]
    /// incremental.allKeys.count.
    let liveChunkCounts: [Int]
    /// Σ over ticks of `DirtyChunkPrecision.tally` spurious counts.
    let spuriousDirtyCount: Int
    /// Σ over ticks of comparable dirty chunks; > 0 guaranteed by the runner.
    let comparableDirtyCount: Int
    /// SimulationCore publish proxy per tick, integer µs.
    let publishMicroseconds: [UInt64]
    /// CPU rasterization proxy per tick, integer µs; empty unless measuresDrawProxy.
    let drawProxyMicroseconds: [UInt64]
    /// Empty unless verifiesDigests.
    let digestSamples: [DigestInvarianceSample]
    /// Keeps the proxy's raster work alive; not reported.
    let drawProxySink: UInt64

    var spuriousDirtyFraction: Double {
        Double(spuriousDirtyCount) / Double(comparableDirtyCount)
    }

    /// Throws digestsNotVerified if digestSamples is empty, then drawProxyNotMeasured if
    /// drawProxyMicroseconds is empty. Never fabricates zero metrics.
    func result() throws -> IncrementalSceneResult {
        guard !digestSamples.isEmpty else {
            throw IncrementalBenchmarkError.digestsNotVerified(scene: sceneName)
        }
        guard !drawProxyMicroseconds.isEmpty else {
            throw IncrementalBenchmarkError.drawProxyNotMeasured(scene: sceneName)
        }
        guard let liveChunksMax = liveChunkCounts.max(),
              let activeChunksMin = activeChunkCounts.min() else {
            throw IncrementalBenchmarkError.sampleCountMismatch(scene: sceneName, expected: ticks, actual: 0)
        }
        let dirty = Metrics.percentilesDouble(dirtyRatios)
        let dirtyLive = Metrics.percentilesDouble(dirtyLiveRatios)
        let publish = Metrics.percentiles(publishMicroseconds)
        let draw = Metrics.percentiles(drawProxyMicroseconds)
        return IncrementalSceneResult(
            scene: sceneName,
            dirtyChunkRatioP50: dirty.p50,
            dirtyChunkRatioP95: dirty.p95,
            publishTimeP50: publish.p50,
            publishTimeP95: publish.p95,
            rendererDrawTimeP50: draw.p50,
            rendererDrawTimeP95: draw.p95,
            digestMatch: digestSamples.allSatisfy(\.matches),
            dirtyLiveRatioP50: dirtyLive.p50,
            dirtyLiveRatioP95: dirtyLive.p95,
            liveChunksMax: liveChunksMax,
            activeChunksMin: activeChunksMin,
            spuriousDirtyCount: spuriousDirtyCount,
            comparableDirtyCount: comparableDirtyCount,
            spuriousDirtyFraction: spuriousDirtyFraction
        )
    }
}

/// `scene` + 7 goal keys + 7 additive keys (15 JSON keys). Property names are
/// the JSON keys. Times are integer µs; ratios and the fraction are in [0, 1].
struct IncrementalSceneResult: Encodable {
    let scene: String
    /// dirty / active chunk slots.
    let dirtyChunkRatioP50: Double
    let dirtyChunkRatioP95: Double
    /// SimulationCore publish proxy, µs.
    let publishTimeP50: UInt64
    let publishTimeP95: UInt64
    /// CPU rasterization proxy, µs.
    let rendererDrawTimeP50: UInt64
    let rendererDrawTimeP95: UInt64
    let digestMatch: Bool
    /// dirty / live chunks.
    let dirtyLiveRatioP50: Double
    let dirtyLiveRatioP95: Double
    let liveChunksMax: Int
    let activeChunksMin: Int
    let spuriousDirtyCount: Int
    let comparableDirtyCount: Int
    let spuriousDirtyFraction: Double

    /// One JSON object with sorted keys on a single line, no trailing newline.
    func jsonLine() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(self), as: UTF8.self)
    }
}

/// Monotonic wall-clock nanoseconds, for benchmark reporting only.
func nowNanoseconds() -> UInt64 {
    DispatchTime.now().uptimeNanoseconds
}

/// Runs `scene` for `ticks` measured ticks, publishing and draining the
/// incremental payload every tick. The app host publishes without draining.
///
/// Warm-up matches `runScene`. Each measured tick: advance, then time
/// `snapshot` + `incrementalSnapshot` and the drain (publish proxy). The
/// second same-tick `snapshot` for digest checks and the precision tally run
/// outside the timed segments. Fails closed on vacuous or undefined measurements.
func runIncrementalScene(_ scene: some IncrementalPublishingScene,
                         ticks: Int,
                         verifiesDigests: Bool,
                         measuresDrawProxy: Bool) throws -> IncrementalRun {
    try scene.prepare()
    for index in 0..<scene.warmUpCount {
        let input = scene.input(for: index)
        let viewport = try scene.currentViewport()
        try scene.advanceTick(horizontal: input.horizontal, jump: input.jump,
                              activeChunks: scene.activeChunks(for: viewport))
    }
    let fixedViewport: FixtureViewport? = try scene.recreatesViewportEachTick ? nil : scene.currentViewport()

    let primed = scene.snapshot
    var checker = DigestInvarianceChecker(primedWith: primed)
    var previousPublished = primed
    scene.drainIncrementalChanges()

    var dirtyRatios = [Double]()
    var dirtyLiveRatios = [Double]()
    var dirtyChunkCounts = [Int]()
    var activeChunkCounts = [Int]()
    var liveChunkCounts = [Int]()
    var publishMicroseconds = [UInt64]()
    var drawProxyMicroseconds = [UInt64]()
    var digestSamples = [DigestInvarianceSample]()
    dirtyRatios.reserveCapacity(ticks)
    dirtyLiveRatios.reserveCapacity(ticks)
    dirtyChunkCounts.reserveCapacity(ticks)
    activeChunkCounts.reserveCapacity(ticks)
    liveChunkCounts.reserveCapacity(ticks)
    publishMicroseconds.reserveCapacity(ticks)
    if measuresDrawProxy { drawProxyMicroseconds.reserveCapacity(ticks) }
    if verifiesDigests { digestSamples.reserveCapacity(ticks) }
    var spuriousTotal = 0
    var comparableTotal = 0
    var drawProxySink: UInt64 = 0

    for index in 0..<ticks {
        let viewport = try fixedViewport ?? scene.currentViewport()
        let activeChunks = scene.activeChunks(for: viewport)
        guard activeChunks.chunkCount > 0 else {
            throw IncrementalBenchmarkError.emptyActiveRegion(scene: scene.name, tick: previousPublished.tick)
        }
        let input = scene.input(for: index)
        try scene.advanceTick(horizontal: input.horizontal, jump: input.jump, activeChunks: activeChunks)

        let t0 = nowNanoseconds()
        let first = scene.snapshot
        let incremental = scene.incrementalSnapshot
        let t1 = nowNanoseconds()
        if verifiesDigests {
            let second = scene.snapshot
            digestSamples.append(checker.check(first: first, second: second, incremental: incremental))
        }
        let t2 = nowNanoseconds()
        scene.drainIncrementalChanges()
        let t3 = nowNanoseconds()
        publishMicroseconds.append(((t1 - t0) + (t3 - t2)) / 1_000)

        let liveCount = incremental.allKeys.count
        guard liveCount > 0 else {
            throw IncrementalBenchmarkError.emptyLiveSet(scene: scene.name, tick: first.tick)
        }
        let dirtyCount = incremental.dirty.count
        dirtyChunkCounts.append(dirtyCount)
        activeChunkCounts.append(activeChunks.chunkCount)
        liveChunkCounts.append(liveCount)
        dirtyRatios.append(Double(dirtyCount) / Double(activeChunks.chunkCount))
        dirtyLiveRatios.append(Double(dirtyCount) / Double(liveCount))

        let tally = DirtyChunkPrecision.tally(dirty: incremental.dirty, previous: previousPublished)
        spuriousTotal += tally.spurious
        comparableTotal += tally.comparable
        previousPublished = first

        if measuresDrawProxy {
            let d0 = nowNanoseconds()
            drawProxySink &+= rendererCPUProxy(snapshot: first, incremental: incremental)
            let d1 = nowNanoseconds()
            drawProxyMicroseconds.append((d1 - d0) / 1_000)
        }
    }

    var perTickCounts = [dirtyRatios.count, dirtyLiveRatios.count, dirtyChunkCounts.count,
                         activeChunkCounts.count, liveChunkCounts.count, publishMicroseconds.count]
    if measuresDrawProxy { perTickCounts.append(drawProxyMicroseconds.count) }
    if verifiesDigests { perTickCounts.append(digestSamples.count) }
    if let mismatch = perTickCounts.first(where: { $0 != ticks }) {
        throw IncrementalBenchmarkError.sampleCountMismatch(scene: scene.name, expected: ticks, actual: mismatch)
    }
    guard dirtyChunkCounts.contains(where: { $0 > 0 }) else {
        throw IncrementalBenchmarkError.noDirtyTicks(scene: scene.name)
    }
    guard comparableTotal > 0 else {
        throw IncrementalBenchmarkError.noComparableDirtyChunks(scene: scene.name)
    }
    try scene.validate()

    return IncrementalRun(
        sceneName: scene.name,
        ticks: ticks,
        dirtyRatios: dirtyRatios,
        dirtyLiveRatios: dirtyLiveRatios,
        dirtyChunkCounts: dirtyChunkCounts,
        activeChunkCounts: activeChunkCounts,
        liveChunkCounts: liveChunkCounts,
        spuriousDirtyCount: spuriousTotal,
        comparableDirtyCount: comparableTotal,
        publishMicroseconds: publishMicroseconds,
        drawProxyMicroseconds: drawProxyMicroseconds,
        digestSamples: digestSamples,
        drawProxySink: drawProxySink
    )
}

/// CPU work of MetalRenderer.draw's incremental branch before compositing
/// (AppleHost/MetalRenderer.swift:402-427): rasterize every dirty chunk, then
/// rescan `snapshot.fullChunks` filtered by `allKeys` for shimmer materials or
/// burning pitch/oil and re-rasterize those. Excludes texture uploads, atlas
/// bookkeeping, the viewport composite, overlays and all GPU work. Empty
/// cells show the first cave level's biome background, as the app's Cave Run
/// does. Returns a data-dependent sink so the raster work cannot be discarded.
func rendererCPUProxy(snapshot: SimulationSnapshot, incremental: IncrementalSnapshot) -> UInt64 {
    let background = BackgroundBiomeSource.cave(CaveBiomeRoster.biomeName(forLevel: 1))
    var sink: UInt64 = 0
    func consume(_ pixels: [UInt8]) {
        sink &+= UInt64(pixels.count) &+ UInt64(pixels[0]) &+ UInt64(pixels[pixels.count - 1])
    }
    for chunk in incremental.dirty {
        consume(FixturePixels.rasterizeChunk(chunk: chunk, frame: snapshot.tick, background: background))
    }
    for chunk in snapshot.fullChunks where incremental.allKeys.contains(chunk.position) {
        var hasShimmer = false
        for (index, material) in chunk.cells.enumerated() {
            if FixturePixels.isShimmerMaterial[Int(material.rawValue)] {
                hasShimmer = true
                break
            }
            if (material == .pitch || material == .oil),
               chunk.thermalStates[index].isBurning {
                hasShimmer = true
                break
            }
        }
        if hasShimmer {
            consume(FixturePixels.rasterizeChunk(chunk: chunk, frame: snapshot.tick, background: background))
        }
    }
    return sink
}
