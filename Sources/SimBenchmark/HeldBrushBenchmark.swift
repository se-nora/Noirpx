/// `SimBenchmark --held-brush`: what a held material brush adds to a Cave Run
/// tick. Each arm runs cave_run_512x256 on four phased workers for 600 ticks,
/// and the painting arms queue one `BrushAction.held` stroke before every
/// tick, as the app's worker does. The verdict judges the instructions the
/// process retired inside the advance against `TickWork.boundInstructions`;
/// wall times are printed for information. A second run with the core's tick
/// pass hook splits the same ticks into passes, and both runs must end on the
/// same digest.

import Foundation
import GamePresentation
import SimulationCore

/// The scene every arm runs.
private let heldBrushSceneName = "cave_run_512x256"

/// A copy of `simulationActiveLongEdgeCells` in
/// AppleHost/SimulationWorker.swift, which SimBenchmark cannot import; change
/// it with that constant.
private let heldBrushSimulationLongEdgeCells = 300

enum HeldBrushArm: String, CaseIterable {
    case none
    case sandRadius1 = "sand_r1"
    case sandRadius16 = "sand_r16"
    case waterRadius16 = "water_r16"

    var brush: (material: Material, radius: Int)? {
        switch self {
        case .none: return nil
        case .sandRadius1: return (.sand, 1)
        case .sandRadius16: return (.sand, 16)
        case .waterRadius16: return (.water, 16)
        }
    }
}

/// Why an arm fails the run. Going over the bound is not a failure.
enum HeldBrushFailure: Error, Equatable, CustomStringConvertible {
    case instructionsUnavailable(String)
    case paintedNothing
    /// The run left `.playing` or completed the level.
    case notPlaying(tick: Int)
    case digestMismatch
    /// Any other error thrown by a run.
    case runFailed(String)

    var description: String {
        switch self {
        case .instructionsUnavailable(let reason):
            return "instructions unavailable: \(reason)"
        case .paintedNothing:
            return "the brush painted no cell"
        case .notPlaying(let tick):
            return "the run stopped playing at tick \(tick)"
        case .digestMismatch:
            return "the pass hook changed the digest"
        case .runFailed(let reason):
            return "the run failed: \(reason)"
        }
    }
}

/// Adapts the throwing process counter to `TickPassRecorder`'s clock, which
/// cannot throw and subtracts with trapping arithmetic.
final class InstructionClock {
    private let read: () throws -> StreamingBenchmark.ProcessWorkCounters
    private var last: UInt64 = 0
    /// The first failed or backwards read.
    private(set) var failure: String?

    init(read: @escaping () throws -> StreamingBenchmark.ProcessWorkCounters) {
        self.read = read
    }

    /// Instructions retired so far; after a failed or backwards read, the last
    /// good value.
    func now() -> UInt64 {
        do {
            let instructions = try read().instructions
            if instructions >= last {
                last = instructions
            } else {
                failure = failure ?? "the instruction counter went backwards"
            }
        } catch {
            failure = failure ?? "\(error)"
        }
        return last
    }
}

/// One run of an arm.
struct HeldBrushRun {
    /// Instructions per tick; unavailable in a hooked run.
    var work: StreamingBenchmark.TickWork
    /// Wall time of each tick; empty in a hooked run.
    var wallMicroseconds: [UInt64]
    /// Instructions of each pass of each tick; empty without the hook.
    var passSamples: [TickPassSample]
    var counterFailure: String?
    var paintedCells: Int
    var digest: UInt64
}

/// The brush cursor at `tick`, relative to the character's camera center.
///
/// A radius-16 disk reaches 15 cells, so it starts at least 15 columns right of
/// the center while the body ends 2 columns right of it. The distance matters:
/// water replaces the ground it is painted on, and from 18 columns out the
/// character on seed 42 sinks to the exit and completes the level. At spawn the
/// disk's top row is the world's top row at the highest; further up it would
/// paint outside the world, which the engine allows but play does not aim at.
/// The sweep keeps radius 1 reaching new cells.
func heldBrushCursorOffset(tick: Int) -> (dx: Int, dy: Int) {
    let phase = tick % 16
    let sweep = phase <= 8 ? phase : 16 - phase
    return (dx: 30 + 3 * sweep, dy: (tick / 16) % 5 - 2)
}

/// The app's simulated region around `cameraCenter`; also the stroke's clip.
/// - Throws: `BenchmarkError.viewportCreationFailed`.
func heldBrushRegion(cameraCenter: CellPosition, worldBounds: FixtureViewport.CellRange) throws -> ChunkRegion {
    guard let viewport = FixtureViewport(drawableWidth: 480, drawableHeight: 270, center: cameraCenter,
                                         longEdgeCells: heldBrushSimulationLongEdgeCells,
                                         worldBounds: worldBounds) else {
        throw BenchmarkError.viewportCreationFailed
    }
    return viewport.activeChunks
}

/// The cells of `rows` a `material` brush changes, by the engine's rules: inside
/// `region`, outside the body for blocking materials, and neither already
/// `material` nor indestructible. Cells outside the world count: the engine
/// paints them.
func heldBrushPaintedCells(rows: [BrushRow], material: Material, region: ChunkRegion,
                           bodyContains: (CellPosition) -> Bool,
                           materialAt: (CellPosition) throws -> Material) rethrows -> Int {
    var count = 0
    for row in rows {
        for x in row.x {
            let cell = CellPosition(x: x, y: row.y)
            guard region.contains(ChunkPosition(cell: cell)),
                  !(material.blocksCharacter && bodyContains(cell)) else { continue }
            let current = try materialAt(cell)
            if current != material && !current.isIndestructible {
                count += 1
            }
        }
    }
    return count
}

/// Runs `arm` for `ticks` of the scripted input. The stroke is queued and its
/// cells are counted before each tick's measured window, which holds only the
/// advance. With `hooked` the window is split into passes instead of being
/// timed.
/// - Throws: `HeldBrushFailure.notPlaying`, or what the run throws.
func runHeldBrushArm(
    _ arm: HeldBrushArm, seed: UInt64 = 42, workers: Int = tickPassWorkerCount, ticks: Int = 600,
    hooked: Bool,
    cursorOffset: (Int) -> (dx: Int, dy: Int) = heldBrushCursorOffset,
    readCounters: @escaping () throws -> StreamingBenchmark.ProcessWorkCounters =
        StreamingBenchmark.ProcessWorkCounters.current
) throws -> HeldBrushRun {
    precondition((1...600).contains(ticks), "the scripted input has 600 ticks")
    let scene = try CaveRun512x256Scene(seed: seed, schedule: .phased(workers: workers))
    scene.setAudioPlayback(CountingAudioPlayback())

    var meter = StreamingBenchmark.TickWorkMeter(capacity: ticks, read: readCounters)
    let clock = InstructionClock(read: readCounters)
    let recorder = hooked ? TickPassRecorder(clock: clock.now) : nil
    if let recorder {
        scene.setTickPassHook { recorder.record($0) }
    }

    var wallMicroseconds = [UInt64]()
    wallMicroseconds.reserveCapacity(hooked ? 0 : ticks)
    var passSamples = [TickPassSample]()
    passSamples.reserveCapacity(hooked ? ticks : 0)
    var paintedCells = 0
    var trail = PaintedBlastTrail()

    for tick in 0..<ticks {
        guard let character = scene.character else {
            throw HeldBrushFailure.runFailed("the scene has no character")
        }
        let center = character.cameraCenter
        let extents = scene.worldExtents
        let region = try heldBrushRegion(
            cameraCenter: center,
            worldBounds: FixtureViewport.CellRange(x: extents.minX...extents.maxX, y: extents.minY...extents.maxY))
        // The app's worker holds the previous snapshot during the advance, so
        // the measured tick pays the same copy-on-write cost.
        let before = scene.snapshot

        if let brush = arm.brush {
            let offset = cursorOffset(tick)
            let action = BrushAction.held(
                paintHeld: true, paintCell: CellPosition(x: center.x + offset.dx, y: center.y + offset.dy),
                paintPressed: false, paintPressCell: nil, brushRadius: brush.radius, explosionSelected: false,
                material: brush.material, trail: &trail)
            if case .stroke(let from, let to, let radius, let material) = action {
                paintedCells += try heldBrushPaintedCells(
                    rows: BrushShape.strokeRows(from: from, to: to, radius: radius), material: material,
                    region: region, bodyContains: character.contains,
                    materialAt: { try before.material(at: $0) })
                try scene.enqueuePaintStroke(from: from, to: to, radius: radius, material: material, clip: region)
            }
        }

        let input = scene.input(for: tick)
        var wallStart: UInt64 = 0
        if let recorder {
            recorder.beginTick()
        } else {
            meter.begin()
            wallStart = nowMicroseconds()
        }
        let advanced = Result {
            try scene.advanceTick(horizontal: input.horizontal, jump: input.jump, activeChunks: region)
        }
        // Close the window before anything reads the scene: the first snapshot
        // read after an advance does work of its own.
        var sample: Result<TickPassSample, any Error>?
        if let recorder {
            sample = Result { try recorder.endTick() }
        } else {
            let wallEnd = nowMicroseconds()
            meter.end()
            wallMicroseconds.append(wallEnd - wallStart)
        }
        withExtendedLifetime(before) {}

        do {
            try advanced.get()
        } catch BenchmarkError.sceneNotPlaying {
            throw HeldBrushFailure.notPlaying(tick: tick)
        }
        // A completed level stays `.playing` and ignores later advances.
        guard !scene.isLevelComplete, scene.snapshot.tick == before.tick + 1 else {
            throw HeldBrushFailure.notPlaying(tick: tick)
        }
        if let sample {
            passSamples.append(try sample.get())
        }
    }

    var work = StreamingBenchmark.TickWork()
    var counterFailure = clock.failure
    if !hooked {
        work = meter.report
        if case .unavailable(let reason) = work.counter {
            counterFailure = reason
        }
    }
    return HeldBrushRun(work: work, wallMicroseconds: wallMicroseconds, passSamples: passSamples,
                        counterFailure: counterFailure, paintedCells: paintedCells, digest: scene.finalDigest)
}

/// The two runs of one arm: judged figures from `unhooked`, pass rows from
/// `hooked`.
struct HeldBrushReport {
    let arm: HeldBrushArm
    let unhooked: HeldBrushRun
    let hooked: HeldBrushRun

    private var hookedCounterFailure: String? {
        if let failure = hooked.counterFailure { return failure }
        return hooked.passSamples.allSatisfy { $0.total == 0 } ? "the hooked run counted 0 instructions" : nil
    }

    private var digestsMatch: Bool {
        unhooked.digest == hooked.digest
    }

    var failures: [HeldBrushFailure] {
        var failures: [HeldBrushFailure] = []
        for reason in [unhooked.counterFailure, hookedCounterFailure].compactMap({ $0 }) {
            let failure = HeldBrushFailure.instructionsUnavailable(reason)
            if !failures.contains(failure) {
                failures.append(failure)
            }
        }
        if arm.brush != nil && unhooked.paintedCells == 0 {
            failures.append(.paintedNothing)
        }
        if !digestsMatch {
            failures.append(.digestMismatch)
        }
        return failures
    }

    /// The arm's line, then one line per pass in enum order.
    var lines: [String] {
        [armLine] + TickPass.allCases.map(passLine)
    }

    private var armLine: String {
        let readable = unhooked.counterFailure == nil
        let instructions = unhooked.work.instructions
        let wall = StreamingBenchmark.Percentiles(unhooked.wallMicroseconds)
        let bound = StreamingBenchmark.TickWork.boundInstructions
        let withinBound = instructions.p95 <= bound ? "yes" : "no"
        return "\(heldBrushLinePrefix(arm)) WORKERS=\(tickPassWorkerCount) " +
            "TICKS=\(unhooked.wallMicroseconds.count) " +
            "P50_INSTRUCTIONS=\(readable ? "\(instructions.p50)" : "unavailable") " +
            "P95_INSTRUCTIONS=\(readable ? "\(instructions.p95)" : "unavailable") " +
            "BOUND_INSTRUCTIONS=\(bound) WITHIN_BOUND=\(readable ? withinBound : "unavailable") " +
            "P50_TICK_US=\(wall.p50) P95_TICK_US=\(wall.p95) PAINTED_CELLS=\(unhooked.paintedCells) " +
            "DIGEST=\(String(format: "%016llx", unhooked.digest)) DIGEST_MATCH=\(digestsMatch ? "yes" : "no")"
    }

    private func passLine(_ pass: TickPass) -> String {
        let row = StreamingBenchmark.Percentiles(hooked.passSamples.map { $0.perPass[pass.rawValue] })
        let readable = hookedCounterFailure == nil
        return "\(heldBrushLinePrefix(arm)) WORKERS=\(tickPassWorkerCount) PASS=\(pass) " +
            "KIND=\(pass == .materialWorkers ? "parallel" : "serial") " +
            "P50_INSTRUCTIONS=\(readable ? "\(row.p50)" : "unavailable") " +
            "P95_INSTRUCTIONS=\(readable ? "\(row.p95)" : "unavailable")"
    }
}

private func heldBrushLinePrefix(_ arm: HeldBrushArm) -> String {
    "SCENE=\(heldBrushSceneName) MODE=held-brush ARM=\(arm.rawValue)"
}

func heldBrushExitStatus(_ failures: [HeldBrushFailure]) -> Int32 {
    failures.isEmpty ? 0 : 1
}

/// Runs one arm unhooked, then hooked (`run(false)`, `run(true)`). A thrown
/// error becomes the arm's only line and one failure; it never propagates.
func measureHeldBrushArm(_ arm: HeldBrushArm, run: (Bool) throws -> HeldBrushRun)
    -> (lines: [String], failures: [HeldBrushFailure]) {
    do {
        let unhooked = try run(false)
        let report = HeldBrushReport(arm: arm, unhooked: unhooked, hooked: try run(true))
        return (report.lines, report.failures)
    } catch {
        let failure = error as? HeldBrushFailure ?? .runFailed("\(error)")
        return (["\(heldBrushLinePrefix(arm)) FAILED=\(failure)"], [failure])
    }
}

/// Runs and prints every arm, then each failure on standard error.
/// - Returns: the process exit status.
func runHeldBrushMode() -> Int32 {
    var failures: [(arm: HeldBrushArm, failure: HeldBrushFailure)] = []
    for arm in HeldBrushArm.allCases {
        let result = measureHeldBrushArm(arm) { try runHeldBrushArm(arm, hooked: $0) }
        for line in result.lines {
            print(line)
        }
        failures += result.failures.map { (arm: arm, failure: $0) }
    }
    for (arm, failure) in failures {
        FileHandle.standardError.write(Data("Error: held-brush \(arm.rawValue): \(failure)\n".utf8))
    }
    return heldBrushExitStatus(failures.map(\.failure))
}
