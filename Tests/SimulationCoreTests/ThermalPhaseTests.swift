import XCTest
@testable import SimulationCore

/// `ThermalPhase.adding` alone: exact energy, the latent plateaus, and the
/// limits of the stored state.
final class ThermalPhaseTests: XCTestCase {
    private typealias Cell = (material: Material, state: ThermalCellState)

    private func energy(_ cell: Cell) -> Int { ThermalPhase.energy(of: cell.material, state: cell.state) }

    /// The energy at which `product` begins when it is reached through `edge`.
    private func threshold(_ edge: ThermalProperties.PhaseEdge) -> Int {
        ThermalPhase.energy(of: edge.product, state: ThermalCellState(temperature: edge.temperature))
    }

    /// The energy with temperature and latent heat both at their upper limits.
    private func mostEnergy(of material: Material) -> Int {
        ThermalPhase.energy(of: material, state: ThermalCellState(temperature: .max, latentHeat: .max))
    }

    /// Energies of both signs from arbitrary states: nothing gained or lost, and
    /// every change is one its material's edges allow at that energy.
    func testAddingKeepsTheEnergyOfEveryMaterial() {
        var random = SplitMix64(seed: DailySeed.seed(for: Date()))
        for material in Material.allCases where material != .empty {
            for _ in 0..<4_000 {
                let state = ThermalCellState(temperature: Int16(random.nextInt(in: -4_000...20_000)),
                                             latentHeat: Int16(random.nextInt(in: -5_000...5_000)))
                let added = random.nextInt(in: -40_000...40_000)
                let nucleated = random.nextInt(in: 0...1) == 1
                let start: Cell = (material, state)
                guard let result = ThermalPhase.outcome(adding: added, to: material, state: state,
                                                        nucleated: nucleated, rows: ThermalPropertyTable.rows) else {
                    // Only what boils can end past the limits here, as steam.
                    XCTAssertTrue(material == .water || material == .permafrost, "\(material)")
                    XCTAssertGreaterThan(energy(start) + added, mostEnergy(of: .steam), "\(state) refuses \(added)")
                    continue
                }
                XCTAssertEqual(energy((result.material, result.state)), energy(start) + added,
                               "\(material) \(state) + \(added)")
                XCTAssertEqual(result.changeCount == 0, result.material == material)
                let row = result.material.properties.thermal
                if let edge = row.warming { XCTAssertLessThan(energy((result.material, result.state)), threshold(edge)) }
                if let edge = row.cooling { XCTAssertGreaterThan(energy((result.material, result.state)), threshold(edge)) }
            }
        }
    }

    /// Long walks of small steps. Once a material has changed, it changes back
    /// only after the whole latent heat has flowed back.
    func testNoReverseChangeBeforeTheLatentHeatFlowedBack() {
        var random = SplitMix64(seed: DailySeed.seed(for: Date()))
        var reverseChanges = 0
        for material in Material.allCases where material != .empty {
            for _ in 0..<20 {
                var cell: Cell = (material, ThermalCellState(
                    temperature: material.properties.thermal.startTemperature ?? 0))
                var entered: (from: Material, energy: Int, latentHeat: Int)?
                var drift = 1
                for _ in 0..<3_000 {
                    // Turns round now and then, so the walk crosses edges both ways.
                    if random.nextInt(in: 0...99) == 0 { drift = -drift }
                    let added = drift * random.nextInt(in: 0...64) + random.nextInt(in: -8...8)
                    guard abs(Int(cell.state.temperature)) < 25_000 || (added > 0) != (cell.state.temperature > 0) else {
                        continue
                    }
                    let before = cell
                    cell = ThermalPhase.adding(added, to: cell.material, state: cell.state, nucleated: true)
                    XCTAssertEqual(energy(cell), energy(before) + added)
                    guard cell.material != before.material else { continue }
                    if let last = entered, last.from == cell.material {
                        XCTAssertGreaterThanOrEqual(abs(energy(cell) - last.energy), last.latentHeat)
                        reverseChanges += 1
                    }
                    let row = before.material.properties.thermal
                    guard let edge = [row.warming, row.cooling].compactMap({ $0 })
                        .first(where: { $0.product == cell.material }) else {
                        XCTFail("\(before.material) has no edge to \(cell.material)")
                        return
                    }
                    entered = (before.material, threshold(edge), Int(edge.latentHeat))
                }
            }
        }
        XCTAssertGreaterThan(reverseChanges, 20)
    }

    func testMeltingAndFreezingTakeTheWholeLatentHeat() {
        let zero = ThermalCellState.temperature(celsius: 0)
        let almost = ThermalPhase.adding(320 + 1_279, to: .ice, state: ThermalCellState(temperature: -640))
        XCTAssertEqual(almost.material, .ice)
        XCTAssertEqual(almost.state, ThermalCellState(temperature: zero, latentHeat: 1_279))
        let melted = ThermalPhase.adding(1, to: almost.material, state: almost.state)
        XCTAssertEqual(melted.material, .water)
        XCTAssertEqual(melted.state, ThermalCellState(temperature: zero))
        let freezing = ThermalPhase.adding(-1_279, to: .water, state: melted.state, nucleated: true)
        XCTAssertEqual(freezing.material, .water)
        XCTAssertEqual(freezing.state, ThermalCellState(temperature: zero, latentHeat: -1_279))
        XCTAssertEqual(ThermalPhase.adding(-1, to: .water, state: freezing.state, nucleated: true).material, .ice)
    }

    func testWaterWithoutIceBesideItCoolsToMinusTenFirst() {
        let start = ThermalCellState(temperature: ThermalCellState.temperature(celsius: 0))
        let cold = ThermalPhase.adding(-319, to: .water, state: start)
        XCTAssertEqual(cold.state, ThermalCellState(temperature: -479, latentHeat: -1))
        let freezing = ThermalPhase.adding(-1, to: .water, state: cold.state)
        XCTAssertEqual(freezing.material, .water)
        XCTAssertEqual(freezing.state, ThermalCellState(temperature: -320, latentHeat: -320))
    }

    func testOneStepCanPassTwoPhases() {
        let boiled = ThermalPhase.outcome(adding: 10_000, to: .ice, state: ThermalCellState(temperature: -640),
                                          nucleated: false, rows: ThermalPropertyTable.rows)
        XCTAssertEqual(boiled?.material, .steam)
        XCTAssertEqual(boiled?.firstChange, .melted)
        XCTAssertEqual(boiled?.secondChange, .boiled)
        XCTAssertEqual(ThermalPhase.adding(-10_000, to: .steam, state: boiled!.state, nucleated: true).state,
                       ThermalCellState(temperature: -640))
    }

    /// Lava hardens but rock never melts, and permafrost never freezes back.
    func testOneWayChanges() {
        XCTAssertEqual(ThermalPhase.adding(40_000, to: .solid, state: .zero).material, .solid)
        let melted = ThermalPhase.adding(3_000, to: .permafrost, state: .zero)
        XCTAssertEqual(melted.material, .water)
        XCTAssertEqual(ThermalPhase.adding(-9_000, to: melted.material, state: melted.state, nucleated: true).material,
                       .ice)
    }

    /// The other fields travel along; only the drag count, which belongs to
    /// steam, restarts on a change.
    func testOtherFieldsAreKept() {
        let state = ThermalCellState(temperature: 1_200, isBurning: true, burnElapsed: 5, fireElapsed: 6,
                                     steamDragPhase: 9, turnCount: 3)
        var expected = state
        expected.temperature = 1_210
        XCTAssertEqual(ThermalPhase.adding(20, to: .water, state: state).state, expected)
        let boiled = ThermalPhase.adding(700, to: .water, state: state)
        XCTAssertEqual(boiled.material, .steam)
        expected.steamDragPhase = 0
        expected.temperature = boiled.state.temperature
        expected.latentHeat = boiled.state.latentHeat
        XCTAssertEqual(boiled.state, expected)
    }

    /// At the Int16 limit the excess goes to the latent heat; when that is full
    /// too, the energy is refused instead of dropped.
    func testEnergyPastTheStoredRangeIsKeptOrRefused() {
        for (material, capacity) in [(Material.solid, 2), (.steam, 1), (.oil, 1)] {
            let top = ThermalCellState(temperature: .max)
            let kept = ThermalPhase.adding(32_767, to: material, state: top)
            XCTAssertEqual(kept.state, ThermalCellState(temperature: .max, latentHeat: 32_767))
            XCTAssertNil(ThermalPhase.outcome(adding: 1, to: material, state: kept.state, nucleated: false,
                                              rows: ThermalPropertyTable.rows))
            XCTAssertEqual(ThermalPhase.adding(-32_767 - capacity, to: material, state: kept.state).state,
                           ThermalCellState(temperature: .max - 1))
        }
        let bottom = ThermalPhase.adding(-32_768, to: .ice, state: ThermalCellState(temperature: .min))
        XCTAssertEqual(bottom.state, ThermalCellState(temperature: .min, latentHeat: .min))
        XCTAssertNil(ThermalPhase.outcome(adding: -1, to: .ice, state: bottom.state, nucleated: false,
                                          rows: ThermalPropertyTable.rows))
    }

    func testAnEmptyCellTakesNoEnergy() {
        XCTAssertEqual(ThermalPhase.energy(of: .empty, state: .zero), 0)
        XCTAssertEqual(ThermalPhase.adding(0, to: .empty, state: .zero).state, .zero)
        XCTAssertNil(ThermalPhase.outcome(adding: 1, to: .empty, state: .zero, nucleated: false,
                                          rows: ThermalPropertyTable.rows))
    }
}
