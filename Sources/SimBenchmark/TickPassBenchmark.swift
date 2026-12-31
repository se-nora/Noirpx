/// `SimBenchmark --tick-passes`: where the time of a phased tick goes, pass by
/// pass, for the five `--phased` scenes on four workers.
///
/// The simulation core reads no clock. It reports each pass boundary through
/// `Simulation.tickPassHook`, and the recorder here reads the clock at every
/// call, so a tick's rows add up exactly to the tick time `runScene` measures.
/// Each scene runs twice from a fresh instance, first without the hook and then
/// with it; the printed rows come from the hooked run.
///
/// Every run has a counting audio sink, so contact detection is part of the
/// tick, as in `--phased --audio-sink`. The loop is a deliberate copy of
/// `runScene`'s, so the timed modes stay unchanged; `TickPassHookTests` pins
/// that both end on the same digest.

import Foundation
import GamePresentation
import SimulationCore

/// Worker count of every tick-pass run.
let tickPassWorkerCount = 4

/// A benchmark scene whose timed tick can report its pass boundaries.
protocol TickPassTimedScene: BenchmarkScene {
    /// Sets `Simulation.tickPassHook` on the scene's simulation.
    func setTickPassHook(_ hook: ((TickPass) -> Void)?)
}

/// The `--phased` scenes in print order, built for a schedule.
let tickPassBenchmarkScenes: [@Sendable (SimulationSchedule) throws -> any TickPassTimedScene] = [
    { try SandAvalancheScene(schedule: $0) },
    { try WaterOilPoolScene(schedule: $0) },
    { try FireOilBurnScene(schedule: $0) },
    { try IdleCaveScene(schedule: $0) },
    { try CaveRun512x256Scene(schedule: $0) },
]

/// Why a tick has no pass times.
enum TickPassError: Error, Equatable, CustomStringConvertible {
    /// The tick reported no pass boundary, so its time belongs to no row.
    case noBoundary

    var description: String {
        switch self {
        case .noBoundary:
            return "a measured tick reported no pass boundary"
        }
    }
}

/// The pass times of one tick, in nanoseconds.
struct TickPassSample: Equatable {
    /// Time per pass, indexed by `TickPass.rawValue`. Adds up to `total`.
    let perPass: [UInt64]
    let total: UInt64

    /// Everything but the parallel worker run.
    var serial: UInt64 {
        total - perPass[TickPass.materialWorkers.rawValue]
    }
}

/// Turns a tick's boundary calls into per-pass times.
final class TickPassRecorder {
    private let clock: () -> UInt64
    private var perPass = [UInt64](repeating: 0, count: TickPass.allCases.count)
    private var start: UInt64 = 0
    private var previous: UInt64 = 0
    private var lastPass: TickPass?

    /// - Parameter clock: Monotonic nanoseconds.
    init(clock: @escaping () -> UInt64) {
        self.clock = clock
    }

    /// Starts a tick. The rows are cleared before the clock is read, so the
    /// copy away from the last sample's array stays outside the tick and
    /// `record` never allocates.
    func beginTick() {
        for index in perPass.indices {
            perPass[index] = 0
        }
        lastPass = nil
        start = clock()
        previous = start
    }

    /// Adds the time since the previous boundary to `pass`.
    func record(_ pass: TickPass) {
        let now = clock()
        perPass[pass.rawValue] += now - previous
        previous = now
        lastPass = pass
    }

    /// Ends the tick. The time after the last boundary belongs to the last
    /// reported pass, so the rows add up to the total.
    /// - Throws: `TickPassError.noBoundary` when no pass was recorded.
    func endTick() throws -> TickPassSample {
        let end = clock()
        guard let lastPass else {
            throw TickPassError.noBoundary
        }
        perPass[lastPass.rawValue] += end - previous
        return TickPassSample(perPass: perPass, total: end - start)
    }
}

/// How many measured ticks published work of the passes that are often idle.
/// Zero means no published work was seen, not that the pass did nothing: a
/// projectile spawned and spent within one tick is never published.
struct TickPassWorkTicks: Equatable {
    /// What can have caused the published flashes of a run.
    enum FlashSource: String, Equatable {
        /// No flash was published.
        case none
        /// No projectile or rigid body was published either.
        case explosions
        /// Projectiles or rigid bodies, which can flash too, were published.
        case undistinguished
    }

    var flash = 0
    var projectiles = 0
    var debris = 0
    var rigidBodies = 0

    var flashSource: FlashSource {
        Self.flashSource(flashTicks: flash, projectileTicks: projectiles, rigidBodyTicks: rigidBodies)
    }

    mutating func count(_ snapshot: SimulationSnapshot) {
        if Self.isNewFlash(snapshot.blastFlash, at: snapshot.tick) { flash += 1 }
        if !snapshot.projectiles.isEmpty { projectiles += 1 }
        if !snapshot.debris.isEmpty { debris += 1 }
        if !snapshot.rigidBodies.isEmpty { rigidBodies += 1 }
    }

    /// Whether `flash` was created at `tick`. A flash is kept for several ticks
    /// with its first tick, and an expired one is replaced by an empty flash
    /// that carries the current tick.
    static func isNewFlash(_ flash: BlastFlash, at tick: UInt64) -> Bool {
        !flash.cells.isEmpty && flash.tick == tick
    }

    static func flashSource(flashTicks: Int, projectileTicks: Int, rigidBodyTicks: Int) -> FlashSource {
        guard flashTicks > 0 else { return .none }
        return projectileTicks == 0 && rigidBodyTicks == 0 ? .explosions : .undistinguished
    }
}

/// One measured run of a scene. Times are nanoseconds.
struct TickPassRun {
    /// Time of each measured `advanceTick`.
    let tickTotals: [UInt64]
    /// Pass times of each measured tick; empty without the hook.
    let samples: [TickPassSample]
    /// Time of reading the scene's snapshot after each tick, outside the tick.
    let publication: [UInt64]
    let digest: UInt64
    /// Audio events the run played, warm-up included.
    let audioEvents: UInt64
    let workTicks: TickPassWorkTicks
}

/// Runs `scene` for `measuredTicks` after its warm-up, timing each tick at the
/// places `runScene` does. With `hooked` the pass hook is attached after the
/// warm-up and every tick is split into its passes.
/// - Throws: `TickPassError.noBoundary`, or what the scene throws.
func runTickPassScene(_ scene: any TickPassTimedScene, measuredTicks: Int, hooked: Bool,
                      audioPlayback: CountingAudioPlayback,
                      clock: @escaping () -> UInt64) throws -> TickPassRun {
    scene.setAudioPlayback(audioPlayback)
    try scene.prepare()

    for i in 0..<scene.warmUpCount {
        let input = scene.input(for: i)
        let viewport = try scene.currentViewport()
        try scene.advanceTick(horizontal: input.horizontal, jump: input.jump,
                              activeChunks: scene.activeChunks(for: viewport))
    }

    var tickTotals = [UInt64]()
    tickTotals.reserveCapacity(measuredTicks)
    var samples = [TickPassSample]()
    samples.reserveCapacity(hooked ? measuredTicks : 0)
    var publication = [UInt64]()
    publication.reserveCapacity(measuredTicks)
    var workTicks = TickPassWorkTicks()

    var viewport: FixtureViewport?
    if !scene.recreatesViewportEachTick {
        viewport = try scene.currentViewport()
    }

    let recorder = hooked ? TickPassRecorder(clock: clock) : nil
    if let recorder {
        scene.setTickPassHook { recorder.record($0) }
    }

    for index in 0..<measuredTicks {
        let input = scene.input(for: index)
        if scene.recreatesViewportEachTick {
            viewport = try scene.currentViewport()
        }
        let activeChunks = scene.activeChunks(for: viewport!)

        if let recorder {
            recorder.beginTick()
            try scene.advanceTick(horizontal: input.horizontal, jump: input.jump,
                                  activeChunks: activeChunks)
            let sample = try recorder.endTick()
            tickTotals.append(sample.total)
            samples.append(sample)
        } else {
            let start = clock()
            try scene.advanceTick(horizontal: input.horizontal, jump: input.jump,
                                  activeChunks: activeChunks)
            let end = clock()
            tickTotals.append(end - start)
        }

        let publicationStart = clock()
        let snapshot = scene.snapshot
        let publicationEnd = clock()
        publication.append(publicationEnd - publicationStart)

        workTicks.count(snapshot)
        let pixels = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport!,
                                             character: scene.character).pixels
        _ = pixels // keep rasterization work live, as runScene does
    }

    try scene.validate()
    return TickPassRun(tickTotals: tickTotals, samples: samples, publication: publication,
                       digest: scene.finalDigest, audioEvents: audioPlayback.eventCount,
                       workTicks: workTicks)
}

/// What `--tick-passes` prints for one scene. Every figure comes from the
/// hooked run, except the unhooked tick time.
struct TickPassReport {
    let sceneName: String
    let unhooked: TickPassRun
    let hooked: TickPassRun

    var digestsMatch: Bool {
        hooked.digest == unhooked.digest
    }

    /// One line per pass in enum order, then publication, the total and the
    /// work ticks. A pass the scene never reports has zero times.
    var lines: [String] {
        TickPass.allCases.map(passLine) + [publicationLine, totalLine, workTicksLine]
    }

    func passLine(_ pass: TickPass) -> String {
        rowLine(name: "\(pass)", kind: Self.kind(of: pass),
                times: hooked.samples.map { $0.perPass[pass.rawValue] })
    }

    var publicationLine: String {
        rowLine(name: "publication", kind: "outside", times: hooked.publication)
    }

    var totalLine: String {
        let tick = Metrics.percentiles(hooked.tickTotals)
        let serial = Metrics.percentiles(hooked.samples.map(\.serial))
        let unhookedTick = Metrics.percentiles(unhooked.tickTotals)
        return "\(prefix) WORKERS=\(tickPassWorkerCount) TICKS=\(hooked.tickTotals.count) " +
            "P50_TICK_US=\(microseconds(tick.p50)) P95_TICK_US=\(microseconds(tick.p95)) " +
            "P50_SERIAL_US=\(microseconds(serial.p50)) P95_SERIAL_US=\(microseconds(serial.p95)) " +
            "SERIAL_SHARE_P50=\(share(serial.p50, of: tick.p50)) " +
            "UNHOOKED_P50_TICK_US=\(microseconds(unhookedTick.p50)) " +
            "HOOK_OVERHEAD=\(formattedRatio(tick.p50, unhookedTick.p50)) " +
            "AUDIO_EVENTS=\(hooked.audioEvents) " +
            "DIGEST=\(String(format: "%016llx", hooked.digest)) DIGEST_MATCH=\(digestsMatch ? "yes" : "no")"
    }

    var workTicksLine: String {
        let work = hooked.workTicks
        return "\(prefix) WORK_TICKS FLASH=\(work.flash) PROJECTILES=\(work.projectiles) " +
            "DEBRIS=\(work.debris) RIGID_BODIES=\(work.rigidBodies) FLASH_SOURCE=\(work.flashSource.rawValue)"
    }

    private var prefix: String {
        "SCENE=\(sceneName) MODE=tick-passes"
    }

    /// The heat exchange pass scans and merges on the owner and runs its units on
    /// the workers; its whole time counts as serial in the total line.
    private static func kind(of pass: TickPass) -> String {
        switch pass {
        case .materialWorkers: "parallel"
        case .thermalExchange: "mixed"
        default: "serial"
        }
    }

    private func rowLine(name: String, kind: String, times: [UInt64]) -> String {
        let row = Metrics.percentiles(times)
        let tick = Metrics.percentiles(hooked.tickTotals)
        return "\(prefix) WORKERS=\(tickPassWorkerCount) PASS=\(name) KIND=\(kind) " +
            "P50_US=\(microseconds(row.p50)) P95_US=\(microseconds(row.p95)) SHARE_P50=\(share(row.p50, of: tick.p50))"
    }

    private func microseconds(_ nanoseconds: UInt64) -> String {
        String(format: "%.2f", Double(nanoseconds) / 1_000)
    }

    /// `part / whole` in percent. A zero `whole` divides by 1.
    private func share(_ part: UInt64, of whole: UInt64) -> String {
        String(format: "%.1f%%", 100 * Double(part) / Double(max(whole, 1)))
    }
}

/// Runs every scene without and then with the hook and prints its lines. Exits
/// 1 after printing every line when a scene's two runs end on different
/// digests.
func runTickPassMode() throws {
    let schedule = try SimulationSchedule.phased(workers: tickPassWorkerCount)
    let clock: () -> UInt64 = { DispatchTime.now().uptimeNanoseconds }
    var mismatchedScenes: [String] = []
    for makeScene in tickPassBenchmarkScenes {
        func run(hooked: Bool) throws -> (sceneName: String, run: TickPassRun) {
            let scene = try makeScene(schedule)
            return (scene.name, try runTickPassScene(scene, measuredTicks: scene.measuredCount, hooked: hooked,
                                                     audioPlayback: CountingAudioPlayback(), clock: clock))
        }
        let (sceneName, unhooked) = try run(hooked: false)
        let hooked = try run(hooked: true).run
        let report = TickPassReport(sceneName: sceneName, unhooked: unhooked, hooked: hooked)
        for line in report.lines {
            print(line)
        }
        if !report.digestsMatch {
            mismatchedScenes.append(sceneName)
        }
    }
    if !mismatchedScenes.isEmpty {
        let message = "Error: the pass hook changed the digest in \(mismatchedScenes.joined(separator: ", "))\n"
        FileHandle.standardError.write(message.data(using: .utf8)!)
        exit(1)
    }
}
