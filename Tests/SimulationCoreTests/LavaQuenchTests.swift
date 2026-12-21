import XCTest
@testable import SimulationCore

/// Lava spends heat boiling water: each quench turn boils one cardinal water cell and
/// costs `LavaBehavior.quenchHeatCost`; lava at or below that cost hardens on its quench.
final class LavaQuenchTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    private let origin = CellPosition(x: 0, y: 0)

    // MARK: - Direct resolve

    private func resolve(world: [CellPosition: Material], fill: Material = .empty,
                         heat: UInt16, burnElapsed: UInt16 = 0) -> MaterialAction {
        let state = ThermalCellState(heat: heat, burnElapsed: burnElapsed)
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

    func testFreshLavaBoilsTenWaterCellsBeforeHardening() {
        var state = ThermalCellState(heat: LavaBehavior.initialHeat)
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
            state = next.1
        }
        XCTAssertEqual(steamCount, 10)
        XCTAssertEqual(turns, 10)
    }

    func testBoilCountIsCeilingOfHeatOverCost() {
        let table: [(heat: UInt16, boils: Int)] = [
            (30000, 10), (6000, 2), (4500, 2), (3001, 2), (3000, 1), (2999, 1), (1, 1), (0, 1),
        ]
        XCTAssertEqual(LavaBehavior.quenchHeatCost, 3000)
        let behavior = MaterialBehavior.forMaterial(.lava)
        let origin = origin
        for entry in table {
            for burnElapsed: UInt16 in [0, 3] {
                var state = ThermalCellState(heat: entry.heat, burnElapsed: burnElapsed)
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
                    if let next = action.thermalWrites.first(where: { $0.0 == origin }) { state = next.1 }
                }
                XCTAssertTrue(hardened, "heat \(entry.heat) burnElapsed \(burnElapsed) hardens")
                XCTAssertEqual(boils, entry.boils, "heat \(entry.heat) burnElapsed \(burnElapsed)")
            }
        }
    }

    func testQuenchTurnCostsHeatAndSkipsCooling() {
        let action = resolve(world: [p(0, -1): .water], heat: 30000, burnElapsed: 2)
        XCTAssertEqual(action.writes.map(\.0), [p(0, -1)])
        XCTAssertEqual(action.writes.map(\.1), [.steam])
        XCTAssertEqual(action.moved, [p(0, -1)])
        XCTAssertEqual(action.thermalWrites.count, 2)
        XCTAssertTrue(action.thermalWrites.contains {
            $0.0 == p(0, -1) && $0.1 == ThermalCellState(heat: LavaBehavior.quenchSteamHeat)
        })
        XCTAssertTrue(action.thermalWrites.contains {
            $0.0 == origin && $0.1 == ThermalCellState(heat: 27000, burnElapsed: 2)
        })
        XCTAssertTrue(action.thermalTransfers.isEmpty)
    }

    func testLastQuenchHardensWithZeroThermal() {
        let action = resolve(world: [p(0, -1): .water], heat: 3000, burnElapsed: 1)
        XCTAssertEqual(action.writes.map(\.0), [origin, p(0, -1)])
        XCTAssertEqual(action.writes.map(\.1), [.solid, .steam])
        XCTAssertEqual(action.moved, [origin, p(0, -1)])
        XCTAssertTrue(action.thermalWrites.contains {
            $0.0 == p(0, -1) && $0.1 == ThermalCellState(heat: LavaBehavior.quenchSteamHeat)
        })
        XCTAssertTrue(action.thermalWrites.contains { $0.0 == origin && $0.1 == .zero })
    }

    func testQuenchOrderPrefersDownLeftRightUp() {
        let world: [CellPosition: Material] = [p(1, 0): .water, p(0, 1): .water]
        let action = resolve(world: world, fill: .solid, heat: 30000)
        XCTAssertEqual(steamWrites(action), [p(1, 0)])
    }

    func testOnlyTheFirstOfFourWaterNeighboursBoilsPerTurnInNeighbourOrder() {
        var world: [CellPosition: Material] = [
            p(0, -1): .water, p(-1, 0): .water, p(1, 0): .water, p(0, 1): .water,
        ]
        var boiled: [CellPosition] = []
        for _ in 0..<4 {
            let action = resolve(world: world, heat: 30000)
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
        let action = resolve(world: diagonals, fill: .solid, heat: 30000)
        XCTAssertTrue(steamWrites(action).isEmpty)
        XCTAssertFalse(hardens(action))
        XCTAssertTrue(action.thermalWrites.contains {
            $0.0 == origin && $0.1 == ThermalCellState(heat: 30000, burnElapsed: 1)
        }, "diagonal water leaves the heat alone")
    }

    func testSteamIceAndSolidNeighboursDoNotQuench() {
        for neighbour in [Material.ice, .steam, .solid] {
            let action = resolve(world: [:], fill: neighbour, heat: 30000)
            XCTAssertTrue(steamWrites(action).isEmpty, "\(neighbour) is not boiled")
            XCTAssertFalse(hardens(action), "\(neighbour) does not harden the lava")
            XCTAssertTrue(action.thermalWrites.contains {
                $0.0 == origin && $0.1 == ThermalCellState(heat: 30000, burnElapsed: 1)
            }, "\(neighbour) leaves the heat alone and cools by the usual rule")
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
    /// y 3...11 with one lava cell of the given heat at (7, 7). No empty or flammable
    /// cell: only quenches act on the lava.
    private func waterPocket(_ lavaHeat: UInt16, playback: CountingPlayback,
                             schedule: SimulationSchedule = .singleWorker) throws -> Simulation {
        var sim = Simulation(seed: 1, schedule: schedule)
        for y in 2...12 {
            for x in 2...12 {
                let isBorder = x == 2 || x == 12 || y == 2 || y == 12
                sim.set(isBorder ? .solid : .water, at: p(x, y))
            }
        }
        sim.set(.lava, at: p(7, 7))
        try sim.setThermalState(ThermalCellState(heat: lavaHeat), at: p(7, 7))
        sim.audioPlayback = playback
        return sim
    }

    func testFreshLavaInAWaterPocketBoilsTenCellsThenHardens() throws {
        let playback = CountingPlayback()
        var sim = try waterPocket(LavaBehavior.initialHeat, playback: playback)
        var hardenedTick: Int?
        for tick in 1...40 {
            try sim.advance()
            let material = sim.material(at: p(7, 7))
            let thermal = try sim.thermalState(at: p(7, 7))
            if material == .solid {
                if hardenedTick == nil {
                    hardenedTick = tick
                    XCTAssertEqual(thermal, .zero, "tick \(tick)")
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
        var sim = try waterPocket(LavaBehavior.initialHeat, playback: playback)
        for tick in 1...9 {
            try sim.advance()
            XCTAssertEqual(lavaWaterContacts(playback).count, tick, "tick \(tick) is a boil tick")
            XCTAssertEqual(sim.material(at: p(7, 7)), .lava, "tick \(tick)")
            let thermal = try sim.thermalState(at: p(7, 7))
            XCTAssertEqual(thermal.heat, LavaBehavior.initialHeat - LavaBehavior.quenchHeatCost * UInt16(tick),
                           "tick \(tick) after boil \(tick)")
            XCTAssertEqual(thermal.burnElapsed, 0, "a quench turn does not cool")
        }
        try sim.advance()
        XCTAssertEqual(lavaWaterContacts(playback).count, 10, "the tenth boil")
        XCTAssertEqual(sim.material(at: p(7, 7)), .solid, "nine boils leave lava; the tenth hardens it")
    }

    func testSaveMidQuenchRestoresAndContinuesIdentically() throws {
        var control = try waterPocket(LavaBehavior.initialHeat, playback: CountingPlayback())
        for _ in 1...5 { try control.advance() }
        XCTAssertEqual(control.material(at: p(7, 7)), .lava)
        XCTAssertEqual(try control.thermalState(at: p(7, 7)).heat,
                       LavaBehavior.initialHeat - LavaBehavior.quenchHeatCost * 5)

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

    func testLowHeatLavaBoilsCeilHeatOverCostCells() throws {
        let table: [(heat: UInt16, boils: Int)] = [(4500, 2), (3001, 2), (3000, 1), (1, 1), (0, 1)]
        for entry in table {
            let playback = CountingPlayback()
            var sim = try waterPocket(entry.heat, playback: playback)
            for _ in 1...10 { try sim.advance() }
            XCTAssertEqual(lavaWaterContacts(playback).count, entry.boils, "heat \(entry.heat)")
            XCTAssertEqual(sim.material(at: p(7, 7)), .solid, "heat \(entry.heat)")
        }
    }

    func testHeatOneAndHeatZeroLavaHardenAndBoilOnTheSameTick() throws {
        for heat: UInt16 in [1, 0] {
            let playback = CountingPlayback()
            var sim = try waterPocket(heat, playback: playback)
            try sim.advance()
            XCTAssertEqual(sim.material(at: p(7, 7)), .solid, "heat \(heat)")
            XCTAssertEqual(try sim.thermalState(at: p(7, 7)), .zero, "heat \(heat)")
            XCTAssertEqual(sim.material(at: p(7, 6)), .steam, "heat \(heat)")
            XCTAssertEqual(try sim.thermalState(at: p(7, 6)).heat, LavaBehavior.quenchSteamHeat, "heat \(heat)")
            XCTAssertEqual(lavaWaterContacts(playback),
                           [Contact(tick: 1, position: p(7, 6), intensity: 200)], "heat \(heat)")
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
        // 400 processed turns at one point per coolingInterval (4) turns: 100 points.
        XCTAssertEqual(lava.first?.1.heat, LavaBehavior.initialHeat - 100)
        XCTAssertEqual(lava.first?.1.burnElapsed, 0)
    }

    // MARK: - Determinism

    func testPocketAgreesAcrossWorkerCountsEveryTick() throws {
        let schedules = try [1, 2, 4, 8].map { try SimulationSchedule.phased(workers: $0) }
        let playbacks = schedules.map { _ in CountingPlayback() }
        var sims = try schedules.indices.map {
            try waterPocket(LavaBehavior.initialHeat, playback: playbacks[$0], schedule: schedules[$0])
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
