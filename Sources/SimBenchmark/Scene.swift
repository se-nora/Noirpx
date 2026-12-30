/// Benchmark scenes for the SimBenchmark harness.
///
/// Each scene owns a seeded simulation state, advances it one tick at a time,
/// and exposes the snapshot to publish and rasterize. Scenes are classes so the
/// harness can hold them as `any BenchmarkScene` and mutate them in place.

import GamePresentation
import SimulationCore

/// One tick of input supplied to the host-facing session.
struct BenchmarkInput {
    let horizontal: Int
    let jump: Bool
}

/// Errors thrown while building or running a benchmark scene.
enum BenchmarkError: Error, CustomStringConvertible {
    case viewportCreationFailed
    case sceneNotPlaying(scene: String, tick: UInt64)
    case invalidColumnHeight(Int)

    var description: String {
        switch self {
        case .viewportCreationFailed:
            return "Failed to create FixtureViewport"
        case .sceneNotPlaying(let scene, let tick):
            return "\(scene): outcome is not .playing at tick \(tick)"
        case .invalidColumnHeight(let height):
            return "sand_avalanche: column height must be positive, got \(height)"
        }
    }
}

/// A benchmark scene: a seeded simulation state plus per-tick advancement.
protocol BenchmarkScene: AnyObject {
    /// Human-readable scene name used in output lines.
    var name: String { get }
    /// Number of un-timed warm-up ticks before measurement begins.
    var warmUpCount: Int { get }
    /// Number of timed ticks to measure.
    var measuredCount: Int { get }
    /// Rebuild the viewport before every tick (camera follows character).
    var recreatesViewportEachTick: Bool { get }
    /// One-time setup: enqueue initial world commands and reach the first
    /// completed tick. Not timed.
    func prepare() throws
    /// Advance one tick with the given input, restricting physics to
    /// `activeChunks`. Timed by the harness.
    func advanceTick(horizontal: Int, jump: Bool, activeChunks: ChunkRegion) throws
    /// Rebuild (or return) the viewport for the current camera. Called before
    /// each tick (warm-up and measured) when `recreatesViewportEachTick` is
    /// true, and once before the measured loop otherwise.
    func currentViewport() throws -> FixtureViewport
    /// Active physics area for this frame. Scenes may expand it to cover a
    /// workload that spans more than the rendered viewport.
    func activeChunks(for viewport: FixtureViewport) -> ChunkRegion
    /// The snapshot to publish and rasterize after each advance.
    var snapshot: SimulationSnapshot { get }
    /// The schedule the scene's simulation runs, so a run line can be checked
    /// against the schedule its factory was given.
    var schedule: SimulationSchedule { get }
    /// The character to draw, or nil for pure-material scenes.
    var character: FixtureCharacter? { get }
    /// The FNV-1a digest of the final completed snapshot.
    var finalDigest: UInt64 { get }
    /// Validate the run outcome (e.g. still playing). Throws on failure.
    func validate() throws
    /// Input for the given measured-tick index.
    func input(for index: Int) -> BenchmarkInput
    /// Attaches the audio sink that counts events, before `prepare()`.
    func setAudioPlayback(_ playback: AudioPlayback?)
}

extension BenchmarkScene {
    func prepare() throws {}
    func activeChunks(for viewport: FixtureViewport) -> ChunkRegion {
        viewport.activeChunks
    }
    func input(for index: Int) -> BenchmarkInput {
        BenchmarkInput(horizontal: 0, jump: false)
    }
}

/// The full cell x-range covered by a region of chunks.
func cellWidthRange(of region: ChunkRegion) -> ClosedRange<Int> {
    let lower = region.x.lowerBound * Simulation.chunkWidth
    let upper = (region.x.upperBound + 1) * Simulation.chunkWidth - 1
    return lower...upper
}

// MARK: - Scene 1: sand avalanche

/// A 64-wide column of sand (x = 0..63, y = -256..255) released at tick 1 and
/// allowed to settle. Camera fixed at (32, 0). Seed 1001 by default. A
/// `columnHeight` other than 512 keeps the width and camera and spans rows
/// `-(h / 2)..<(h - h / 2)`, for shorter default-tier test runs. `schedule`
/// selects the material pass (`--phased` compares them).
final class SandAvalancheScene: BenchmarkScene {
    let name = "sand_avalanche"
    let warmUpCount = 1
    let measuredCount = 600
    let recreatesViewportEachTick = false

    /// The sand column's cell rows; `-256..<256` for the default height.
    let columnRows: Range<Int>
    private var simulation: Simulation
    private var viewport: FixtureViewport?

    init(seed: UInt64 = 1001, columnHeight: Int = 512, schedule: SimulationSchedule = .singleWorker) throws {
        guard columnHeight > 0 else {
            throw BenchmarkError.invalidColumnHeight(columnHeight)
        }
        columnRows = -(columnHeight / 2)..<(columnHeight - columnHeight / 2)
        simulation = Simulation(seed: seed, schedule: schedule)
    }

    func prepare() throws {
        for y in columnRows {
            for x in 0..<64 {
                try simulation.enqueue(
                    SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: .sand))
            }
        }
        try simulation.advance() // complete tick 1 (all sand appears)
        guard let vp = FixtureViewport(drawableWidth: 480, drawableHeight: 270,
                                       center: CellPosition(x: 32, y: 0), longEdgeCells: 200) else {
            throw BenchmarkError.viewportCreationFailed
        }
        viewport = vp
    }

    func advanceTick(horizontal: Int, jump: Bool, activeChunks: ChunkRegion) throws {
        try simulation.advance(activeChunks: activeChunks)
    }

    func currentViewport() throws -> FixtureViewport {
        guard let vp = viewport else { throw BenchmarkError.viewportCreationFailed }
        return vp
    }

    var snapshot: SimulationSnapshot { simulation.snapshot }
    var schedule: SimulationSchedule { simulation.schedule }
    var character: FixtureCharacter? { nil }
    var finalDigest: UInt64 { simulation.snapshot.digest }
    func validate() throws {}
    func setAudioPlayback(_ playback: AudioPlayback?) {
        simulation.audioPlayback = playback
    }
}

extension SandAvalancheScene: IncrementalPublishingScene {
    var incrementalSnapshot: IncrementalSnapshot { simulation.incrementalSnapshot }

    func drainIncrementalChanges() {
        _ = simulation.takeDirtyChunks()
        _ = simulation.takeRemovedChunks()
    }
}

extension SandAvalancheScene: TickPassTimedScene {
    func setTickPassHook(_ hook: ((TickPass) -> Void)?) {
        simulation.tickPassHook = hook
    }
}

// MARK: - Scene 2: water/oil pool

/// Oil (y = -128..-65) below water (y = -64..-1) spanning the full active
/// region width, released at tick 1. Camera fixed at (0, -64). `schedule`
/// selects the material pass.
final class WaterOilPoolScene: BenchmarkScene {
    let name = "water_oil_pool"
    let warmUpCount = 1
    let measuredCount = 600
    let recreatesViewportEachTick = false

    private var simulation: Simulation
    private var viewport: FixtureViewport?

    init(schedule: SimulationSchedule = .singleWorker) throws {
        simulation = Simulation(seed: 1002, schedule: schedule)
    }

    func prepare() throws {
        guard let vp = FixtureViewport(drawableWidth: 480, drawableHeight: 270,
                                       center: CellPosition(x: 0, y: -64), longEdgeCells: 200) else {
            throw BenchmarkError.viewportCreationFailed
        }
        viewport = vp
        let xRange = cellWidthRange(of: vp.activeChunks)
        for y in -128 ..< -64 {
            for x in xRange {
                try simulation.enqueue(
                    SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: .oil))
            }
        }
        for y in -64..<0 {
            for x in xRange {
                try simulation.enqueue(
                    SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: .water))
            }
        }
        try simulation.advance() // complete tick 1
    }

    func advanceTick(horizontal: Int, jump: Bool, activeChunks: ChunkRegion) throws {
        try simulation.advance(activeChunks: activeChunks)
    }

    func currentViewport() throws -> FixtureViewport {
        guard let vp = viewport else { throw BenchmarkError.viewportCreationFailed }
        return vp
    }

    var snapshot: SimulationSnapshot { simulation.snapshot }
    var schedule: SimulationSchedule { simulation.schedule }
    var character: FixtureCharacter? { nil }
    var finalDigest: UInt64 { simulation.snapshot.digest }
    func validate() throws {}
    func setAudioPlayback(_ playback: AudioPlayback?) {
        simulation.audioPlayback = playback
    }
}

extension WaterOilPoolScene: TickPassTimedScene {
    func setTickPassHook(_ hook: ((TickPass) -> Void)?) {
        simulation.tickPassHook = hook
    }
}

// MARK: - Scene 3: fire/oil burn

/// Oil (y = -128..-1) spanning the full active region width with a fire line
/// (y = 0) across its top, released at tick 1. Camera fixed at (0, -64).
/// `schedule` selects the material pass.
final class FireOilBurnScene: BenchmarkScene {
    let name = "fire_oil_burn"
    let warmUpCount = 1
    let measuredCount = 600
    let recreatesViewportEachTick = false

    private var simulation: Simulation
    private var viewport: FixtureViewport?

    init(schedule: SimulationSchedule = .singleWorker) throws {
        simulation = Simulation(seed: 1003, schedule: schedule)
    }

    func prepare() throws {
        guard let vp = FixtureViewport(drawableWidth: 480, drawableHeight: 270,
                                       center: CellPosition(x: 0, y: -64), longEdgeCells: 200) else {
            throw BenchmarkError.viewportCreationFailed
        }
        viewport = vp
        let xRange = cellWidthRange(of: vp.activeChunks)
        for y in -128..<0 {
            for x in xRange {
                try simulation.enqueue(
                    SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: .oil))
            }
        }
        for x in xRange {
            try simulation.enqueue(
                SimulationCommand(tick: 1, position: CellPosition(x: x, y: 0), material: .fire))
        }
        try simulation.advance() // complete tick 1
    }

    func advanceTick(horizontal: Int, jump: Bool, activeChunks: ChunkRegion) throws {
        try simulation.advance(activeChunks: activeChunks)
    }

    func currentViewport() throws -> FixtureViewport {
        guard let vp = viewport else { throw BenchmarkError.viewportCreationFailed }
        return vp
    }

    var snapshot: SimulationSnapshot { simulation.snapshot }
    var schedule: SimulationSchedule { simulation.schedule }
    var character: FixtureCharacter? { nil }
    var finalDigest: UInt64 { simulation.snapshot.digest }
    func validate() throws {}
    func setAudioPlayback(_ playback: AudioPlayback?) {
        simulation.audioPlayback = playback
    }
}

extension FireOilBurnScene: TickPassTimedScene {
    func setTickPassHook(_ hook: ((TickPass) -> Void)?) {
        simulation.tickPassHook = hook
    }
}

// MARK: - Scene 4: idle cave

/// CaveRun(seed: 1, 256 x 128) with no input (horizontal = 0, jump = false).
/// Viewport recreated each tick before t0, centered on the character.
/// `schedule` selects the material pass (`--allocations` runs all of them).
final class IdleCaveScene: BenchmarkScene {
    let name = "idle_cave"
    let warmUpCount = 10
    let measuredCount = 600
    let recreatesViewportEachTick = true

    private var run: CaveRun

    init(schedule: SimulationSchedule = .singleWorker) throws {
        self.run = try CaveRun(seed: 1, width: 256, height: 128, schedule: schedule)
    }

    func advanceTick(horizontal: Int, jump: Bool, activeChunks: ChunkRegion) throws {
        try run.advance(horizontal: horizontal, jump: jump, activeChunks: activeChunks)
        guard run.outcome == .playing else {
            throw BenchmarkError.sceneNotPlaying(scene: name, tick: run.simulation.snapshot.tick)
        }
    }

    func currentViewport() throws -> FixtureViewport {
        let center = run.character.cameraCenter
        guard let vp = FixtureViewport(drawableWidth: 480, drawableHeight: 270,
                                       center: center, longEdgeCells: 200) else {
            throw BenchmarkError.viewportCreationFailed
        }
        return vp
    }

    var snapshot: SimulationSnapshot { run.simulation.snapshot }
    var schedule: SimulationSchedule { run.schedule }
    var character: FixtureCharacter? { run.character }
    var finalDigest: UInt64 { run.simulation.snapshot.digest }
    func validate() throws {}
    func setAudioPlayback(_ playback: AudioPlayback?) {
        run.setAudioPlayback(playback)
    }
}

extension IdleCaveScene: TickPassTimedScene {
    func setTickPassHook(_ hook: ((TickPass) -> Void)?) {
        run.setTickPassHook(hook)
    }
}

// MARK: - Scene 5: cave run

/// CaveRun(seed: 42 by default, 256 x 128) with a scripted 600-tick input
/// array that repeats for longer runs. Verifies outcome == .playing on every
/// measured tick. `schedule` selects the material pass.
final class CaveRunScene: BenchmarkScene {
    let name = "cave_run"
    let warmUpCount = 0
    let measuredCount = 600
    let recreatesViewportEachTick = true

    /// Seeds whose character stays alive under the script for the whole
    /// incremental measurement: `runIncrementalScene` for
    /// `incrementalMeasuredTicks` ticks at 256x128 under the single-worker schedule,
    /// with `outcome == .playing` after every tick.
    static let supportedIncrementalSeeds: [UInt64] = [42, 123, 999, 7]

    private var run: CaveRun
    private let inputs: [BenchmarkInput]

    init(seed: UInt64 = 42, schedule: SimulationSchedule = .singleWorker) throws {
        self.run = try CaveRun(seed: seed, width: 256, height: 128, schedule: schedule)
        var inputs = [BenchmarkInput]()
        inputs.reserveCapacity(600)
        // 0-119: walk right (1, false)
        inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 1, jump: false), count: 120))
        // 120-239: walk left (-1, false)
        inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: -1, jump: false), count: 120))
        // 240-359: idle (0, false)
        inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 0, jump: false), count: 120))
        // 360-479: walk right (1, false)
        inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 1, jump: false), count: 120))
        // 480: jump (1, true)
        inputs.append(BenchmarkInput(horizontal: 1, jump: true))
        // 481-539: walk right (1, false)
        inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 1, jump: false), count: 59))
        // 540-599: idle (0, false)
        inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 0, jump: false), count: 60))
        precondition(inputs.count == 600)
        self.inputs = inputs
    }

    func advanceTick(horizontal: Int, jump: Bool, activeChunks: ChunkRegion) throws {
        try run.advance(horizontal: horizontal, jump: jump, activeChunks: activeChunks)
        guard run.outcome == .playing else {
            throw BenchmarkError.sceneNotPlaying(scene: name, tick: run.simulation.snapshot.tick)
        }
    }

    func currentViewport() throws -> FixtureViewport {
        let center = run.character.cameraCenter
        guard let vp = FixtureViewport(drawableWidth: 480, drawableHeight: 270,
                                       center: center, longEdgeCells: 200) else {
            throw BenchmarkError.viewportCreationFailed
        }
        return vp
    }

    /// Indices 0..<600 follow the script; later indices repeat it.
    func input(for index: Int) -> BenchmarkInput {
        inputs[index % inputs.count]
    }

    var snapshot: SimulationSnapshot { run.simulation.snapshot }
    var schedule: SimulationSchedule { run.schedule }
    var character: FixtureCharacter? { run.character }
    var finalDigest: UInt64 { run.simulation.snapshot.digest }
    func validate() throws {}
    func setAudioPlayback(_ playback: AudioPlayback?) {
        run.setAudioPlayback(playback)
    }
}

extension CaveRunScene: IncrementalPublishingScene {
    var incrementalSnapshot: IncrementalSnapshot { run.incrementalSnapshot }

    func drainIncrementalChanges() {
        _ = run.takeDirtyChunks()
        _ = run.takeRemovedChunks()
    }
}

// MARK: - Scene 6: idle cave 512x256

/// CaveRun(seed: 1, 512 x 256) with no input (horizontal = 0, jump = false).
/// `schedule` selects the material pass.
final class IdleCave512x256Scene: BenchmarkScene {
    let name = "idle_cave_512x256"
    let warmUpCount = 10
    let measuredCount = 600
    let recreatesViewportEachTick = true

    private var run: CaveRun

    init(schedule: SimulationSchedule = .singleWorker) throws {
        self.run = try CaveRun(seed: 1, width: 512, height: 256, schedule: schedule)
    }

    func advanceTick(horizontal: Int, jump: Bool, activeChunks: ChunkRegion) throws {
        try run.advance(horizontal: horizontal, jump: jump, activeChunks: activeChunks)
        guard run.outcome == .playing else {
            throw BenchmarkError.sceneNotPlaying(scene: name, tick: run.simulation.snapshot.tick)
        }
    }

    func currentViewport() throws -> FixtureViewport {
        let center = run.character.cameraCenter
        guard let vp = FixtureViewport(drawableWidth: 480, drawableHeight: 270,
                                       center: center, longEdgeCells: 200) else {
            throw BenchmarkError.viewportCreationFailed
        }
        return vp
    }

    var snapshot: SimulationSnapshot { run.simulation.snapshot }
    var schedule: SimulationSchedule { run.schedule }
    var character: FixtureCharacter? { run.character }
    var finalDigest: UInt64 { run.simulation.snapshot.digest }
    func validate() throws {}
    func setAudioPlayback(_ playback: AudioPlayback?) {
        run.setAudioPlayback(playback)
    }
}

// MARK: - Scene 7: cave run 512x256

/// CaveRun(512 x 256), seed 42 by default, with a scripted 600-tick input
/// array. `schedule` selects the material pass.
final class CaveRun512x256Scene: BenchmarkScene {
    let name = "cave_run_512x256"
    let warmUpCount = 0
    let measuredCount = 600
    let recreatesViewportEachTick = true

    private var run: CaveRun
    private let inputs: [BenchmarkInput]

    var worldExtents: CaveWorldExtents { run.world.extents }
    var isLevelComplete: Bool { run.isLevelComplete }

    init(seed: UInt64 = 42, schedule: SimulationSchedule = .singleWorker) throws {
        self.run = try CaveRun(seed: seed, width: 512, height: 256, schedule: schedule)
        var inputs = [BenchmarkInput]()
        inputs.reserveCapacity(600)
        inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 1, jump: false), count: 120))
        inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: -1, jump: false), count: 120))
        inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 0, jump: false), count: 120))
        inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 1, jump: false), count: 120))
        inputs.append(BenchmarkInput(horizontal: 1, jump: true))
        inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 1, jump: false), count: 59))
        inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 0, jump: false), count: 60))
        precondition(inputs.count == 600)
        self.inputs = inputs
    }

    func advanceTick(horizontal: Int, jump: Bool, activeChunks: ChunkRegion) throws {
        try run.advance(horizontal: horizontal, jump: jump, activeChunks: activeChunks)
        guard run.outcome == .playing else {
            throw BenchmarkError.sceneNotPlaying(scene: name, tick: run.simulation.snapshot.tick)
        }
    }

    func enqueuePaintStroke(from start: CellPosition, to end: CellPosition, radius: Int,
                            material: Material, clip: ChunkRegion?) throws {
        try run.enqueuePaintStroke(from: start, to: end, radius: radius, material: material, clip: clip)
    }

    func currentViewport() throws -> FixtureViewport {
        let center = run.character.cameraCenter
        guard let vp = FixtureViewport(drawableWidth: 480, drawableHeight: 270,
                                       center: center, longEdgeCells: 200) else {
            throw BenchmarkError.viewportCreationFailed
        }
        return vp
    }

    func input(for index: Int) -> BenchmarkInput {
        inputs[index]
    }

    var snapshot: SimulationSnapshot { run.simulation.snapshot }
    var schedule: SimulationSchedule { run.schedule }
    var character: FixtureCharacter? { run.character }
    var finalDigest: UInt64 { run.simulation.snapshot.digest }
    func validate() throws {}
    func setAudioPlayback(_ playback: AudioPlayback?) {
        run.setAudioPlayback(playback)
    }
}

extension CaveRun512x256Scene: TickPassTimedScene {
    func setTickPassHook(_ hook: ((TickPass) -> Void)?) {
        run.setTickPassHook(hook)
    }
}

// MARK: - Scene 8: idle cave 1024x512

/// CaveRun(seed: 1, 1024 x 512) with no input (horizontal = 0, jump = false).
/// `schedule` selects the material pass.
final class IdleCave1024x512Scene: BenchmarkScene {
    let name = "idle_cave_1024x512"
    let warmUpCount = 10
    let measuredCount = 600
    let recreatesViewportEachTick = true

    private var run: CaveRun

    init(schedule: SimulationSchedule = .singleWorker) throws {
        self.run = try CaveRun(seed: 1, width: 1024, height: 512, schedule: schedule)
    }

    func advanceTick(horizontal: Int, jump: Bool, activeChunks: ChunkRegion) throws {
        try run.advance(horizontal: horizontal, jump: jump, activeChunks: activeChunks)
        guard run.outcome == .playing else {
            throw BenchmarkError.sceneNotPlaying(scene: name, tick: run.simulation.snapshot.tick)
        }
    }

    func currentViewport() throws -> FixtureViewport {
        let center = run.character.cameraCenter
        guard let vp = FixtureViewport(drawableWidth: 480, drawableHeight: 270,
                                       center: center, longEdgeCells: 200) else {
            throw BenchmarkError.viewportCreationFailed
        }
        return vp
    }

    var snapshot: SimulationSnapshot { run.simulation.snapshot }
    var schedule: SimulationSchedule { run.schedule }
    var character: FixtureCharacter? { run.character }
    var finalDigest: UInt64 { run.simulation.snapshot.digest }
    func validate() throws {}
    func setAudioPlayback(_ playback: AudioPlayback?) {
        run.setAudioPlayback(playback)
    }
}

// MARK: - Scene 9: cave run 1024x512

/// CaveRun(seed: 42, 1024 x 512) with a scripted 600-tick input array.
/// `schedule` selects the material pass.
final class CaveRun1024x512Scene: BenchmarkScene {
    let name = "cave_run_1024x512"
    let warmUpCount = 0
    let measuredCount = 600
    let recreatesViewportEachTick = true

    private var run: CaveRun
    private let inputs: [BenchmarkInput]

    init(schedule: SimulationSchedule = .singleWorker) throws {
        self.run = try CaveRun(seed: 42, width: 1024, height: 512, schedule: schedule)
        var inputs = [BenchmarkInput]()
        inputs.reserveCapacity(600)
        // Minimal lateral movement (±6 cells around spawn) so the character
        // stays on the solid spawn pad at this large size. 540 movement + 60 idle = 600.
        // 22 cycles × (right 6, left 12, right 6) = 22 × 24 = 528 ticks
        // right 6 = 6 ticks (to +6)
        // left 6 = 6 ticks (return to center)
        // idle 60 = 60 ticks
        // Total = 600
        for _ in 0..<22 {
            inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 1, jump: false), count: 6))
            inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: -1, jump: false), count: 12))
            inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 1, jump: false), count: 6))
        }
        inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 1, jump: false), count: 6))
        inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: -1, jump: false), count: 6))
        inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 0, jump: false), count: 60))
        precondition(inputs.count == 600)
        self.inputs = inputs
    }

    func advanceTick(horizontal: Int, jump: Bool, activeChunks: ChunkRegion) throws {
        try run.advance(horizontal: horizontal, jump: jump, activeChunks: activeChunks)
        guard run.outcome == .playing else {
            throw BenchmarkError.sceneNotPlaying(scene: name, tick: run.simulation.snapshot.tick)
        }
    }

    func currentViewport() throws -> FixtureViewport {
        let center = run.character.cameraCenter
        guard let vp = FixtureViewport(drawableWidth: 480, drawableHeight: 270,
                                       center: center, longEdgeCells: 200) else {
            throw BenchmarkError.viewportCreationFailed
        }
        return vp
    }

    func input(for index: Int) -> BenchmarkInput {
        inputs[index]
    }

    var snapshot: SimulationSnapshot { run.simulation.snapshot }
    var schedule: SimulationSchedule { run.schedule }
    var character: FixtureCharacter? { run.character }
    var finalDigest: UInt64 { run.simulation.snapshot.digest }
    func validate() throws {}
    func setAudioPlayback(_ playback: AudioPlayback?) {
        run.setAudioPlayback(playback)
    }
}

/// Ten thousand isolated sand cells falling concurrently in independent columns.
final class MaterialMotion10KScene: BenchmarkScene {
    let name = "material_motion_10k"
    let warmUpCount = 30
    let measuredCount = 600
    let recreatesViewportEachTick = false

    private var simulation = Simulation(
        seed: 10_024,
        worldRect: ChunkRegion(x: 0...156, y: 132...156)
    )
    private var viewport: FixtureViewport?

    func prepare() throws {
        for x in 0..<10_000 {
            try simulation.enqueue(SimulationCommand(
                tick: 1, position: .init(x: x, y: 10_000), material: .sand
            ))
        }
        try simulation.advance()
        guard let viewport = FixtureViewport(drawableWidth: 480, drawableHeight: 270,
                                             center: .init(x: 5_000, y: 10_000), longEdgeCells: 50) else {
            throw BenchmarkError.viewportCreationFailed
        }
        self.viewport = viewport
    }

    func activeChunks(for _: FixtureViewport) -> ChunkRegion {
        let sandRows = simulation.snapshot.fullChunks.compactMap { chunk in
            chunk.cells.contains(.sand) ? chunk.position.y : nil
        }
        guard let lowestRow = sandRows.min(), let highestRow = sandRows.max() else {
            return ChunkRegion(x: 0...156, y: 132...156)
        }
        return ChunkRegion(x: 0...156, y: (lowestRow - 1)...highestRow)
    }

    func advanceTick(horizontal: Int, jump: Bool, activeChunks: ChunkRegion) throws {
        try simulation.advance(activeChunks: activeChunks)
    }

    func currentViewport() throws -> FixtureViewport {
        guard let viewport else { throw BenchmarkError.viewportCreationFailed }
        return viewport
    }

    var snapshot: SimulationSnapshot { simulation.snapshot }
    var schedule: SimulationSchedule { simulation.schedule }
    var character: FixtureCharacter? { nil }
    var finalDigest: UInt64 { simulation.snapshot.digest }

    func validate() throws {
        let snapshot = simulation.snapshot
        var sandCount = 0
        var movingSandCount = 0
        for chunk in snapshot.fullChunks {
            for (index, material) in chunk.cells.enumerated() where material == .sand {
                sandCount += 1
                let velocity = chunk.velocityYQ8[index]
                guard velocity < 0 else { continue }
                let position = CellPosition(
                    x: chunk.position.x * Simulation.chunkWidth + index % Simulation.chunkWidth,
                    y: chunk.position.y * Simulation.chunkWidth + index / Simulation.chunkWidth
                )
                if try snapshot.material(at: .init(x: position.x, y: position.y - 1)) == .empty {
                    movingSandCount += 1
                }
            }
        }
        guard sandCount == 10_000, movingSandCount == 10_000 else {
            throw BenchmarkError.sceneNotPlaying(scene: name, tick: snapshot.tick)
        }
    }
    func setAudioPlayback(_ playback: AudioPlayback?) {
        simulation.audioPlayback = playback
    }
}
