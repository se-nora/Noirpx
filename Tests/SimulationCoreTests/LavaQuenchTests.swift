import XCTest
@testable import SimulationCore

/// Lava pays for the water it boils: each quench turn boils one cardinal water cell and
/// costs that cell's boil price, 3010 e at 20 °C; lava that cannot keep more than 256 e
/// above its hardening point hardens on its quench.
final class LavaQuenchTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    private let origin = CellPosition(x: 0, y: 0)

    // MARK: - Direct resolve

    private func resolve(world: [CellPosition: Material], fill: Material = .empty,
                         energy: Int, burnElapsed: UInt16 = 0) -> MaterialAction {
        let state = ThermalCellState.lava(energyAboveHardening: energy, burnElapsed: burnElapsed)
        let origin = origin
        return MaterialBehavior.forMaterial(.lava).resolve(
            source: origin, current: .lava, destinations: [], direction: 1, maximumY: 10,
            canVisit: { _ in true },
            material: { world[$0] ?? fill },
            moved: .empty, secondary: [],
            thermal: { $0 == origin ? state : .zero })
    }

    private func steamWrites(_ action: MaterialAction) -> [CellPosition] {
        action.writes.filter { $0.1 == .steam }.map(\.0)
    }

    private func hardens(_ action: MaterialAction) -> Bool {
        action.writes.contains { $0.0 == origin && $0.1 == .solid }
    }

    func testFreshLavaBoilsTenWaterCellsBeforeHardening() throws {
        var state = MaterialBehavior.forMaterial(.lava).initialThermalState(ambient: 0)
        var steamCount = 0
        var turns = 0
        let behavior = MaterialBehavior.forMaterial(.lava)
        let origin = origin
        while turns < 50 {
            turns += 1
            let current = state
            let action = behavior.resolve(
                source: origin, current: .lava, destinations: [], direction: 1, maximumY: 10,
                canVisit: { _ in true },
                material: { $0 == origin ? .lava : .water },
                moved: .empty, secondary: [],
                thermal: { $0 == origin ? current : .zero })
            steamCount += steamWrites(action).count
            if hardens(action) { break }
            guard let next = action.thermalWrites.first(where: { $0.0 == origin }) else {
                return XCTFail("a quench turn that keeps the lava writes its thermal state back")
            }
            state = try XCTUnwrap(next.1)
        }
        XCTAssertEqual(steamCount, 10)
        XCTAssertEqual(turns, 10)
    }

    /// The boil count is the energy over the price, rounded up, except that 256 e or
    /// less left after a boil goes into the same steam.
    func testBoilCountIsCeilingOfEnergyOverPrice() {
        let table: [(energy: Int, boils: Int)] = [
            (30_100, 10), (6_020, 2), (4_500, 2), (3_267, 2), (3_266, 1), (3_010, 1), (3_009, 1), (1, 1),
        ]
        XCTAssertEqual(ThermalCellState.zero.temperature, 0, "the water of the table is at 20 °C")
        let behavior = MaterialBehavior.forMaterial(.lava)
        let origin = origin
        for entry in table {
            for burnElapsed: UInt16 in [0, 3] {
                var state = ThermalCellState.lava(energyAboveHardening: entry.energy,
                                                  burnElapsed: burnElapsed)
                var boils = 0
                var hardened = false
                while !hardened && boils < 50 {
                    let current = state
                    let action = behavior.resolve(
                        source: origin, current: .lava, destinations: [], direction: 1, maximumY: 10,
                        canVisit: { _ in true },
                        material: { $0 == origin ? .lava : .water },
                        moved: .empty, secondary: [],
                        thermal: { $0 == origin ? current : .zero })
                    boils += steamWrites(action).count
                    hardened = hardens(action)
                    if let next = action.thermalWrites.first(where: { $0.0 == origin }) {
                        state = next.1 ?? .zero
                    }
                }
                XCTAssertTrue(hardened, "energy \(entry.energy) burnElapsed \(burnElapsed) hardens")
                XCTAssertEqual(boils, entry.boils, "energy \(entry.energy) burnElapsed \(burnElapsed)")
            }
        }
    }

    func testQuenchTurnCostsTheBoilPrice() {
        let action = resolve(world: [p(0, -1): .water], energy: 30_100, burnElapsed: 2)
        XCTAssertEqual(action.writes.map(\.0), [p(0, -1)])
        XCTAssertEqual(action.writes.map(\.1), [.steam])
        XCTAssertEqual(action.moved, [p(0, -1)])
        XCTAssertEqual(action.thermalWrites.count, 2)
        XCTAssertTrue(action.thermalWrites.contains {
            $0.0 == p(0, -1) && $0.1 == ThermalCellState(temperature: 1_280)
        })
        XCTAssertTrue(action.thermalWrites.contains {
            $0.0 == origin && $0.1 == .lava(energyAboveHardening: 27_090, burnElapsed: 2)
        })
        XCTAssertTrue(action.thermalTransfers.isEmpty)
    }

    func testLastQuenchHardensToRockAtTheHardeningTemperature() {
        let action = resolve(world: [p(0, -1): .water], energy: 3_010, burnElapsed: 1)
        XCTAssertEqual(action.writes.map(\.0), [origin, p(0, -1)])
        XCTAssertEqual(action.writes.map(\.1), [.solid, .steam])
        XCTAssertEqual(action.moved, [origin, p(0, -1)])
        XCTAssertTrue(action.thermalWrites.contains {
            $0.0 == p(0, -1) && $0.1 == ThermalCellState(temperature: 1_280)
        })
        XCTAssertTrue(action.thermalWrites.contains {
            $0.0 == origin && $0.1?.temperature == ThermalCellState.temperature(celsius: 700) && $0.1?.latentHeat == 0
        })
    }

    func testQuenchOrderPrefersDownLeftRightUp() {
        let world: [CellPosition: Material] = [p(1, 0): .water, p(0, 1): .water]
        let action = resolve(world: world, fill: .solid, energy: 30_100)
        XCTAssertEqual(steamWrites(action), [p(1, 0)])
    }

    func testOnlyTheFirstOfFourWaterNeighboursBoilsPerTurnInNeighbourOrder() {
        var world: [CellPosition: Material] = [
            p(0, -1): .water, p(-1, 0): .water, p(1, 0): .water, p(0, 1): .water,
        ]
        var boiled: [CellPosition] = []
        for _ in 0..<4 {
            let action = resolve(world: world, energy: 30_100)
            XCTAssertEqual(steamWrites(action).count, 1, "exactly one cell boils per turn")
            XCTAssertFalse(hardens(action))
            boiled.append(steamWrites(action)[0])
            world[steamWrites(action)[0]] = .steam
        }
        XCTAssertEqual(boiled, [p(0, -1), p(-1, 0), p(1, 0), p(0, 1)])
    }

    func testDiagonalWaterIsNotAQuench() {
        let diagonals: [CellPosition: Material] = [
            p(-1, -1): .water, p(1, -1): .water, p(-1, 1): .water, p(1, 1): .water,
        ]
        let action = resolve(world: diagonals, fill: .solid, energy: 30_100)
        XCTAssertTrue(steamWrites(action).isEmpty)
        XCTAssertFalse(hardens(action))
        XCTAssertTrue(action.thermalWrites.allSatisfy { $0.0 != origin }, "diagonal water leaves the lava alone")
        XCTAssertEqual(action.restingThermalWrite?.1, .lava(energyAboveHardening: 30_100))
    }

    func testSteamIceAndSolidNeighboursDoNotQuench() {
        for neighbour in [Material.ice, .steam, .solid] {
            let action = resolve(world: [:], fill: neighbour, energy: 30_100)
            XCTAssertTrue(steamWrites(action).isEmpty, "\(neighbour) is not boiled")
            XCTAssertFalse(hardens(action), "\(neighbour) does not harden the lava")
            XCTAssertEqual(action.restingThermalWrite?.1, .lava(energyAboveHardening: 30_100),
                           "\(neighbour) leaves the lava's own turn without a cost")
        }
    }

    // MARK: - Water pocket

    private final class CountingPlayback: AudioPlayback, @unchecked Sendable {
        private var _events: [AudioEvent] = []
        private let lock = NSLock()
        var events: [AudioEvent] {
            lock.lock()
            defer { lock.unlock() }
            return _events
        }
        func play(_ event: AudioEvent) {
            lock.lock()
            _events.append(event)
            lock.unlock()
        }
    }

    private struct Contact: Equatable {
        let tick: UInt64
        let position: CellPosition
        let intensity: UInt8
    }

    /// The lava + water contacts the playback has heard, in order.
    private func lavaWaterContacts(_ playback: CountingPlayback) -> [Contact] {
        playback.events.compactMap { event in
            guard case .materialContact(let material, let secondary, let position, let intensity, let tick) = event,
                  material == .lava, secondary == .water else { return nil }
            return Contact(tick: tick, position: position, intensity: intensity)
        }
    }

    /// A solid ring on the border of x 2...12, y 2...12 holding water on x 3...11,
    /// y 3...11 with one lava cell of the given energy above hardening at (7, 7). No empty or flammable
    /// cell: only quenches act on the lava.
    private func waterPocket(_ lavaEnergy: Int, playback: CountingPlayback,
                             schedule: SimulationSchedule = .singleWorker) throws -> Simulation {
        var sim = Simulation(seed: 1, schedule: schedule)
        for y in 2...12 {
            for x in 2...12 {
                let isBorder = x == 2 || x == 12 || y == 2 || y == 12
                sim.set(isBorder ? .solid : .water, at: p(x, y))
            }
        }
        sim.set(.lava, at: p(7, 7))
        try sim.setThermalState(.lava(energyAboveHardening: lavaEnergy), at: p(7, 7))
        sim.audioPlayback = playback
        return sim
    }

    func testFreshLavaInAWaterPocketBoilsTenCellsThenHardens() throws {
        let playback = CountingPlayback()
        var sim = try waterPocket(ThermalCellState.freshLavaEnergy, playback: playback)
        var hardenedTick: Int?
        for tick in 1...40 {
            try sim.advance()
            let material = sim.material(at: p(7, 7))
            let thermal = try sim.thermalState(at: p(7, 7))
            if material == .solid {
                if hardenedTick == nil {
                    hardenedTick = tick
                    XCTAssertGreaterThan(thermal.temperatureCelsius, 500, "hot rock, tick \(tick)")
                    XCTAssertLessThanOrEqual(thermal.temperatureCelsius, 700, "tick \(tick)")
                }
            } else {
                XCTAssertEqual(material, .lava, "tick \(tick)")
            }
        }
        let contacts = lavaWaterContacts(playback)
        XCTAssertEqual(contacts.count, 10, "ticks \(contacts.map(\.tick))")
        XCTAssertTrue(contacts.allSatisfy { $0.intensity == 200 })
        XCTAssertEqual(hardenedTick, contacts.last.map { Int($0.tick) },
                       "the lava hardens on the tick of its last boil")
        XCTAssertEqual(sim.material(at: p(7, 7)), .solid)
    }

    func testPocketLavaLosesQuenchHeatOnEachBoilingTick() throws {
        let playback = CountingPlayback()
        var sim = try waterPocket(ThermalCellState.freshLavaEnergy, playback: playback)
        for tick in 1...9 {
            try sim.advance()
            XCTAssertEqual(lavaWaterContacts(playback).count, tick, "tick \(tick) is a boil tick")
            XCTAssertEqual(sim.material(at: p(7, 7)), .lava, "tick \(tick)")
            let thermal = try sim.thermalState(at: p(7, 7))
            // Conduction into the water still there: at most 256 e a turn, three turns in ten ticks.
            XCTAssertEqual(thermal.lavaEnergyAboveHardening,
                           ThermalCellState.freshLavaEnergy - ThermalCellState.waterBoilPrice * tick,
                           accuracy: 3 * 256, "tick \(tick) after boil \(tick)")
            XCTAssertEqual(thermal.burnElapsed, 0, "lava counts nothing")
        }
        try sim.advance()
        XCTAssertEqual(lavaWaterContacts(playback).count, 10, "the tenth boil")
        XCTAssertEqual(sim.material(at: p(7, 7)), .solid, "nine boils leave lava; the tenth hardens it")
    }

    func testSaveMidQuenchRestoresAndContinuesIdentically() throws {
        var control = try waterPocket(ThermalCellState.freshLavaEnergy, playback: CountingPlayback())
        for _ in 1...5 { try control.advance() }
        XCTAssertEqual(control.material(at: p(7, 7)), .lava)
        XCTAssertEqual(try control.thermalState(at: p(7, 7)).lavaEnergyAboveHardening,
                       ThermalCellState.freshLavaEnergy - ThermalCellState.waterBoilPrice * 5, accuracy: 3 * 256)

        let bytes = try control.encodedCaveRun(
            digest: control.snapshot.digest, characterPosition: p(0, 0), characterGrounded: false,
            characterVerticalVelocity: 0, characterVerticalRemainder: 0)
        var restored = Simulation(seed: 99)
        try restored.loadCaveRun(from: bytes, expectedDigest: control.snapshot.digest)
        XCTAssertEqual(restored.snapshot.digest, control.snapshot.digest)
        XCTAssertEqual(try restored.thermalState(at: p(7, 7)), try control.thermalState(at: p(7, 7)))

        for tick in 6...12 {
            try control.advance()
            try restored.advance()
            XCTAssertEqual(restored.snapshot.digest, control.snapshot.digest, "tick \(tick)")
            XCTAssertEqual(restored.material(at: p(7, 7)), control.material(at: p(7, 7)), "tick \(tick)")
            XCTAssertEqual(try restored.thermalState(at: p(7, 7)), try control.thermalState(at: p(7, 7)),
                           "tick \(tick)")
        }
        XCTAssertEqual(control.material(at: p(7, 7)), .solid, "the lava hardened on its tenth boil")
        XCTAssertEqual(restored.material(at: p(7, 7)), .solid)
    }

    func testLowEnergyLavaBoilsCeilEnergyOverPriceCells() throws {
        let table: [(energy: Int, boils: Int)] = [(4_500, 2), (4_000, 2), (3_010, 1), (1, 1)]
        for entry in table {
            let playback = CountingPlayback()
            var sim = try waterPocket(entry.energy, playback: playback)
            for _ in 1...10 { try sim.advance() }
            XCTAssertEqual(lavaWaterContacts(playback).count, entry.boils, "energy \(entry.energy)")
            XCTAssertEqual(sim.material(at: p(7, 7)), .solid, "energy \(entry.energy)")
        }
    }

    func testLavaAboutToHardenBoilsAndHardensOnTheSameTick() throws {
        for energy in [1, 1_000] {
            let playback = CountingPlayback()
            var sim = try waterPocket(energy, playback: playback)
            try sim.advance()
            XCTAssertEqual(sim.material(at: p(7, 7)), .solid, "energy \(energy)")
            XCTAssertGreaterThan(try sim.thermalState(at: p(7, 7)).temperature, 0, "hot rock, energy \(energy)")
            XCTAssertEqual(sim.material(at: p(7, 6)), .steam, "energy \(energy)")
            XCTAssertTrue(try sim.thermalState(at: p(7, 6)).isFreshlyBoiledSteam, "energy \(energy)")
            XCTAssertEqual(lavaWaterContacts(playback),
                           [Contact(tick: 1, position: p(7, 6), intensity: 200)], "energy \(energy)")
        }
    }

    func testLavaWithoutWaterNeverSpendsQuenchHeat() throws {
        var sim = Simulation(seed: 1)
        for y in 0...20 {
            for x in 0...20 {
                if x == 0 || x == 20 || y == 0 || y == 20 { sim.set(.solid, at: p(x, y)) }
            }
        }
        sim.set(.lava, at: p(10, 10))
        for _ in 1...400 { try sim.advance() }
        var lava: [(CellPosition, ThermalCellState)] = []
        for y in 1...19 {
            for x in 1...19 where sim.material(at: p(x, y)) == .lava {
                lava.append((p(x, y), try sim.thermalState(at: p(x, y))))
            }
        }
        XCTAssertEqual(lava.count, 1)
        // 100 exchange turns, each at least the lava's own loss of 1 e and at most that
        // plus 4 e at each of four faces: no boil of 3010 e is among them.
        let energy = try XCTUnwrap(lava.first?.1).lavaEnergyAboveHardening
        XCTAssertLessThanOrEqual(energy, ThermalCellState.freshLavaEnergy - 100)
        XCTAssertGreaterThanOrEqual(energy, ThermalCellState.freshLavaEnergy - 100 * 17)
        XCTAssertEqual(lava.first?.1.burnElapsed, 0)
    }

    // MARK: - Determinism

    func testPocketAgreesAcrossWorkerCountsEveryTick() throws {
        let schedules = try [1, 2, 4, 8].map { try SimulationSchedule.phased(workers: $0) }
        let playbacks = schedules.map { _ in CountingPlayback() }
        var sims = try schedules.indices.map {
            try waterPocket(ThermalCellState.freshLavaEnergy, playback: playbacks[$0], schedule: schedules[$0])
        }
        for tick in 1...12 {
            for index in sims.indices { try sims[index].advance() }
            for index in sims.indices.dropFirst() {
                XCTAssertEqual(sims[index].snapshot.digest, sims[0].snapshot.digest,
                               "\(schedules[index].phasedWorkerCount) workers at tick \(tick)")
            }
        }
        let expected = lavaWaterContacts(playbacks[0])
        XCTAssertFalse(expected.isEmpty)
        for index in sims.indices.dropFirst() {
            XCTAssertEqual(lavaWaterContacts(playbacks[index]), expected,
                           "\(schedules[index].phasedWorkerCount) workers")
        }
    }
}
