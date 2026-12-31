/// The heat-heavy scenes of `SimBenchmark --phased`. Both are sealed rock
/// blocks painted at tick 1, so nothing flows and the material pass costs the
/// same work every tick.

import GamePresentation
import SimulationCore

/// A rock block of whole chunks with hot materials set into it.
final class ThermalScene: BenchmarkScene {
    let name: String
    let warmUpCount = 1
    let measuredCount: Int
    let recreatesViewportEachTick = false

    /// The chunks the scene paints and advances.
    let region: ChunkRegion
    private let material: (CellPosition) -> Material
    private var simulation: Simulation
    private var viewport: FixtureViewport?

    private init(name: String, seed: UInt64, measuredCount: Int, region: ChunkRegion,
                 schedule: SimulationSchedule, material: @escaping (CellPosition) -> Material) {
        self.name = name
        self.measuredCount = measuredCount
        self.region = region
        self.material = material
        simulation = Simulation(seed: seed, schedule: schedule)
    }

    /// Interior of the sealed steam block of `thermal_stress`: exactly one
    /// 32 x 32 tile.
    static let steamBlock = SimulationCore.CellRect(minX: 64, minY: 0, maxX: 95, maxY: 31)
    /// The alternating lava and rock columns of `thermal_stress`: six tiles.
    static let columnField = SimulationCore.CellRect(minX: -96, minY: -32, maxX: -1, maxY: 31)
    /// Bays of `thermal_stress`, each one rock cell from the last lava column.
    static let iceBay = SimulationCore.CellRect(minX: 1, minY: 0, maxX: 16, maxY: 31)
    static let waterBay = SimulationCore.CellRect(minX: 1, minY: -32, maxX: 16, maxY: -2)
    /// The pool of `lava_band`: six chunks long, resting on a chunk boundary, so
    /// the chunks below it and at both ends hold only rock.
    static let lavaPool = SimulationCore.CellRect(minX: -192, minY: 0, maxX: 191, maxY: 15)

    /// `thermal_stress`: one-cell lava columns between one-cell rock columns
    /// (992 lava-rock faces per tile), a sealed tile of painted steam, and an
    /// ice and a water bay. The sealed steam cools through all 1,000 measured
    /// ticks and condenses after them, between ticks 1,279 and 1,430.
    static func stress(schedule: SimulationSchedule = .singleWorker) -> ThermalScene {
        ThermalScene(name: "thermal_stress", seed: 1004, measuredCount: 1_000,
                     region: ChunkRegion(x: -2...1, y: -1...0), schedule: schedule) { cell in
            if columnField.contains(cell) { return cell.x & 1 == 0 ? .solid : .lava }
            if steamBlock.contains(cell) { return .steam }
            if iceBay.contains(cell) { return .ice }
            if waterBay.contains(cell) { return .water }
            return .solid
        }
    }

    /// `lava_band`: a long full lava pool in rock.
    static func lavaBand(schedule: SimulationSchedule = .singleWorker) -> ThermalScene {
        ThermalScene(name: "lava_band", seed: 1005, measuredCount: 600,
                     region: ChunkRegion(x: -4...3, y: -1...0), schedule: schedule) { cell in
            lavaPool.contains(cell) ? .lava : .solid
        }
    }

    func prepare() throws {
        guard let vp = FixtureViewport(drawableWidth: 480, drawableHeight: 270,
                                       center: CellPosition(x: 0, y: 0), longEdgeCells: 200) else {
            throw BenchmarkError.viewportCreationFailed
        }
        viewport = vp
        let height = Simulation.chunkWidth
        for y in (region.y.lowerBound * height)..<((region.y.upperBound + 1) * height) {
            for x in cellWidthRange(of: region) {
                let position = CellPosition(x: x, y: y)
                try simulation.enqueue(SimulationCommand(tick: 1, position: position, material: material(position)))
            }
        }
        try simulation.advance() // complete tick 1
    }

    func activeChunks(for viewport: FixtureViewport) -> ChunkRegion { region }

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
    var phaseChangeCounts: PhaseChangeCounts { simulation.phaseChangeCounts }
    func validate() throws {}
    func setAudioPlayback(_ playback: AudioPlayback?) {
        simulation.audioPlayback = playback
    }
}
