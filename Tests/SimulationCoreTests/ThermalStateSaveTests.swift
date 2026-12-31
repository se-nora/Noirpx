import XCTest
@testable import SimulationCore

/// The Beacon Run, cave world and Cave Run save formats keep `temperature`,
/// `latentHeat` and `turnCount` and refuse a turn count its material never
/// reaches. The streamed format is covered in `StreamedRunCodecTests`.
final class ThermalStateSaveTests: XCTestCase {
    private let codec = SaveCodec()

    /// Recognisable in the bytes: no other field of these saves holds this temperature.
    private static let markedTemperature: Int16 = 0x2BCD

    private static let entries: [(position: CellPosition, material: Material, state: ThermalCellState)] = [
        (CellPosition(x: 40, y: 50), .sand, ThermalCellState(temperature: .min, latentHeat: .min)),
        (CellPosition(x: 41, y: 50), .water, ThermalCellState(temperature: -320, latentHeat: -1279)),
        (CellPosition(x: 42, y: 50), .solid, ThermalCellState(temperature: -1, latentHeat: -1)),
        (CellPosition(x: 43, y: 50), .magicLiquid, ThermalCellState(turnCount: 7)),
        (CellPosition(x: 44, y: 50), .lava, ThermalCellState(temperature: .max, latentHeat: .max)),
        (CellPosition(x: 45, y: 50), .slime, ThermalCellState(temperature: markedTemperature, turnCount: 2)),
    ]

    private func fill(_ simulation: inout Simulation, slimeTurnCount: UInt8 = 2) {
        for entry in Self.entries {
            var state = entry.state
            if entry.material == .slime { state.turnCount = slimeTurnCount }
            simulation.set(entry.material, at: entry.position, thermal: state)
        }
    }

    private func assertEntries(in simulation: Simulation, line: UInt = #line) throws {
        for entry in Self.entries {
            XCTAssertEqual(simulation.material(at: entry.position), entry.material, line: line)
            XCTAssertEqual(try simulation.thermalState(at: entry.position), entry.state, "\(entry.material)", line: line)
        }
    }

    /// `bytes` with the marked slime cell's turn count replaced.
    private func settingSlimeTurnCount(_ turnCount: UInt8, in bytes: [UInt8],
                                       hasSteamDragPhase: Bool) throws -> [UInt8] {
        // Burning, two ages and the drag phase, all 0, lie between material and temperature.
        let pattern = [Material.slime.rawValue] + [UInt8](repeating: 0, count: hasSteamDragPhase ? 7 : 5)
            + [UInt8(Self.markedTemperature & 0xFF), UInt8(Self.markedTemperature >> 8)]
        let matches = bytes.indices.dropLast(20).filter { Array(bytes[$0..<$0 + pattern.count]) == pattern }
        XCTAssertEqual(matches.count, 1)
        // The latent heat comes between the temperature and the turn count.
        let offset = try XCTUnwrap(matches.first) + pattern.count + 2
        XCTAssertEqual(bytes[offset], 2)
        var result = bytes
        result[offset] = turnCount
        return result
    }

    private var slimeError: SaveError {
        let (chunk, index) = SimulationGrid.locate(CellPosition(x: 45, y: 50))
        return .invalidCellEntry(chunk: chunk, localIndex: UInt32(index))
    }

    private func assertThrows<T>(_ expression: @autoclosure () throws -> T, line: UInt = #line) {
        XCTAssertThrowsError(try expression(), line: line) { XCTAssertEqual($0 as? SaveError, slimeError, line: line) }
    }

    func testValidTurnCountsPerMaterial() {
        for material in Material.allCases {
            let limit = MaterialBehavior.forMaterial(material).turnCountLimit
            var state = MaterialBehavior.forMaterial(material).initialThermalState(ambient: 0)
            for turnCount in 0...UInt8.max {
                state.turnCount = turnCount
                XCTAssertEqual(SaveCodec.isValidThermalState(state, of: material), turnCount < limit,
                               "\(material) \(turnCount)")
            }
        }
    }

    /// A saved state must be the one its cell's energy gives; any other would
    /// change its material, or its split of the energy, on the next exchange.
    func testOnlyTheStateOfItsEnergyIsValid() {
        let cases: [(Material, ThermalCellState, Bool)] = [
            (.solid, ThermalCellState(temperature: 5, latentHeat: 1), true),
            (.solid, ThermalCellState(temperature: 5, latentHeat: 2), false),
            (.solid, ThermalCellState(temperature: 5, latentHeat: -1), false),
            (.solid, ThermalCellState(temperature: -5, latentHeat: -1), true),
            (.lava, .zero, false),
            (.steam, .zero, false),
            (.ice, .zero, false),
            (.water, ThermalCellState(temperature: -400), true), // supercooled
            (.water, ThermalCellState(temperature: -320, latentHeat: -700), true), // freezing
            (.water, ThermalCellState(temperature: -500), false),
            (.water, ThermalCellState(temperature: 2_000), false),
            (.empty, ThermalCellState(temperature: 1), false),
        ]
        for (material, state, valid) in cases {
            XCTAssertEqual(SaveCodec.isValidThermalState(state, of: material), valid, "\(material) \(state)")
        }
    }

    // MARK: Beacon Run

    private func beaconRun(slimeTurnCount: UInt8 = 2) throws -> BeaconRun {
        let run = try BeaconRun(seed: 42)
        var simulation = run.simulation
        fill(&simulation, slimeTurnCount: slimeTurnCount)
        return BeaconRun(seed: run.seed, course: run.course, simulation: simulation, character: run.character,
                         collected: run.collected, outcome: run.outcome, facing: run.facing,
                         pulseCooldown: run.pulseCooldown, pulseFlash: run.pulseFlash,
                         pulseFlashRemaining: run.pulseFlashRemaining, health: run.health,
                         damageCooldown: run.damageCooldown, lastDamageSource: run.lastDamageSource,
                         ventCooling: run.ventCooling, warden: run.warden)
    }

    func testBeaconRunRoundTripAndRejection() throws {
        let run = try beaconRun()
        let bytes = try codec.encode(run)
        let decoded = try codec.decode(bytes)
        try assertEntries(in: decoded.simulation)
        XCTAssertEqual(decoded.simulation.snapshot.digest, run.simulation.snapshot.digest)

        assertThrows(try codec.decode(settingSlimeTurnCount(3, in: bytes, hasSteamDragPhase: false)))
        assertThrows(try codec.decode(settingSlimeTurnCount(255, in: bytes, hasSteamDragPhase: false)))
        assertThrows(try codec.encode(beaconRun(slimeTurnCount: 3)))
    }

    // MARK: Cave world

    private func caveBytes(_ simulation: Simulation) throws -> [UInt8] {
        try simulation.encodedCaveRun(digest: simulation.snapshot.digest, characterPosition: CellPosition(x: 0, y: 8),
                                      characterGrounded: true, characterVerticalVelocity: 0,
                                      characterVerticalRemainder: 0)
    }

    func testCaveWorldRoundTripAndRejection() throws {
        var simulation = Simulation(seed: 3)
        fill(&simulation)
        let bytes = try caveBytes(simulation)
        var loaded = Simulation(seed: 3)
        try loaded.loadCaveRun(from: bytes)
        try assertEntries(in: loaded)
        XCTAssertEqual(loaded.snapshot.digest, simulation.snapshot.digest)

        assertThrows(try codec.decodeCaveRun(settingSlimeTurnCount(3, in: bytes, hasSteamDragPhase: true)))
        var invalid = Simulation(seed: 3)
        fill(&invalid, slimeTurnCount: 3)
        assertThrows(try caveBytes(invalid))
    }

    // MARK: Cave Run

    func testCaveRunRoundTripAndRejection() throws {
        var run = try CaveRun(seed: 1, width: 128, height: 128)
        fill(&run.simulation)
        let bytes = try codec.encodeRun(run)
        let restored = try CaveRun.restore(from: codec.decodeRun(bytes))
        try assertEntries(in: restored.simulation)
        XCTAssertEqual(restored.simulation.snapshot.digest, run.simulation.snapshot.digest)

        let invalid = try editingRunContent(bytes) {
            $0 = try settingSlimeTurnCount(3, in: $0, hasSteamDragPhase: true)
        }
        assertThrows(try codec.decodeRun(invalid))
        fill(&run.simulation, slimeTurnCount: 3)
        assertThrows(try codec.encodeRun(run))
    }
}
