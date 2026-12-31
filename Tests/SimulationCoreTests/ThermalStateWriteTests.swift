import XCTest
@testable import SimulationCore

/// What a thermal write stores: nil is the start state of the material, a value
/// is stored exactly as given, `.zero` included.
final class ThermalStateWriteTests: XCTestCase {
    private let origin = CellPosition(x: 0, y: 0)

    /// The materials whose start state is not `.zero`, where the two meanings differ.
    private static let ownStarts: [(material: Material, temperature: Int16)] = [
        (.lava, 17_280), (.steam, 3_680), (.fire, 12_000), (.ice, -640),
    ]

    // MARK: Serial writes

    func testSerialWriteWithoutStateStoresTheStartState() throws {
        for (material, temperature) in Self.ownStarts {
            var simulation = Simulation(seed: 1)
            simulation.set(material, at: origin)
            XCTAssertEqual(try simulation.thermalState(at: origin), ThermalCellState(temperature: temperature), "\(material)")
        }
    }

    func testSerialWriteStoresAnExplicitStateExactly() throws {
        let states = [ThermalCellState.zero, ThermalCellState(burnElapsed: 7),
                      ThermalCellState(temperature: -320, latentHeat: 12, turnCount: 0)]
        for (material, _) in Self.ownStarts {
            for state in states {
                var simulation = Simulation(seed: 1)
                simulation.set(material, at: origin, thermal: state)
                XCTAssertEqual(try simulation.thermalState(at: origin), state, "\(material)")
                simulation.set(material, at: origin, thermal: nil)
                XCTAssertNotEqual(try simulation.thermalState(at: origin), state,
                                  "\(material): nil over an existing cell starts it afresh")
            }
        }
    }

    // MARK: Phased writes

    /// `PhasedWorker.set` and `applyVerticalMove` both store what this function
    /// returns. No behaviour writes lava or steam in the zero state, so the rule
    /// is tested here; the two tests below cover a nil write and a moved value.
    func testPhasedWriteRuleTellsNilFromZero() {
        for (material, temperature) in Self.ownStarts {
            XCTAssertEqual(PhasedWorker.storedThermalState(nil, of: material, ambient: 0),
                           ThermalCellState(temperature: temperature), "\(material)")
            XCTAssertEqual(PhasedWorker.storedThermalState(.zero, of: material, ambient: 0),
                           .zero, "\(material)")
        }
        XCTAssertEqual(PhasedWorker.storedThermalState(ThermalCellState(temperature: 9), of: .empty, ambient: 0),
                       .zero, "an empty cell carries no thermal state")
    }

    /// Magic liquid names no state for the cell it transforms, so fire turned
    /// into steam starts with steam's heat.
    func testMagicLiquidNamesNoStateForTheCellItTransforms() throws {
        let action = MaterialBehavior.forMaterial(.magicLiquid).resolve(
            source: origin, current: .magicLiquid, destinations: [], direction: 1, maximumY: 10,
            canVisit: { _ in true }, material: { $0 == CellPosition(x: 1, y: 0) ? .fire : .empty },
            moved: .empty, secondary: [], thermal: { _ in .zero })
        XCTAssertEqual(action.writes.first?.1, .steam)
        let targetWrite = try XCTUnwrap(action.thermalWrites.first { $0.0 == CellPosition(x: 1, y: 0) })
        XCTAssertNil(targetWrite.1)
    }

    /// Falling sand carries its state inside one chunk and across a chunk edge.
    /// It meets no other cell, and this world has no ambient to take its heat.
    func testVerticalMovesKeepTheExactState() throws {
        for startY in [40, 2] {
            let carried = ThermalCellState(temperature: -77, latentHeat: -1, burnElapsed: 5)
            var simulation = Simulation(seed: 1)
            simulation.exchangesWithAmbient = false
            let start = CellPosition(x: 5, y: startY)
            try simulation.enqueue(SimulationCommand(tick: 1, position: start, material: .sand))
            try simulation.advance()
            let placed = try XCTUnwrap(sandCell(in: simulation, x: 5, below: startY))
            XCTAssertTrue(try simulation.setThermalState(carried, at: placed))
            for _ in 0..<12 { try simulation.advance() }
            let landed = try XCTUnwrap(sandCell(in: simulation, x: 5, below: startY))
            XCTAssertLessThan(landed.y, placed.y - 3)
            XCTAssertEqual(try simulation.thermalState(at: landed), carried)
        }
    }

    private func sandCell(in simulation: Simulation, x: Int, below top: Int) throws -> CellPosition? {
        try (-120...top).map { CellPosition(x: x, y: $0) }.first { try simulation.snapshot.material(at: $0) == .sand }
    }

    // MARK: Explosions and generation

    func testExplosionWritesNamedStatesForFireAndSteam() throws {
        var simulation = Simulation(seed: 3)
        for x in -8...8 { for y in -8...8 { simulation.set(.lava, at: CellPosition(x: x, y: y)) } }
        var exploded: Set<CellPosition> = []
        var count = 0
        let result = simulation.applyExplosion(input: ExplosionInput(center: origin, radius: 6, power: 400),
                                               tick: 1, explodedCells: &exploded, blastCellCount: &count)
        XCTAssertFalse(result.destroyed.isEmpty)
        var seen: Set<Material> = []
        for position in exploded {
            let material = simulation.material(at: position)
            let state = try simulation.thermalState(at: position)
            seen.insert(material)
            switch material {
            case .fire: XCTAssertEqual(state, FireBehavior.explosionFireThermalState)
            case .steam: XCTAssertEqual(state, SteamBehavior.explosionSteamThermalState)
            case .empty: XCTAssertEqual(state, .zero)
            default: break
            }
        }
        XCTAssertTrue(seen.isSuperset(of: [.fire, .steam, .empty]), "\(seen)")
    }

    func testGeneratedCellsStartInTheStartState() {
        var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        for material in Material.allCases { cells[Int(material.rawValue) + 3] = material }
        let content = StreamedWorldGenerator(seed: 1)
            .simulationChunkContent(at: ChunkPosition(x: 0, y: 0), cells: cells)
        for material in Material.allCases {
            XCTAssertEqual(content.thermalStates[Int(material.rawValue) + 3],
                           MaterialBehavior.forMaterial(material).initialThermalState(ambient: 0), "\(material)")
        }
    }

    // MARK: Layout and digest

    func testCellStateStaysTwelveBytes() {
        XCTAssertEqual(MemoryLayout<ThermalCellState>.stride, 12)
    }

    func testDigestCoversEveryThermalFieldExceptTheSteamDragPhase() {
        let base = ThermalCellState(burnElapsed: 1, fireElapsed: 1)
        func digest(_ change: (inout ThermalCellState) -> Void) -> UInt64 {
            var state = base
            change(&state)
            var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
            var thermalStates = [ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount)
            cells[9] = .slime
            thermalStates[9] = state
            return SimulationSnapshot(
                tick: 1, seed: 1, randomState: 1,
                chunks: [ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells, thermalStates: thermalStates)],
                blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [], debris: [], rigidBodies: []).digest
        }
        let unchanged = digest { _ in }
        let changed = [
            digest { $0.isBurning.toggle() }, digest { $0.burnElapsed += 1 },
            digest { $0.fireElapsed += 1 }, digest { $0.temperature = 1 }, digest { $0.temperature = -1 },
            digest { $0.temperature = 256 }, digest { $0.latentHeat = 1 }, digest { $0.latentHeat = 256 },
            digest { $0.turnCount = 1 },
        ]
        XCTAssertEqual(Set(changed + [unchanged]).count, changed.count + 1, "every change gives its own digest")
        XCTAssertEqual(digest { $0.steamDragPhase = 5 }, unchanged)
    }
}
