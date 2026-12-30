import WorldTestSupport
import XCTest
@testable import SimulationCore

/// Remains materials (corpse, bone, ash): settling, burning, acid, explosions,
/// buoyancy, phased-schedule agreement, and save round trips.
final class CorpseBehaviorTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    private func place(_ simulation: inout Simulation, _ cells: [(Material, CellPosition)]) throws {
        for (material, position) in cells {
            try simulation.enqueue(SimulationCommand(tick: 1, position: position, material: material))
        }
    }

    private func floor(_ xs: ClosedRange<Int>, y: Int = 0) -> [(Material, CellPosition)] {
        xs.map { (Material.solid, CellPosition(x: $0, y: y)) }
    }

    private func positions(of material: Material, in snapshot: SimulationSnapshot,
                           xs: ClosedRange<Int>, ys: ClosedRange<Int>) throws -> [CellPosition] {
        var result: [CellPosition] = []
        for y in ys {
            for x in xs where try snapshot.material(at: CellPosition(x: x, y: y)) == material {
                result.append(CellPosition(x: x, y: y))
            }
        }
        return result
    }

    // MARK: - Settling

    func testCorpseAboveLedgeSettlesWithinBudget() throws {
        var simulation = Simulation(seed: 11)
        let block = (-1...1).flatMap { x in (20...21).map { (Material.corpse, CellPosition(x: x, y: $0)) } }
        try place(&simulation, floor(-8...8) + block)
        var previous: [CellPosition] = []
        var restingTick: Int?
        for tick in 1...30 {
            try simulation.advance()
            let corpse = try positions(of: .corpse, in: simulation.snapshot, xs: -8...8, ys: 1...22)
            XCTAssertEqual(corpse.count, block.count, "tick \(tick): corpse cells are conserved while falling")
            let supported = try corpse.allSatisfy {
                try simulation.snapshot.material(at: CellPosition(x: $0.x, y: $0.y - 1)) != .empty
            }
            if supported && corpse == previous {
                restingTick = tick
                break
            }
            previous = corpse
        }
        XCTAssertNotNil(restingTick, "corpse dropped 20 cells must rest on the ledge within 30 ticks")
        for _ in 0..<10 { try simulation.advance() }
        XCTAssertEqual(try positions(of: .corpse, in: simulation.snapshot, xs: -8...8, ys: 1...22), previous,
                       "a resting corpse pile stays put")
    }

    // MARK: - Burning

    func testCorpseIgnitesBesideFireAndLeavesAshAndFire() throws {
        var simulation = Simulation(seed: 12)
        try place(&simulation, floor(-4...4) + [(.corpse, p(0, 1)), (.fire, p(1, 1))])
        var sawBurning = false
        for tick in 1...90 {
            try simulation.advance()
            let snapshot = simulation.snapshot
            if try snapshot.material(at: p(0, 1)) == .corpse, try snapshot.thermalState(at: p(0, 1)).isBurning {
                sawBurning = true
            }
            if try snapshot.material(at: p(0, 1)) == .ash {
                XCTAssertTrue(sawBurning, "corpse burns before it turns to ash")
                XCTAssertEqual(try snapshot.material(at: p(0, 2)), .fire, "tick \(tick): burnout leaves fire above")
                XCTAssertEqual(try snapshot.thermalState(at: p(0, 1)), .zero, "ash is cold")
                return
            }
        }
        XCTFail("corpse beside fire did not burn to ash within 90 ticks")
    }

    func testCorpseIgnitesBesideLava() throws {
        var simulation = Simulation(seed: 13)
        try place(&simulation, floor(-4...4) + [
            (.solid, p(-1, 1)), (.corpse, p(0, 1)), (.lava, p(1, 1)), (.solid, p(2, 1))
        ])
        for _ in 1...90 {
            try simulation.advance()
            if try simulation.snapshot.material(at: p(0, 1)) == .ash { return }
        }
        XCTFail("corpse beside lava did not burn to ash within 90 ticks")
    }

    func testBoneAndAshDoNotBurn() throws {
        var simulation = Simulation(seed: 14)
        try place(&simulation, floor(-4...5) + [
            (.solid, p(-2, 1)), (.fire, p(-1, 1)), (.bone, p(0, 1)), (.lava, p(1, 1)), (.ash, p(2, 1)),
            (.solid, p(3, 1))
        ])
        for tick in 1...120 {
            try simulation.advance()
            let snapshot = simulation.snapshot
            XCTAssertEqual(try snapshot.material(at: p(0, 1)), .bone, "tick \(tick)")
            XCTAssertEqual(try snapshot.material(at: p(2, 1)), .ash, "tick \(tick)")
            XCTAssertFalse(try snapshot.thermalState(at: p(0, 1)).isBurning, "tick \(tick)")
            XCTAssertFalse(try snapshot.thermalState(at: p(2, 1)).isBurning, "tick \(tick)")
        }
    }

    // MARK: - Acid and explosions

    func testAcidDissolvesCorpse() throws {
        var simulation = Simulation(seed: 15)
        try place(&simulation, floor(-4...4) + [(.corpse, p(0, 1)), (.acid, p(0, 2))])
        for _ in 1...5 {
            try simulation.advance()
            if try simulation.snapshot.material(at: p(0, 1)) == .empty {
                XCTAssertEqual(try simulation.snapshot.material(at: p(0, 2)), .empty, "acid is consumed")
                return
            }
        }
        XCTFail("acid did not dissolve the corpse")
    }

    func testExplosionRemovesCorpse() throws {
        var simulation = Simulation(seed: 16)
        let corpse = [p(-1, 0), p(0, 0), p(1, 0), p(0, 1)]
        for position in corpse { simulation.set(.corpse, at: position) }
        simulation.set(.bone, at: p(-1, 1))
        simulation.set(.ash, at: p(1, 1))
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        _ = simulation.applyExplosion(
            input: ExplosionInput(center: p(0, 0), radius: 3, power: 200),
            tick: 1, explodedCells: &explodedCells, blastCellCount: &blastCellCount
        )
        for position in corpse {
            let material = simulation.material(at: position)
            XCTAssertTrue(material == .empty || material == .fire, "corpse at \(position) became \(material)")
        }
        XCTAssertEqual(simulation.material(at: p(-1, 1)), .empty, "bone is blasted to nothing")
        XCTAssertEqual(simulation.material(at: p(1, 1)), .empty, "ash is blasted to nothing")
    }

    // MARK: - Buoyancy

    func testAshFloatsOnWater() throws {
        var simulation = Simulation(seed: 17)
        var cells = floor(-3...3)
        for y in 1...4 { cells += [(.solid, p(-3, y)), (.solid, p(3, y))] }
        let water = (-2...2).flatMap { x in (1...2).map { (Material.water, CellPosition(x: x, y: $0)) } }
        cells += water + [(.ash, p(0, 8))]
        try place(&simulation, cells)
        for _ in 1...30 { try simulation.advance() }
        let snapshot = simulation.snapshot
        XCTAssertEqual(try positions(of: .ash, in: snapshot, xs: -2...2, ys: 1...8), [p(0, 3)],
                       "ash rests on the water surface")
        XCTAssertEqual(try positions(of: .water, in: snapshot, xs: -2...2, ys: 1...8).count, water.count)
    }

    // MARK: - Determinism

    func testPhasedScheduleAgreesOnCorpseBurn() throws {
        let edge = Simulation.chunkWidth
        var cells = floor((edge - 8)...(edge + 8))
        cells += (edge - 2...edge + 2).map { (Material.corpse, CellPosition(x: $0, y: 6)) }
        cells += [(.bone, p(edge - 3, 7)), (.fire, p(edge + 3, 1)), (.fire, p(edge - 3, 1))]
        var simulations = try [1, 2, 4].map { Simulation(seed: 18, schedule: try .phased(workers: $0)) }
        for index in simulations.indices { try place(&simulations[index], cells) }
        var sawAsh = false
        for tick in 1...120 {
            for index in simulations.indices { try simulations[index].advance() }
            let digests = simulations.map(\.snapshot.digest)
            XCTAssertEqual(Set(digests).count, 1, "tick \(tick): workers 1/2/4 disagree")
            if try !positions(of: .ash, in: simulations[0].snapshot, xs: (edge - 8)...(edge + 8), ys: 1...8).isEmpty {
                sawAsh = true
            }
        }
        XCTAssertTrue(sawAsh, "the scene must actually burn corpse to ash")
    }

    // MARK: - Persistence

    func testWorldWithEveryMaterialRoundTrips() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        for (index, material) in Material.allCases.enumerated() {
            try run.paint(material, at: p(20 + 3 * index, 30))
        }
        let codes = run.simulation.pendingCommands.map(\.material)
        XCTAssertTrue(codes.contains(.corpse) && codes.contains(.bone) && codes.contains(.ash))

        var fromCommands = try savedAndRestored(run)
        XCTAssertEqual(fromCommands.simulation.pendingCommands, run.simulation.pendingCommands)
        try run.advance(horizontal: 0, jump: false)
        try fromCommands.advance(horizontal: 0, jump: false)
        XCTAssertEqual(fromCommands.simulation.snapshot.digest, run.simulation.snapshot.digest)

        let fromCells = try savedAndRestored(run)
        XCTAssertEqual(fromCells.simulation.snapshot.digest, run.simulation.snapshot.digest)
        XCTAssertEqual(fromCells.simulation.snapshot.fullChunks, run.simulation.snapshot.fullChunks)
        let present = Set(fromCells.simulation.snapshot.fullChunks.flatMap(\.cells))
        XCTAssertTrue(present.isSuperset(of: [.corpse, .bone, .ash]), "remains materials survive a save")
    }

    /// `run` saved to bytes and restored as a new run, as the game resumes one.
    private func savedAndRestored(_ run: CaveRun) throws -> CaveRun {
        let runtimes = run.wands.indices.map { _ in
            WandController.WandRuntimeState(
                manaCurrent: 100, cooldowns: Array(repeating: 0, count: 3),
                castState: .idle, nextSlotIndex: 0, rngState: 42,
                modifierQueue: [], pendingAimOffsets: []
            )
        }
        let codec = SaveCodec()
        let state = try XCTUnwrap(run.makeSaveState(wandRuntime: runtimes))
        return try CaveRun.restore(from: codec.decodeRun(codec.encodeRun(state)))
    }
}
