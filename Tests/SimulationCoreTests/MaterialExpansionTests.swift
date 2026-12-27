import XCTest
@testable import SimulationCore

final class MaterialExpansionTests: XCTestCase {
    private func p(_ x: Int, _ y: Int = 0) -> CellPosition { .init(x: x, y: y) }

    func testMaterialIdentifiers() {
        XCTAssertEqual(Material.lava.rawValue, 8)
        XCTAssertEqual(Material.acid.rawValue, 9)
        XCTAssertEqual(Material.blood.rawValue, 10)
        XCTAssertEqual(Material.slime.rawValue, 11)
        XCTAssertEqual(Material.ice.rawValue, 12)
        XCTAssertEqual(Material.gunpowder.rawValue, 13)
        XCTAssertEqual(Material.gold.rawValue, 14)
        XCTAssertEqual(Material.magicLiquid.rawValue, 15)
        XCTAssertEqual(Material.sanctuaryWall.rawValue, 16)
        XCTAssertEqual(Material.crystal.rawValue, 17)
        XCTAssertEqual(Material.topsoil.rawValue, 21)
        XCTAssertEqual(Material.sandstone.rawValue, 22)
        XCTAssertEqual(Material.denseRock.rawValue, 23)
        XCTAssertEqual(Material.volcanicRock.rawValue, 24)
        XCTAssertEqual(Material.permafrost.rawValue, 25)
        XCTAssertEqual(Material.coal.rawValue, 26)
        XCTAssertEqual(Material.wood.rawValue, 27)
        XCTAssertEqual(Material.metal.rawValue, 28)
        XCTAssertEqual(Material.glass.rawValue, 29)
        XCTAssertEqual(Material.allCases.count, 30)
    }

    func testLavaMovesAndCools() throws {
        var sim = Simulation(seed: 1)
        try sim.enqueue(.init(tick: 1, position: p(0, 5), material: .lava))
        try sim.advance()
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 4)), .lava)
        let thermal = try sim.snapshot.thermalState(at: p(0, 4))
        XCTAssertEqual(thermal.heat, 30000)
        XCTAssertEqual(thermal.burnElapsed, 1)
    }

    func testLavaNextToWaterBoilsItAndStaysLavaWithReducedHeat() throws {
        var sim = Simulation(seed: 2)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .lava))
        try sim.enqueue(.init(tick: 1, position: p(1, 0), material: .water))
        try sim.advance()
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .lava)
        XCTAssertEqual(try sim.snapshot.thermalState(at: p(0, 0)),
                       ThermalCellState(heat: 27000))
        XCTAssertEqual(try sim.snapshot.material(at: p(1, 0)), .steam)
    }

    func testLavaSolidifies() throws {
        var sim = Simulation(seed: 3)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .lava))
        for (x, y) in [(0,-1),(1,0),(-1,0),(0,1),(-1,-1),(1,-1),(-1,1),(1,1)] {
            try sim.enqueue(.init(tick: 1, position: p(x, y), material: .solid))
        }
        try sim.advance()
        try sim.setThermalState(ThermalCellState(heat: 1), at: p(0, 0))
        for _ in 0..<(LavaBehavior.coolingInterval - 1) { try sim.advance() }
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .lava)
        try sim.advance()
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .solid)
    }

    func testAcidMovesLikeWater() throws {
        var sim = Simulation(seed: 4)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .acid))
        try sim.enqueue(.init(tick: 1, position: p(0, -2), material: .solid))
        try sim.advance()
        XCTAssertEqual(try sim.snapshot.material(at: p(0, -1)), .acid)
    }

    func testBloodFlammableThreshold() {
        XCTAssertTrue(MaterialBehavior.forMaterial(.blood) is BloodBehavior)
        XCTAssertEqual(MaterialBehavior.forMaterial(.blood).ignitionThreshold, 60)
    }

    func testSlimePhaseCounter() throws {
        var sim = Simulation(seed: 5)
        try sim.enqueue(.init(tick: 1, position: p(0, 5), material: .slime))
        try sim.enqueue(.init(tick: 1, position: p(0, 4), material: .solid))
        try sim.advance()
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 5)), .slime)
        XCTAssertEqual(try sim.snapshot.thermalState(at: p(0, 5)).heat, 1)
    }

    func testIceMeltsNearFire() throws {
        var sim = Simulation(seed: 6)
        try sim.enqueue(.init(tick: 1, position: p(1, 0), material: .solid))
        try sim.advance()
        try sim.setThermalState(ThermalCellState(heat: 100), at: p(1, 0))
        try sim.enqueue(.init(tick: 2, position: p(0, 0), material: .ice))
        try sim.advance()
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .water)
    }

    func testAcidDissolvesSandRockSolids() throws {
        // Acid adjacent to sand with gate passing → both become empty
        let source = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 1, y: 0)
        let world: [CellPosition: Material] = [target: .sand]
        let acid = MaterialBehavior.forMaterial(.acid)
        let action = acid.resolve(source: source, current: .acid, destinations: [],
                                  direction: 1, maximumY: 10, canVisit: { _ in true },
                                  material: { world[$0] ?? .empty }, moved: .empty,
                                  secondary: [], thermal: { _ in .zero })
        XCTAssertEqual(action.writes.map(\.1), [.empty, .empty])
        XCTAssertEqual(action.moved, [source, target])

        // Acid adjacent to solid (rock) with gate passing → both become empty
        let world2: [CellPosition: Material] = [target: .solid]
        let action2 = acid.resolve(source: source, current: .acid, destinations: [],
                                   direction: 1, maximumY: 10, canVisit: { _ in true },
                                   material: { world2[$0] ?? .empty }, moved: .empty,
                                   secondary: [], thermal: { _ in .zero })
        XCTAssertEqual(action2.writes.map(\.1), [.empty, .empty])
        XCTAssertEqual(action2.moved, [source, target])
    }

    func testIceFreezesWater() throws {
        // Ice at heat 0 with direction gate passes freezes adjacent water
        let source = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 1, y: 0)
        let world: [CellPosition: Material] = [target: .water]
        let ice = MaterialBehavior.forMaterial(.ice)
        let action = ice.resolve(source: source, current: .ice, destinations: [],
                                 direction: 1, maximumY: 10, canVisit: { _ in true },
                                 material: { world[$0] ?? .empty }, moved: .empty,
                                 secondary: [], thermal: { _ in ThermalCellState(heat: 0) })
        XCTAssertEqual(action.writes.map(\.1), [.ice])
        XCTAssertEqual(action.moved, [target])
        // thermalWrites contains both source (ice thermal state preserved) and target (frozen water at zero)
        XCTAssertTrue(action.thermalWrites.contains { $0.0 == target && $0.1.heat == 0 })
    }

    func testIceFreezesWaterConservation() throws {
        // Ice → water conversion preserves cell count (water becomes ice, 1→1)
        let source = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 1, y: 0)
        let world: [CellPosition: Material] = [target: .water]
        let ice = MaterialBehavior.forMaterial(.ice)
        let action = ice.resolve(source: source, current: .ice, destinations: [],
                                 direction: 1, maximumY: 10, canVisit: { _ in true },
                                 material: { world[$0] ?? .empty }, moved: .empty,
                                 secondary: [], thermal: { _ in ThermalCellState(heat: 0) })
        // 1 water cell → 1 ice cell, conservation preserved
        XCTAssertEqual(action.writes.map(\.1), [.ice])
        XCTAssertEqual(action.writes.count, 1)
    }

    func testIceDoesNotFreezeWaterWithHeat() throws {
        // Ice with heat > 0 cannot freeze water
        let source = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 1, y: 0)
        let world: [CellPosition: Material] = [target: .water]
        let ice = MaterialBehavior.forMaterial(.ice)
        let action = ice.resolve(source: source, current: .ice, destinations: [],
                                 direction: 1, maximumY: 10, canVisit: { _ in true },
                                 material: { world[$0] ?? .empty }, moved: .empty,
                                 secondary: [], thermal: { _ in ThermalCellState(heat: 10) })
        // heat > 0 blocks freezing: no write at target
        XCTAssertFalse(action.writes.contains { $0.0 == target && $0.1 == .ice })
    }

    func testLavaWaterQuenchConservesCells() throws {
        var sim = Simulation(seed: 2)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .lava))
        try sim.enqueue(.init(tick: 1, position: p(1, 0), material: .water))
        try sim.advance()
        // lava + water -> lava + steam (2 cells -> 2 cells, conservation preserved)
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .lava)
        XCTAssertEqual(try sim.snapshot.material(at: p(1, 0)), .steam)
    }

    func testLavaWaterReactionDeterministicReplay() throws {
        func run() throws -> UInt64 {
            var sim = Simulation(seed: 2)
            try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .lava))
            try sim.enqueue(.init(tick: 1, position: p(1, 0), material: .water))
            try sim.advance()
            return sim.snapshot.digest
        }
        XCTAssertEqual(try run(), try run())
    }

    func testGunpowderExplodes() throws {
        var sim = Simulation(seed: 7)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .gunpowder))
        try sim.enqueue(.init(tick: 1, position: p(1, 0), material: .fire))
        try sim.advance()
        XCTAssertNotEqual(try sim.snapshot.material(at: p(0, 0)), .gunpowder)
    }

    func testFireIgnitesAGunpowderChain() throws {
        var sim = Simulation(seed: 7)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .fire))
        try sim.enqueue(.init(tick: 1, position: p(1, 0), material: .gunpowder))
        try sim.enqueue(.init(tick: 1, position: p(2, 0), material: .gunpowder))
        try sim.advance()
        XCTAssertEqual(try sim.snapshot.material(at: p(1, 0)), .empty, "Ignited gunpowder must be consumed")
        XCTAssertEqual(try sim.snapshot.material(at: p(2, 0)), .empty, "Chained gunpowder must be destroyed")
    }

    func testGoldDisplacesWater() throws {
        var sim = Simulation(seed: 8)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .water))
        try sim.enqueue(.init(tick: 1, position: p(0, 1), material: .gold))
        try sim.advance()
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .gold)
    }

    func testMagicLiquidTransforms() throws {
        var sim = Simulation(seed: 9)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .magicLiquid))
        try sim.enqueue(.init(tick: 1, position: p(1, 0), material: .solid))
        try sim.advance()
        XCTAssertEqual(try sim.snapshot.material(at: p(1, 0)), .sand)
    }

    func testDeterminism() throws {
        func run() throws -> UInt64 {
            var sim = Simulation(seed: 42)
            try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .lava))
            try sim.enqueue(.init(tick: 1, position: p(2, 0), material: .acid))
            try sim.enqueue(.init(tick: 1, position: p(4, 0), material: .blood))
            try sim.enqueue(.init(tick: 1, position: p(6, 0), material: .slime))
            try sim.enqueue(.init(tick: 1, position: p(8, 0), material: .ice))
            try sim.enqueue(.init(tick: 1, position: p(10, 0), material: .gunpowder))
            try sim.enqueue(.init(tick: 1, position: p(12, 0), material: .gold))
            try sim.enqueue(.init(tick: 1, position: p(14, 0), material: .magicLiquid))
            try sim.enqueue(.init(tick: 1, position: p(15, 0), material: .solid))
            for _ in 0..<5 { try sim.advance() }
            return sim.snapshot.digest
        }
        XCTAssertEqual(try run(), try run())
    }

    func testChunkBoundaryLiquid() throws {
        var sim = Simulation(seed: 10)
        try sim.enqueue(.init(tick: 1, position: p(63, 0), material: .blood))
        try sim.enqueue(.init(tick: 1, position: p(63, -1), material: .solid))
        try sim.enqueue(.init(tick: 1, position: p(64, -1), material: .solid))
        try sim.advance()
        let m63 = try sim.snapshot.material(at: p(63, 0))
        XCTAssertNotEqual(m63, .blood)
        let blood = sim.snapshot.fullChunks.reduce(0) { total, chunk in
            total + chunk.cells.filter { $0 == .blood }.count
        }
        XCTAssertEqual(blood, 1, "Blood moves off its cell, it is not destroyed")
    }

    func testSaveRoundTripNewMaterial() throws {
        var cells = [Material](repeating: .empty, count: 4096)
        cells[0] = .lava
        var thermals = [ThermalCellState](repeating: .zero, count: 4096)
        let lavaThermal = ThermalCellState(heat: 30000, burnElapsed: 3)
        thermals[0] = lavaThermal
        let sim = Simulation(seed: 42, tick: 0, randomState: 42,
                             worldRect: ChunkRegion(x: -8...7, y: -8...7),
                             chunks: [ChunkPosition(x: 0, y: 0): (cells: cells, thermalStates: thermals)],
                             commands: [:])
        let course = BeaconCourse(seed: 42)
        let character = FixtureCharacter()
        let warden = ChimeWarden(position: CellPosition(x: 0, y: -1))
        let run = BeaconRun(seed: 42, course: course, simulation: sim, character: character,
                            collected: [false, false], outcome: .playing, facing: 1,
                            pulseCooldown: 0, pulseFlash: [], pulseFlashRemaining: 0,
                            health: 3, damageCooldown: 0, lastDamageSource: nil,
                            ventCooling: 0, warden: warden)
        let codec = SaveCodec()
        let bytes = try codec.encode(run)
        let decoded = try codec.decode(bytes)
        XCTAssertEqual(decoded.simulation.snapshot.digest, run.simulation.snapshot.digest)
        XCTAssertEqual(try decoded.simulation.snapshot.material(at: p(0, 0)), .lava)
        XCTAssertEqual(try decoded.simulation.snapshot.thermalState(at: p(0, 0)), lavaThermal)
    }

    // MARK: - New Material-Terrain Tiers Tests

    func testNewMaterialIdentifiers() {
        XCTAssertEqual(Material.topsoil.rawValue, 21)
        XCTAssertEqual(Material.sandstone.rawValue, 22)
        XCTAssertEqual(Material.denseRock.rawValue, 23)
        XCTAssertEqual(Material.volcanicRock.rawValue, 24)
        XCTAssertEqual(Material.permafrost.rawValue, 25)
        XCTAssertEqual(Material.coal.rawValue, 26)
        XCTAssertEqual(Material.wood.rawValue, 27)
        XCTAssertEqual(Material.metal.rawValue, 28)
        XCTAssertEqual(Material.glass.rawValue, 29)
        XCTAssertEqual(Material.allCases.count, 30)
    }

    func testTopsoilFallsAndDisplacesWaterOil() throws {
        var sim = Simulation(seed: 100)
        // Topsoil above water, solid below water so water can't fall
        // Block side cells so displaced water goes UP to (0,0)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .topsoil))
        try sim.enqueue(.init(tick: 1, position: p(0, -1), material: .water))
        try sim.enqueue(.init(tick: 1, position: p(0, -2), material: .solid))
        try sim.enqueue(.init(tick: 1, position: p(-1, -1), material: .solid))
        try sim.enqueue(.init(tick: 1, position: p(1, -1), material: .solid))
        try sim.advance()
        // Topsoil should fall to (0,-1) and displace water UP to (0,0)
        XCTAssertEqual(try sim.snapshot.material(at: p(0, -1)), .topsoil)
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .water)
    }

    func testSandstoneStaticInert() throws {
        var sim = Simulation(seed: 101)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .sandstone))
        try sim.advance()
        // Sandstone is static - should not move
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .sandstone)
    }

    func testDenseRockStaticInert() throws {
        var sim = Simulation(seed: 102)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .denseRock))
        try sim.advance()
        // DenseRock is static - should not move
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .denseRock)
    }

    func testVolcanicRockStaticInert() throws {
        var sim = Simulation(seed: 103)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .volcanicRock))
        try sim.advance()
        // VolcanicRock is static - should not move
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .volcanicRock)
    }

    func testPermafrostMeltsNearHeat() throws {
        var sim = Simulation(seed: 104)
        // Permafrost with fire neighbor (heat > 30). Fire is diagonal so it doesn't
        // quench the resulting water to steam in the same tick (fire only quenches
        // cardinal water neighbors). Permafrost melts to water and stays water.
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .permafrost))
        try sim.enqueue(.init(tick: 1, position: p(1, 1), material: .fire))
        try sim.advance()
        // Permafrost should melt to water (fire is diagonal, not cardinal)
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .water)
    }

    func testPermafrostFallsWhenNoHeat() throws {
        var sim = Simulation(seed: 105)
        // Permafrost above water, solid below water so water can't fall
        // Block side cells so displaced water goes UP to (0,0)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .permafrost))
        try sim.enqueue(.init(tick: 1, position: p(0, -1), material: .water))
        try sim.enqueue(.init(tick: 1, position: p(0, -2), material: .solid))
        try sim.enqueue(.init(tick: 1, position: p(-1, -1), material: .solid))
        try sim.enqueue(.init(tick: 1, position: p(1, -1), material: .solid))
        try sim.advance()
        // Permafrost should fall to (0,-1) and displace water UP to (0,0)
        XCTAssertEqual(try sim.snapshot.material(at: p(0, -1)), .permafrost)
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .water)
    }

    func testCoalIgnitesAndBurnsOut() throws {
        var sim = Simulation(seed: 106)
        // Coal with heat >= 80 (ignition threshold), on solid so it doesn't fall
        // Block diagonals too so coal stays in place
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .coal))
        try sim.enqueue(.init(tick: 1, position: p(0, -1), material: .solid))
        try sim.enqueue(.init(tick: 1, position: p(-1, -1), material: .solid))
        try sim.enqueue(.init(tick: 1, position: p(1, -1), material: .solid))
        // First advance: places coal (with zero thermal state)
        try sim.advance()
        // Set thermal state after coal is placed
        try sim.setThermalState(ThermalCellState(heat: 80), at: p(0, 0))
        // Second advance: coal sees heat >= 80 and ignites
        try sim.advance()
        // Should be burning
        let thermal1 = try sim.snapshot.thermalState(at: p(0, 0))
        XCTAssertTrue(thermal1.isBurning)
        // Advance 80 ticks for burnout (already advanced 2 ticks)
        // burnElapsed starts at 0 on ignite, increments to 1 on first burn tick,
        // reaches 80 on 80th burn tick and burns out
        for _ in 0..<80 { try sim.advance() }
        // Should be empty after burnout
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .empty)
    }

    func testWoodIgnitesAndBurnsOut() throws {
        var sim = Simulation(seed: 107)
        // Wood with heat >= 120 (ignition threshold), on solid so it doesn't fall
        // Wood is static (doesn't fall), but block below anyway
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .wood))
        try sim.enqueue(.init(tick: 1, position: p(0, -1), material: .solid))
        // First advance: places wood (with zero thermal state)
        try sim.advance()
        // Set thermal state after wood is placed
        try sim.setThermalState(ThermalCellState(heat: 120), at: p(0, 0))
        // Second advance: wood sees heat >= 120 and ignites
        try sim.advance()
        // Should be burning
        let thermal1 = try sim.snapshot.thermalState(at: p(0, 0))
        XCTAssertTrue(thermal1.isBurning)
        // Advance 100 ticks for burnout (already advanced 2 ticks)
        // burnElapsed starts at 0 on ignite, increments to 1 on first burn tick,
        // reaches 100 on 100th burn tick and burns out
        for _ in 0..<100 { try sim.advance() }
        // Should be empty after burnout
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .empty)
    }

    /// Burning coal falling into water: coal survives, one water cell becomes steam, heat cleared.
    func testBurningCoalFallsIntoWaterQuenched() throws {
        var sim = Simulation(seed: 200)
        // Set up world directly with thermal state - coal at (0,1) with burning state,
        // water at (0,0) below, blocked on sides so coal falls straight down
        sim.set(.coal, at: p(0, 1), thermal: ThermalCellState(heat: 80, isBurning: true, burnElapsed: 5))
        sim.set(.water, at: p(0, 0))
        sim.set(.solid, at: p(-1, 0))
        sim.set(.solid, at: p(1, 0))
        sim.set(.solid, at: p(-1, 1))
        sim.set(.solid, at: p(1, 1))
        // First advance: coal tries to fall into water, quenches instead
        try sim.advance()
        // Water cell (0,0) should become steam
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .steam)
        // Coal should be at (0,1) extinguished (heat=0, not burning)
        let coalThermal = try sim.snapshot.thermalState(at: p(0, 1))
        XCTAssertEqual(coalThermal.heat, 0)
        XCTAssertFalse(coalThermal.isBurning)
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 1)), .coal)
        // Steam should have heat 200
        let steamThermal = try sim.snapshot.thermalState(at: p(0, 0))
        XCTAssertEqual(steamThermal.heat, 200)
    }

    /// Hot but unlit coal falling into water: coal survives, one water cell becomes steam, heat cleared.
    func testHotCoalFallsIntoWaterQuenched() throws {
        var sim = Simulation(seed: 201)
        // Set up world directly with thermal state
        sim.set(.coal, at: p(0, 1), thermal: ThermalCellState(heat: 50))
        sim.set(.water, at: p(0, 0))
        sim.set(.solid, at: p(-1, 0))
        sim.set(.solid, at: p(1, 0))
        sim.set(.solid, at: p(-1, 1))
        sim.set(.solid, at: p(1, 1))
        try sim.advance()
        // Water cell (0,0) should become steam
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .steam)
        // Coal should be at (0,1) with heat cleared
        let coalThermal = try sim.snapshot.thermalState(at: p(0, 1))
        XCTAssertEqual(coalThermal.heat, 0)
        XCTAssertFalse(coalThermal.isBurning)
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 1)), .coal)
        // Steam should have heat 200
        let steamThermal = try sim.snapshot.thermalState(at: p(0, 0))
        XCTAssertEqual(steamThermal.heat, 200)
    }

    /// Burning wood beside water (resolve path): wood extinguishes, water becomes steam.
    func testBurningWoodBesideWaterResolve() throws {
        var sim = Simulation(seed: 202)
        // Wood at (0, 0), water at (1, 0) - cardinal neighbor
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .wood))
        try sim.enqueue(.init(tick: 1, position: p(1, 0), material: .water))
        try sim.advance()
        // Set wood to burning
        try sim.setThermalState(ThermalCellState(heat: 120, isBurning: true, burnElapsed: 5), at: p(0, 0))
        try sim.advance()
        // Wood should be extinguished, water becomes steam
        XCTAssertEqual(try sim.snapshot.material(at: p(1, 0)), .steam)
        let woodThermal = try sim.snapshot.thermalState(at: p(0, 0))
        XCTAssertEqual(woodThermal.heat, 0)
        XCTAssertFalse(woodThermal.isBurning)
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .wood)
    }

    /// Burning wood beside water (receiveHeat path): wood extinguishes, water becomes steam.
    func testBurningWoodBesideWaterReceiveHeat() throws {
        var sim = Simulation(seed: 203)
        // Wood at (0, 0), water at (1, 0) - cardinal neighbor
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .wood))
        try sim.enqueue(.init(tick: 1, position: p(1, 0), material: .water))
        try sim.advance()
        // Use receiveHeat to apply heat adjacent to water
        let woodBehavior = MaterialBehavior.forMaterial(.wood)
        let action = woodBehavior.receiveHeat(at: p(0, 0), state: ThermalCellState(heat: 120, isBurning: true, burnElapsed: 5), amount: 0,
                                              canVisit: { _ in true },
                                              material: { pos in pos == p(1, 0) ? .water : .empty })
        // Apply the action
        for write in action.writes {
            try sim.enqueue(.init(tick: 2, position: write.0, material: write.1))
        }
        for thermalWrite in action.thermalWrites {
            try sim.setThermalState(thermalWrite.1, at: thermalWrite.0)
        }
        try sim.advance()
        // Water should become steam, wood extinguished
        XCTAssertEqual(try sim.snapshot.material(at: p(1, 0)), .steam)
        let woodThermal = try sim.snapshot.thermalState(at: p(0, 0))
        XCTAssertEqual(woodThermal.heat, 0)
        XCTAssertFalse(woodThermal.isBurning)
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .wood)
    }

    func testMetalAcidResistant() throws {
        // Metal has corrodibility = 0
        let source = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 1, y: 0)
        let world: [CellPosition: Material] = [target: .metal]
        let acid = MaterialBehavior.forMaterial(.acid)
        let action = acid.resolve(source: source, current: .acid, destinations: [],
                                  direction: 1, maximumY: 10, canVisit: { _ in true },
                                  material: { world[$0] ?? .empty }, moved: .empty,
                                  secondary: [], thermal: { _ in .zero })
        // Metal should not dissolve (corrodibility = 0)
        XCTAssertFalse(action.writes.contains { $0.0 == target && $0.1 == .empty })
    }

    func testGlassAcidResistant() throws {
        // Glass has corrodibility = 0
        let source = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 1, y: 0)
        let world: [CellPosition: Material] = [target: .glass]
        let acid = MaterialBehavior.forMaterial(.acid)
        let action = acid.resolve(source: source, current: .acid, destinations: [],
                                  direction: 1, maximumY: 10, canVisit: { _ in true },
                                  material: { world[$0] ?? .empty }, moved: .empty,
                                  secondary: [], thermal: { _ in .zero })
        // Glass should not dissolve (corrodibility = 0)
        XCTAssertFalse(action.writes.contains { $0.0 == target && $0.1 == .empty })
    }

    /// Dense rock does NOT melt beside the same heat source that melts permafrost.
    /// Permafrost melts at heat > 30; dense rock has no melt behavior.
    func testDenseRockDoesNotMeltNearHeat() throws {
        var sim = Simulation(seed: 200)
        // Dense rock with fire neighbor (heat > 30) — same setup as permafrost melt test
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .denseRock))
        try sim.enqueue(.init(tick: 1, position: p(1, 1), material: .fire))
        try sim.advance()
        // Dense rock should remain unchanged (no melt behavior)
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .denseRock)
    }

    /// Acid dissolves topsoil (corrodibility = 1).
    func testAcidDissolvesTopsoil() throws {
        let source = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 1, y: 0)
        let world: [CellPosition: Material] = [target: .topsoil]
        let acid = MaterialBehavior.forMaterial(.acid)
        let action = acid.resolve(source: source, current: .acid, destinations: [],
                                  direction: 1, maximumY: 10, canVisit: { _ in true },
                                  material: { world[$0] ?? .empty }, moved: .empty,
                                  secondary: [], thermal: { _ in .zero })
        // Topsoil should dissolve to empty
        XCTAssertTrue(action.writes.contains { $0.0 == target && $0.1 == .empty })
    }

    /// Acid dissolves sandstone (corrodibility = 1).
    func testAcidDissolvesSandstone() throws {
        let source = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 1, y: 0)
        let world: [CellPosition: Material] = [target: .sandstone]
        let acid = MaterialBehavior.forMaterial(.acid)
        let action = acid.resolve(source: source, current: .acid, destinations: [],
                                  direction: 1, maximumY: 10, canVisit: { _ in true },
                                  material: { world[$0] ?? .empty }, moved: .empty,
                                  secondary: [], thermal: { _ in .zero })
        // Sandstone should dissolve to empty
        XCTAssertTrue(action.writes.contains { $0.0 == target && $0.1 == .empty })
    }

    /// Acid dissolves dense rock (corrodibility = 1).
    func testAcidDissolvesDenseRock() throws {
        let source = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 1, y: 0)
        let world: [CellPosition: Material] = [target: .denseRock]
        let acid = MaterialBehavior.forMaterial(.acid)
        let action = acid.resolve(source: source, current: .acid, destinations: [],
                                  direction: 1, maximumY: 10, canVisit: { _ in true },
                                  material: { world[$0] ?? .empty }, moved: .empty,
                                  secondary: [], thermal: { _ in .zero })
        // Dense rock should dissolve to empty
        XCTAssertTrue(action.writes.contains { $0.0 == target && $0.1 == .empty })
    }

    /// Acid dissolves volcanic rock (corrodibility = 1).
    func testAcidDissolvesVolcanicRock() throws {
        let source = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 1, y: 0)
        let world: [CellPosition: Material] = [target: .volcanicRock]
        let acid = MaterialBehavior.forMaterial(.acid)
        let action = acid.resolve(source: source, current: .acid, destinations: [],
                                  direction: 1, maximumY: 10, canVisit: { _ in true },
                                  material: { world[$0] ?? .empty }, moved: .empty,
                                  secondary: [], thermal: { _ in .zero })
        // Volcanic rock should dissolve to empty
        XCTAssertTrue(action.writes.contains { $0.0 == target && $0.1 == .empty })
    }

    /// Acid dissolves permafrost (corrodibility = 1).
    func testAcidDissolvesPermafrost() throws {
        let source = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 1, y: 0)
        let world: [CellPosition: Material] = [target: .permafrost]
        let acid = MaterialBehavior.forMaterial(.acid)
        let action = acid.resolve(source: source, current: .acid, destinations: [],
                                  direction: 1, maximumY: 10, canVisit: { _ in true },
                                  material: { world[$0] ?? .empty }, moved: .empty,
                                  secondary: [], thermal: { _ in .zero })
        // Permafrost should dissolve to empty
        XCTAssertTrue(action.writes.contains { $0.0 == target && $0.1 == .empty })
    }

    /// Acid dissolves coal (corrodibility = 1).
    func testAcidDissolvesCoal() throws {
        let source = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 1, y: 0)
        let world: [CellPosition: Material] = [target: .coal]
        let acid = MaterialBehavior.forMaterial(.acid)
        let action = acid.resolve(source: source, current: .acid, destinations: [],
                                  direction: 1, maximumY: 10, canVisit: { _ in true },
                                  material: { world[$0] ?? .empty }, moved: .empty,
                                  secondary: [], thermal: { _ in .zero })
        // Coal should dissolve to empty
        XCTAssertTrue(action.writes.contains { $0.0 == target && $0.1 == .empty })
    }

    /// Acid dissolves wood (corrodibility = 1).
    func testAcidDissolvesWood() throws {
        let source = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 1, y: 0)
        let world: [CellPosition: Material] = [target: .wood]
        let acid = MaterialBehavior.forMaterial(.acid)
        let action = acid.resolve(source: source, current: .acid, destinations: [],
                                  direction: 1, maximumY: 10, canVisit: { _ in true },
                                  material: { world[$0] ?? .empty }, moved: .empty,
                                  secondary: [], thermal: { _ in .zero })
        // Wood should dissolve to empty
        XCTAssertTrue(action.writes.contains { $0.0 == target && $0.1 == .empty })
    }
}