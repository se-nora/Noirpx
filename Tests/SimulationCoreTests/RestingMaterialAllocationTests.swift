import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// Resting slime and ice take their turns without heap allocations: a tick
/// allocates the same whatever the number of resting cells, and the same as a
/// tick over stone that does nothing. The heat exchange pass allocates nothing
/// either.
///
/// Every scene of slime and ice lies inside chunk (0, 0), at least the phased
/// reach from its edges, so no tick needs a provisional chunk. The smallest of several windows
/// is compared, which discards stray allocations of a loaded machine.
final class RestingMaterialAllocationTests: XCTestCase {
    private static let warmUpTicks = 60
    private static let chunk = ChunkPosition(x: 0, y: 0)

    /// Allocations and requested bytes on all threads.
    private struct Cost: Equatable {
        var allocations: UInt64 = .max
        var bytes: UInt64 = .max

        mutating func keepMinimum(_ count: AllocationCount) {
            allocations = min(allocations, count.total)
            bytes = min(bytes, count.bytes)
        }
    }

    func testRestingSlimeAllocationsDoNotDependOnCellCount() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let half = try measureCup(of: .slime, rowStep: 2, meter: meter)
        let full = try measureCup(of: .slime, rowStep: 1, meter: meter)

        XCTAssertEqual(half.cells.count * 2, full.cells.count)
        XCTAssertEqual(full.cost, half.cost)

        let viscosity = Int(Material.slime.properties.viscosity)
        let measuredTurns = (Self.warmUpTicks + 1)...Cup.lastTick
        let allowedTurns = measuredTurns.filter { $0 % viscosity == 0 }.count
        XCTAssertGreaterThan(allowedTurns, 0)
        XCTAssertLessThan(allowedTurns, measuredTurns.count)
        for run in [half, full] {
            for cell in run.cells {
                XCTAssertEqual(Int(try run.simulation.thermalState(at: cell).turnCount), Cup.lastTick % viscosity, "\(cell)")
            }
        }
    }

    func testRestingIceAllocationsDoNotDependOnCellCount() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let half = try measureCup(of: .ice, rowStep: 2, meter: meter)
        let full = try measureCup(of: .ice, rowStep: 1, meter: meter)

        XCTAssertEqual(half.cells.count * 2, full.cells.count)
        XCTAssertEqual(full.cost, half.cost)

        for run in [half, full] {
            // Ice looks for water to freeze only in these columns.
            XCTAssertGreaterThan(Set(run.cells.map(\.x).filter { $0 & 7 == 0 }).count, 1)
            // Every resting turn still wakes its cell and the cells around it.
            let wake = try XCTUnwrap(run.simulation.currentDirtyRect(at: Self.chunk))
            XCTAssertLessThan(wake.minX, Cup.interior.lowerBound)
            XCTAssertGreaterThan(wake.maxX, Cup.interior.upperBound)
            XCTAssertLessThan(wake.minY, Cup.interior.lowerBound + 1)
            XCTAssertGreaterThan(wake.maxY, Cup.interior.upperBound)
        }
    }

    /// Slime on an open floor may move every third turn only; on the turns
    /// between, an empty cell beside it costs nothing.
    func testWaitingSlimeWithOpenTargetAllocatesNothingPerCell() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let few = try measureFloor(slimeAt: [10, 20], meter: meter)
        let many = try measureFloor(slimeAt: Array(stride(from: 5, through: 29, by: 2)), meter: meter)

        XCTAssertEqual(many.cost, few.cost)

        XCTAssertGreaterThanOrEqual(few.openSlimes.count, 20)
        XCTAssertEqual(few.openSlimes.count, many.openSlimes.count)
        for (window, (fewOpen, manyOpen)) in zip(few.openSlimes, many.openSlimes).enumerated() {
            XCTAssertGreaterThan(manyOpen, fewOpen, "slimes with an empty side cell in window \(window)")
        }
        XCTAssertTrue(few.movedBetweenWindows)
        XCTAssertTrue(many.movedBetweenWindows)
    }

    /// A cup of stone has no work, so equal costs mean that the material pass
    /// over slime allocates nothing at all: no turn and no pass buffer.
    func testRestingSlimeAllocatesLikeStone() throws {
        try assertAllocatesLikeStone(.slime)
    }

    func testRestingIceAllocatesLikeStone() throws {
        try assertAllocatesLikeStone(.ice)
    }

    private func assertAllocatesLikeStone(_ material: Material) throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let stone = try measureCup(of: .solid, rowStep: 1, meter: meter)
        XCTAssertEqual(stone.simulation.phasedDiagnostics.unitsPerPhase, [0, 0, 0, 0])
        for rowStep in [2, 1] {
            let run = try measureCup(of: material, rowStep: rowStep, meter: meter)
            XCTAssertEqual(run.cost, stone.cost, "every \(rowStep). row of \(material)")
            XCTAssertEqual(run.simulation.phasedDiagnostics.unitsPerPhase, [1, 1, 1, 1])
        }
    }

    // MARK: Heat exchange pass

    /// The heat exchange pass sorts and works through more tiles than the
    /// standard sort orders without a buffer, and allocates nothing for them.
    func testCoolingRockAllocatesLikeRestingRock() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let resting = try measureSlab(isWarm: false, meter: meter)
        let cooling = try measureSlab(isWarm: true, meter: meter)

        XCTAssertEqual(resting.simulation.thermalExchangeCounts.tilesVisited, 0)
        let turns = Self.warmUpTicks + Cup.windowCount * Cup.ticksPerWindow
        XCTAssertGreaterThan(cooling.simulation.thermalExchangeCounts.tilesVisited, 64 * turns)
        XCTAssertEqual(cooling.cost, resting.cost)
    }

    /// Twenty by twenty tiles of rock, with one hot cell in the middle of each.
    private func measureSlab(isWarm: Bool, meter: AllocationMeter) throws -> (cost: Cost, simulation: Simulation) {
        var simulation = Simulation(seed: 42, schedule: try .phased(workers: 1))
        let tileSize = PhasedChunkTable.tileSize
        let side = 20 * tileSize
        for y in 0..<side {
            for x in 0..<side {
                simulation.set(.solid, at: CellPosition(x: x, y: y))
            }
        }
        if isWarm {
            let hot = ThermalCellState(temperature: ThermalCellState.temperature(celsius: 400))
            for y in stride(from: tileSize / 2, to: side, by: tileSize) {
                for x in stride(from: tileSize / 2, to: side, by: tileSize) {
                    try simulation.setThermalState(hot, at: CellPosition(x: x, y: y))
                }
            }
        }
        var cost = Cost()
        try Self.advance(&simulation, ticks: Self.warmUpTicks)
        for _ in 0..<Cup.windowCount {
            cost.keepMinimum(try meter.count { try Self.advance(&simulation, ticks: Cup.ticksPerWindow) })
        }
        return (cost, simulation)
    }

    // MARK: Copies

    /// A copy shares the retained pass buffers until either simulation
    /// advances; both then go on as if no copy had been made. The copy is taken
    /// after the buffers were used.
    func testCopiedSimulationKeepsAdvancingIdentically() throws {
        var untouched = try simulationWithUsedBuffers()
        var original = try simulationWithUsedBuffers()
        var copy = original
        Self.dropSlimeAndIce(into: &untouched)
        Self.dropSlimeAndIce(into: &original)
        Self.dropSlimeAndIce(into: &copy)

        for tick in 21...80 {
            try Self.advance(&untouched, ticks: 1)
            try Self.advance(&copy, ticks: 1)
            try Self.advance(&original, ticks: 1)
            let expected = untouched.snapshot.digest
            XCTAssertEqual(original.snapshot.digest, expected, "original, tick \(tick)")
            XCTAssertEqual(copy.snapshot.digest, expected, "copy, tick \(tick)")
        }
        XCTAssertGreaterThan(copy.phasedDiagnostics.unitsPerPhase.reduce(0, +), 4)
        XCTAssertEqual(copy.material(at: CellPosition(x: 0, y: 40)), .empty, "nothing fell")
    }

    /// Twenty ticks of falling slime and ice, then every cell erased.
    private func simulationWithUsedBuffers() throws -> Simulation {
        var simulation = Simulation(seed: 42, schedule: try .phased(workers: 2))
        Self.dropSlimeAndIce(into: &simulation)
        try Self.advance(&simulation, ticks: 20)
        XCTAssertGreaterThan(simulation.phasedDiagnostics.unitsPerPhase.reduce(0, +), 4)
        for position in simulation.snapshot.fullChunks.map(\.position) {
            for y in 0..<SimulationGrid.chunkSize {
                for x in 0..<SimulationGrid.chunkSize {
                    simulation.set(.empty, at: CellPosition(x: position.x * SimulationGrid.chunkSize + x,
                                                            y: position.y * SimulationGrid.chunkSize + y))
                }
            }
        }
        XCTAssertEqual(simulation.allocatedChunkCount, 0)
        return simulation
    }

    /// A row of slime and ice above a floor, across several chunks.
    private static func dropSlimeAndIce(into simulation: inout Simulation) {
        for x in -40...100 {
            simulation.set(.solid, at: CellPosition(x: x, y: -10))
            simulation.set(x % 2 == 0 ? .slime : .ice, at: CellPosition(x: x, y: 40))
        }
    }

    // MARK: Filled cups

    /// An open-topped solid cup over all four tiles of the chunk.
    private enum Cup {
        static let interior = 10...53
        static let windowCount = 10
        /// Covers whole slime cycles (one allowed turn in three) and both
        /// directions of ice.
        static let ticksPerWindow = 12
        static let lastTick = RestingMaterialAllocationTests.warmUpTicks + windowCount * ticksPerWindow
    }

    private struct CupRun {
        var cost = Cost()
        let cells: [CellPosition]
        let simulation: Simulation
    }

    /// Fills every `rowStep`-th row of the cup, from its brim down, with
    /// `material` and the other rows with solid.
    private func measureCup(of material: Material, rowStep: Int, meter: AllocationMeter) throws -> CupRun {
        var simulation = Simulation(seed: 42, schedule: try .phased(workers: 1))
        let interior = Cup.interior
        for y in (interior.lowerBound - 1)...interior.upperBound {
            for x in (interior.lowerBound - 1)...(interior.upperBound + 1) {
                simulation.set(.solid, at: CellPosition(x: x, y: y))
            }
        }
        var cells: [CellPosition] = []
        for y in stride(from: interior.upperBound, through: interior.lowerBound, by: -rowStep) {
            for x in interior {
                let cell = CellPosition(x: x, y: y)
                simulation.set(material, at: cell)
                cells.append(cell)
            }
        }
        let layout = Self.layout(of: simulation)

        var cost = Cost()
        try Self.advance(&simulation, ticks: Self.warmUpTicks)
        for _ in 0..<Cup.windowCount {
            cost.keepMinimum(try meter.count { try Self.advance(&simulation, ticks: Cup.ticksPerWindow) })
        }

        XCTAssertEqual(Self.layout(of: simulation), layout, "\(material) moved in a filled cup")
        return CupRun(cost: cost, cells: cells, simulation: simulation)
    }

    // MARK: Open floor

    private struct FloorRun {
        var cost = Cost()
        /// Slimes with an empty side cell, per counted window.
        var openSlimes: [Int] = []
        var movedBetweenWindows = false
    }

    /// One layer of slime between two walls, inside one tile. Counts only
    /// single ticks whose turn may not move.
    private func measureFloor(slimeAt columns: [Int], meter: AllocationMeter) throws -> FloorRun {
        var simulation = Simulation(seed: 42, schedule: try .phased(workers: 1))
        let floor = 4...31
        let row = 10
        for x in floor {
            simulation.set(.solid, at: CellPosition(x: x, y: row - 1))
        }
        for x in [floor.lowerBound, floor.upperBound] {
            simulation.set(.solid, at: CellPosition(x: x, y: row))
        }
        for x in columns {
            simulation.set(.slime, at: CellPosition(x: x, y: row))
        }

        let viscosity = Int(Material.slime.properties.viscosity)
        var run = FloorRun()
        try Self.advance(&simulation, ticks: Self.warmUpTicks)
        for tick in (Self.warmUpTicks + 1)...(Self.warmUpTicks + 36) {
            let before = Self.layout(of: simulation)
            if tick % viscosity == 0 {
                try Self.advance(&simulation, ticks: 1)
                run.movedBetweenWindows = run.movedBetweenWindows || Self.layout(of: simulation) != before
            } else {
                let slimes = floor.filter { before[row][$0] == .slime }
                run.openSlimes.append(slimes.filter {
                    before[row][$0 - 1] == .empty || before[row][$0 + 1] == .empty
                }.count)
                run.cost.keepMinimum(try meter.count { try Self.advance(&simulation, ticks: 1) })
                XCTAssertEqual(Self.layout(of: simulation), before, "a waiting slime moved in tick \(tick)")
            }
            // Every slime took every turn, so all of them wait on the same ticks.
            for x in floor where simulation.material(at: CellPosition(x: x, y: row)) == .slime {
                XCTAssertEqual(Int(try simulation.thermalState(at: CellPosition(x: x, y: row)).turnCount), tick % viscosity)
            }
        }
        XCTAssertEqual(Self.layout(of: simulation).joined().filter { $0 == .slime }.count, columns.count)
        return run
    }

    // MARK: Helpers

    /// The measured calls. `while` rather than `for ... in`, which can allocate
    /// per iteration in Debug.
    private static func advance(_ simulation: inout Simulation, ticks: Int) throws {
        var remaining = ticks
        while remaining > 0 {
            try simulation.advance()
            remaining -= 1
        }
    }

    /// The materials of the scene's chunk, by row.
    private static func layout(of simulation: Simulation) -> [[Material]] {
        (0..<SimulationGrid.chunkSize).map { y in
            (0..<SimulationGrid.chunkSize).map { x in simulation.material(at: CellPosition(x: x, y: y)) }
        }
    }
}
