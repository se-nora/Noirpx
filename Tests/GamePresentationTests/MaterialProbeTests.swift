import XCTest
import GamePresentation
@testable import SimulationCore

final class MaterialProbeTests: XCTestCase {
    func testMaterialNameMapping() {
        XCTAssertEqual(Material.empty.materialName, "Empty")
        XCTAssertEqual(Material.sand.materialName, "Sand")
        XCTAssertEqual(Material.water.materialName, "Water")
        XCTAssertEqual(Material.fire.materialName, "Fire")
        XCTAssertEqual(Material.solid.materialName, "Rock")
        XCTAssertEqual(Material.pitch.materialName, "Pitch")
        XCTAssertEqual(Material.oil.materialName, "Lamp oil")
        XCTAssertEqual(Material.steam.materialName, "Steam")
        XCTAssertEqual(Material.lava.materialName, "Lava")
        XCTAssertEqual(Material.acid.materialName, "Acid")
        XCTAssertEqual(Material.blood.materialName, "Blood")
        XCTAssertEqual(Material.slime.materialName, "Slime")
        XCTAssertEqual(Material.ice.materialName, "Ice")
        XCTAssertEqual(Material.gunpowder.materialName, "Gunpowder")
        XCTAssertEqual(Material.gold.materialName, "Gold")
        XCTAssertEqual(Material.magicLiquid.materialName, "Magic liquid")
        // For all non-empty materials, materialName equals wandName
        for mat in Material.allCases where mat != .empty {
            XCTAssertEqual(mat.materialName, mat.wandName, "\(mat) name mismatch")
        }
    }

    func testProbeReadsSnapshotMaterial() throws {
        var sim = Simulation(seed: 0)
        try sim.enqueue(.init(tick: 1, position: .init(x: 3, y: 4), material: .water))
        try sim.enqueue(.init(tick: 1, position: .init(x: 0, y: 0), material: .sand))
        // Freeze physics far from the test area so materials stay put
        try sim.advance(activeChunks: ChunkRegion(x: 1000...1000, y: 1000...1000))

        let snap = sim.snapshot
        XCTAssertEqual(MaterialProbe.label(at: .init(x: 3, y: 4), in: snap), "Water (20°C)")
        XCTAssertEqual(MaterialProbe.label(at: .init(x: 0, y: 0), in: snap), "Sand (20°C)")
        XCTAssertEqual(MaterialProbe.label(at: .init(x: 100, y: 100), in: snap), "Empty (20°C)")
        // Out-of-world position throws in snapshot.material(at:) → probe returns nil
        XCTAssertNil(MaterialProbe.label(at: .init(x: 1_000_001, y: 0), in: snap))
    }

    func testProbeFollowsMaterialChangesAcrossTicks() throws {
        var sim = Simulation(seed: 0)
        try sim.enqueue(.init(tick: 1, position: .init(x: 0, y: 0), material: .water))
        try sim.advance(activeChunks: ChunkRegion(x: 1000...1000, y: 1000...1000))
        XCTAssertEqual(MaterialProbe.label(at: .init(x: 0, y: 0), in: sim.snapshot), "Water (20°C)")

        try sim.enqueue(.init(tick: 2, position: .init(x: 0, y: 0), material: .empty))
        try sim.advance(activeChunks: ChunkRegion(x: 1000...1000, y: 1000...1000))
        XCTAssertEqual(MaterialProbe.label(at: .init(x: 0, y: 0), in: sim.snapshot), "Empty (20°C)")
    }

    func testProbeReadsTheCellsOwnTemperature() throws {
        var sim = Simulation(seed: 0)
        try sim.enqueue(.init(tick: 1, position: .init(x: 0, y: 0), material: .lava))
        try sim.enqueue(.init(tick: 1, position: .init(x: 5, y: 0), material: .ice))
        try sim.advance(activeChunks: ChunkRegion(x: 1000...1000, y: 1000...1000))

        XCTAssertEqual(MaterialProbe.label(at: .init(x: 0, y: 0), in: sim.snapshot), "Lava (1100°C)")
        XCTAssertEqual(MaterialProbe.label(at: .init(x: 5, y: 0), in: sim.snapshot), "Ice (-20°C)")
    }

    func testLabelFollowsACellAsItCools() throws {
        var sim = Simulation(seed: 0)
        for y in 9...11 {
            for x in 9...11 {
                try sim.enqueue(.init(tick: 1, position: .init(x: x, y: y), material: x == 10 && y == 10 ? .lava : .solid))
            }
        }
        let lava = CellPosition(x: 10, y: 10)
        try sim.advance(activeChunks: ChunkRegion(x: 1000...1000, y: 1000...1000))
        XCTAssertEqual(MaterialProbe.label(at: lava, in: sim.snapshot), "Lava (1100°C)")

        for _ in 0..<40 { try sim.advance(activeChunks: ChunkRegion(x: 0...0, y: 0...0)) }
        let label = try XCTUnwrap(MaterialProbe.label(at: lava, in: sim.snapshot))
        let degrees = try XCTUnwrap(Int(label.dropFirst("Lava (".count).dropLast("°C)".count)), label)
        XCTAssertTrue(label.hasPrefix("Lava ("), label)
        XCTAssertLessThan(degrees, 1100)
    }

    func testTemperatureIsRoundedToWholeDegrees() {
        func label(_ sixteenths: Int16) -> String {
            MaterialProbe.label(for: .water,
                                temperatureCelsius: ThermalCellState(temperature: sixteenths).temperatureCelsius)
        }
        XCTAssertEqual(label(7), "Water (20°C)")
        XCTAssertEqual(label(9), "Water (21°C)")
        XCTAssertEqual(label(-20 * 16 - 7), "Water (0°C)", "no negative zero")
        XCTAssertEqual(label(-20 * 16 - 9), "Water (-1°C)")
    }

    func testEmptyCellReadsTheAmbientTemperatureOfItsLevel() throws {
        var sim = Simulation(seed: 0)
        sim.ambientField = .uniform(ThermalCellState.temperature(celsius: -5))
        try sim.enqueue(.init(tick: 1, position: .init(x: 0, y: 0), material: .lava))
        try sim.advance(activeChunks: ChunkRegion(x: 1000...1000, y: 1000...1000))

        XCTAssertEqual(MaterialProbe.label(at: .init(x: 0, y: 0), in: sim.snapshot), "Lava (1100°C)")
        XCTAssertEqual(MaterialProbe.label(at: .init(x: 1, y: 0), in: sim.snapshot), "Empty (-5°C)")
        XCTAssertEqual(MaterialProbe.label(at: .init(x: 500, y: 0), in: sim.snapshot), "Empty (-5°C)",
                       "a chunk that holds nothing")
    }

    /// Every cell of a tile reads the temperature of the band at the tile's
    /// centre, on both sides of a border between two bands.
    func testEmptyCellReadsTheAmbientTemperatureOfItsBand() throws {
        let seed = DailySeed.seed(for: Date())
        let generator = StreamedWorldGenerator(seed: seed)
        var sim = Simulation(seed: seed)
        sim.ambientField = .streamedBands(generator)
        let snapshot = sim.snapshot
        for boundary in 3...7 {
            let depth = StreamedWorldGenerator.bandSpacing * boundary
            var read = Set<Double>()
            for tileY in (-(depth + 512) / 32)...(-depth / 32) {
                let centre = CellPosition(x: 48, y: tileY * 32 + 16)
                let ambient = CaveBiomeRoster.ambientTemperature(forLevel: generator.band(at: centre) + 1)
                let expected = ThermalCellState(temperature: ambient).temperatureCelsius
                for cell in [CellPosition(x: 32, y: tileY * 32), CellPosition(x: 63, y: tileY * 32 + 31)] {
                    XCTAssertEqual(try snapshot.temperatureCelsius(at: cell), expected, "\(cell)")
                }
                read.insert(expected)
            }
            XCTAssertEqual(read, Set([boundary, boundary + 1].map {
                ThermalCellState(temperature: CaveBiomeRoster.ambientTemperature(forLevel: $0)).temperatureCelsius
            }), "both sides of border \(boundary)")
        }
    }

    func testAmbientTemperatureIsNotPartOfTheDigest() {
        var sim = Simulation(seed: 0)
        let digest = sim.snapshot.digest
        sim.ambientField = .uniform(ThermalCellState.temperature(celsius: 35))
        XCTAssertEqual(sim.snapshot.digest, digest)
    }
}
