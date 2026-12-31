import XCTest
@testable import SimulationCore

/// The catalog's thermal rows: complete, shared with their stepper, and with
/// offsets that make a phase change keep the cell's energy.
final class ThermalCatalogTests: XCTestCase {
    private static let edges: [(material: Material, edge: ThermalProperties.PhaseEdge, isWarming: Bool)] =
        Material.allCases.flatMap { material -> [(Material, ThermalProperties.PhaseEdge, Bool)] in
            let row = material.properties.thermal
            return [row.warming.map { (material, $0, true) }, row.cooling.map { (material, $0, false) }]
                .compactMap { $0 }
        }

    func testEveryRowMatchesTheSpecification() {
        for material in Material.allCases {
            let row = material.properties.thermal
            let expected: (capacity: UInt8, conductivity: UInt8, loss: UInt8, start: Double?) = switch material {
            case .empty: (0, 1, 0, nil)
            case .ice: (1, 64, 0, -20)
            case .water: (2, 64, 2, nil)
            case .permafrost: (2, 64, 0, nil)
            case .steam: (1, 1, 8, 250)
            case .lava: (4, 64, 1, 1_100)
            case .fire: (1, 4, 0, 770)
            case .pitch, .oil, .blood, .corpse, .coal, .wood: (1, 4, 0, nil)
            default: (2, 2, 64, nil)
            }
            XCTAssertEqual(row.heatCapacity, expected.capacity, "\(material)")
            XCTAssertEqual(row.conductivity, expected.conductivity, "\(material)")
            XCTAssertEqual(row.ambientLoss, expected.loss, "\(material)")
            XCTAssertEqual(row.startTemperature.map { ThermalCellState(temperature: $0).temperatureCelsius },
                           expected.start, "\(material)")
            if material.properties.isFlammable { XCTAssertEqual(row, .fuel, "\(material)") }
        }
        XCTAssertEqual(Material.crystal.properties.thermal, Material.sanctuaryWall.properties.thermal)
    }

    func testMaterialsThatShareAStepperShareTheirThermalRow() {
        for material in Material.allCases {
            XCTAssertEqual(MaterialBehavior.forMaterial(material).material.properties.thermal,
                           material.properties.thermal, "\(material)")
        }
    }

    func testEveryKindIsTheRowOfAMaterial() {
        XCTAssertEqual(Set(Material.allCases.map(\.properties.thermalKind)), Set(ThermalKind.allCases))
    }

    func testTableHoldsTheCatalogRows() {
        for rawValue in 0...UInt8.max {
            XCTAssertEqual(ThermalPropertyTable.rows[Int(rawValue)],
                           Material(rawValue: rawValue)?.properties.thermal ?? .empty)
        }
    }

    func testPhaseEdges() {
        let expected: [(Material, Material, PhaseChangeKind, Double, Int16)] = [
            (.water, .steam, .boiled, 100, 450), (.water, .ice, .frozen, 0, 1_280),
            (.steam, .water, .condensed, 100, 450), (.lava, .solid, .hardened, 700, 4_500),
            (.ice, .water, .melted, 0, 1_280), (.permafrost, .water, .melted, 60, 1_280),
        ]
        XCTAssertEqual(Self.edges.count, expected.count)
        for (material, product, kind, celsius, latentHeat) in expected {
            let edge = Self.edges.first { $0.material == material && $0.edge.product == product }?.edge
            XCTAssertEqual(edge?.kind, kind)
            XCTAssertEqual(edge?.latentHeat, latentHeat)
            XCTAssertEqual(edge.map { ThermalCellState(temperature: $0.temperature).temperatureCelsius }, celsius)
        }
        XCTAssertEqual(Material.water.properties.thermal.cooling?.unnucleatedTemperature,
                       ThermalCellState.temperature(celsius: -10))
    }

    func testPhaseOffsetsKeepTheEnergyAcrossEveryEdge() {
        for (material, edge, isWarming) in Self.edges {
            let latentHeat = isWarming ? edge.latentHeat : -edge.latentHeat
            XCTAssertEqual(
                ThermalPhase.energy(of: material, state: ThermalCellState(temperature: edge.temperature,
                                                                          latentHeat: latentHeat)),
                ThermalPhase.energy(of: edge.product, state: ThermalCellState(temperature: edge.temperature)),
                "\(material) to \(edge.product)")
        }
    }

    /// W, the energy that boils one water cell away from 20 °C, is a tenth of
    /// what fresh lava holds above the 700 °C rock it hardens into.
    func testFreshLavaBoilsTenWaterCells() throws {
        let water = ThermalPhase.energy(of: .water, state: .zero)
        let steam = ThermalPhase.energy(of: .steam, state: ThermalCellState(
            temperature: ThermalCellState.temperature(celsius: 100)))
        XCTAssertEqual(steam - water, 3_010)
        let start = try XCTUnwrap(Material.lava.properties.thermal.startTemperature)
        let lava = ThermalPhase.energy(of: .lava, state: ThermalCellState(temperature: start))
        let rock = ThermalPhase.energy(of: .solid, state: ThermalCellState(
            temperature: ThermalCellState.temperature(celsius: 700)))
        XCTAssertEqual(lava - rock, 10 * (steam - water))
    }

    func testTemperatureCelsiusIsExact() {
        XCTAssertEqual(ThermalCellState.zero.temperatureCelsius, 20)
        XCTAssertEqual(ThermalCellState(temperature: 1).temperatureCelsius, 20.0625)
        XCTAssertEqual(ThermalCellState(temperature: -320).temperatureCelsius, 0)
        XCTAssertEqual(ThermalCellState.temperature(celsius: 1_100), 17_280)
    }
}
