import XCTest
@testable import SimulationCore

/// Material throws in the real `Simulation`: which cells leave the grid, how
/// they fly, and that every one of them comes back.
final class MaterialThrowTests: XCTestCase {
    // MARK: - World building

    private func p(_ x: Int, _ y: Int) -> CellPosition { CellPosition(x: x, y: y) }

    private func cells(x: ClosedRange<Int>, y: ClosedRange<Int>) -> [CellPosition] {
        y.flatMap { y in x.map { p($0, y) } }
    }

    private func rect(x: ClosedRange<Int>, y: ClosedRange<Int>) -> CellRect {
        CellRect(minX: x.lowerBound, minY: y.lowerBound, maxX: x.upperBound, maxY: y.upperBound)
    }

    private func fill(_ sim: inout Simulation, _ material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>) {
        for cell in cells(x: x, y: y) {
            sim.set(material, at: cell)
        }
    }

    /// `material` in the rows `y` between walls, below open air up to `top`.
    private func addTank(to sim: inout Simulation, of material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>,
                         top: Int) {
        let interiorY = y.lowerBound...top
        for cell in cells(x: x.lowerBound - 1...x.upperBound + 1, y: y.lowerBound - 1...top + 1)
        where !(x.contains(cell.x) && interiorY.contains(cell.y)) {
            sim.set(.sanctuaryWall, at: cell)
        }
        fill(&sim, material, x: x, y: y)
    }

    private func tank(of material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>, top: Int = 40) -> Simulation {
        var sim = Simulation(seed: 1)
        addTank(to: &sim, of: material, x: x, y: y, top: top)
        return sim
    }

    private func thrownMatter(of material: Material) -> ThrownMatter { material == .sand ? .sand : .liquid }

    // MARK: - Checks

    private func gridCells(of material: Material, in sim: Simulation) -> [CellPosition] {
        sim.snapshot.fullChunks.flatMap { chunk in
            chunk.cells.enumerated().compactMap { index, value in
                value == material
                    ? p(chunk.position.x * 64 + index % 64, chunk.position.y * 64 + index / 64) : nil
            }
        }
    }

    /// Cells of `material` in the grid plus particles carrying it.
    private func amount(of material: Material, in sim: Simulation) -> Int {
        gridCells(of: material, in: sim).count + sim.debrisState.particles.count { $0.material == material }
    }

    /// Advances until no debris is left; after every tick the amount of
    /// `material` must be `expected`.
    private func advanceUntilLanded(_ sim: inout Simulation, conserving material: Material, amount expected: Int,
                                    line: UInt = #line) throws {
        for tick in 1...300 where !(tick > 1 && sim.debrisState.particles.isEmpty) {
            try sim.advance()
            XCTAssertEqual(amount(of: material, in: sim), expected, "\(material) amount, tick \(tick)", line: line)
        }
        XCTAssertEqual(sim.debrisState.particles, [], "\(material) has landed", line: line)
    }

    /// Velocity and cell a particle left with, one tick after its throw.
    private func launch(of particle: DebrisParticle) -> (velocity: FixedPoint, cell: CellPosition) {
        let velocity = FixedPoint(x: particle.velocity.x, y: particle.velocity.y + Int32(debrisGravityFactor))
        let start = FixedPoint(x: particle.position.x - velocity.x, y: particle.position.y - velocity.y)
        return (velocity, start.cell())
    }

    /// Columns the particles started in, one tick after their throw.
    private func launchColumns(in sim: Simulation) -> [Int] {
        sim.debrisState.particles.map { launch(of: $0).cell.x }
    }

    // MARK: - Conservation

    func testMatterConservedEveryTick() throws {
        for material in [Material.water, .oil, .sand] {
            var sim = tank(of: material, x: -8...8, y: 0...7)
            let expected = amount(of: material, in: sim)
            for (columns, impulseX) in [(-3...0, Int32(-128)), (1...3, 128)] {
                sim.queueMaterialThrow(MaterialThrow(cells: rect(x: columns, y: 5...8),
                                                     impulse: FixedPoint(x: impulseX, y: 900), cellLimit: 16,
                                                     matter: thrownMatter(of: material)))
            }
            try advanceUntilLanded(&sim, conserving: material, amount: expected)
            XCTAssertEqual(sim.debrisState, DebrisState(nextId: 8), "one \(material) cell per column was thrown")
            XCTAssertEqual(gridCells(of: material, in: sim).count, expected)
        }
    }

    func testMatterConservedAtThrowLimit() throws {
        var sim = tank(of: .water, x: -50...50, y: 0...3)
        let expected = amount(of: .water, in: sim)
        func queueThrow(_ columns: ClosedRange<Int>, impulseX: Int32) {
            sim.queueMaterialThrow(MaterialThrow(cells: rect(x: columns, y: 1...5),
                                                 impulse: FixedPoint(x: impulseX, y: 512), cellLimit: 40,
                                                 matter: .liquid))
        }
        queueThrow(-50...(-1), impulseX: -64)
        queueThrow(0...50, impulseX: 64)
        try sim.advance()
        XCTAssertEqual(sim.debrisState.particles.count, maxLiveThrownDebris)
        XCTAssertEqual(launchColumns(in: sim), Array(-50 ... -11) + Array(0...23),
                       "the first throw stops at its own limit, the second at the limit of live thrown debris")
        XCTAssertEqual(amount(of: .water, in: sim), expected)

        queueThrow(-20...20, impulseX: 64)
        try sim.advance()
        XCTAssertEqual(sim.debrisState.nextId, UInt64(maxLiveThrownDebris) + 1, "no room: every cell stays")
        XCTAssertEqual(sim.debrisState.queuedThrows, [], "a throw without room is over, not postponed")
        try advanceUntilLanded(&sim, conserving: .water, amount: expected)
    }

    // MARK: - Which cells are thrown

    func testThrownCellsLeaveWithImpulseAndJitter() throws {
        for impulseX in [Int32(200), -200, 0] {
            var sim = tank(of: .water, x: 0...20, y: 0...3)
            sim.queueMaterialThrow(MaterialThrow(cells: rect(x: 5...15, y: 0...10),
                                                 impulse: FixedPoint(x: impulseX, y: 700), cellLimit: 5,
                                                 matter: .liquid))
            try sim.advance()
            let particles = sim.debrisState.particles
            XCTAssertEqual(particles.map(\.id), [1, 2, 3, 4, 5])
            XCTAssertTrue(particles.allSatisfy { $0.origin == .thrown && $0.material == .water })
            let launches = particles.map { launch(of: $0) }
            XCTAssertEqual(launches.map(\.cell), (5...9).map { p($0, 4) }, "from the cell above the surface")
            for (velocity, _) in launches {
                XCTAssertEqual(velocity.x.signum(), impulseX.signum(), "the jitter points outward")
                XCTAssertTrue((abs(impulseX)...abs(impulseX) + 95).contains(abs(velocity.x)), "\(velocity.x)")
                XCTAssertTrue((700...827).contains(velocity.y), "\(velocity.y)")
            }
            XCTAssertGreaterThan(Set(launches.map(\.velocity.y)).count, 1, "the cells do not fly in step")
        }
    }

    func testHotCellsStay() throws {
        let hotStates: [(material: Material, state: ThermalCellState)] = [
            (.water, ThermalCellState(temperature: 800)),
            (.water, ThermalCellState(temperature: -470)),
            (.oil, ThermalCellState(temperature: 800)),
            (.oil, ThermalCellState(ignitionUnits: 85, isBurning: true)),
        ]
        for (material, state) in hotStates {
            var sim = tank(of: material, x: 0...2, y: 0...3)
            try sim.setThermalState(state, at: p(1, 3))
            sim.queueMaterialThrow(MaterialThrow(cells: rect(x: 0...2, y: 3...3), impulse: FixedPoint(x: 0, y: 512),
                                                 cellLimit: 8, matter: .liquid))
            try sim.advance()
            XCTAssertEqual(launchColumns(in: sim), [0, 2], "\(material) \(state)")
            XCTAssertEqual(sim.debrisState.nextId, 3, "\(material) \(state)")
        }
    }

    /// Up to 20 °C off its start state a cell can be thrown; it lands in the start state.
    func testWarmCellsAreThrownAndLandInTheirStartState() throws {
        for material in [Material.sand, .water, .oil] {
            for state in [ThermalCellState(temperature: 300), ThermalCellState(temperature: -300),
                          ThermalCellState(temperature: 160, latentHeat: material == .oil ? 0 : 1)] {
                var sim = tank(of: material, x: 0...2, y: 0...3)
                sim.exchangesWithAmbient = false
                try sim.setThermalState(state, at: p(1, 3))
                sim.queueMaterialThrow(MaterialThrow(cells: rect(x: 0...2, y: 3...3),
                                                     impulse: FixedPoint(x: 0, y: 512), cellLimit: 8,
                                                     matter: thrownMatter(of: material)))
                try sim.advance()
                XCTAssertEqual(launchColumns(in: sim), [0, 1, 2], "\(material) \(state)")
                for _ in 0..<200 where !sim.debrisState.particles.isEmpty { try sim.advance() }
                XCTAssertTrue(sim.debrisState.particles.isEmpty, "\(material) \(state)")
                let warmth = gridCells(of: material, in: sim).reduce(0) { $0 + abs(Int(sim.thermalUnchecked(at: $1).temperature)) }
                XCTAssertLessThan(warmth, 30, "\(material) \(state): only what the cell gave its neighbours is left")
            }
        }
    }

    func testBurnAgesDoNotHoldACell() throws {
        for state in [ThermalCellState(burnElapsed: 1), ThermalCellState(fireElapsed: 1)] {
            var sim = tank(of: .oil, x: 0...2, y: 0...3)
            try sim.setThermalState(state, at: p(1, 3))
            sim.queueMaterialThrow(MaterialThrow(cells: rect(x: 0...2, y: 3...3), impulse: FixedPoint(x: 0, y: 512),
                                                 cellLimit: 8, matter: .liquid))
            try sim.advance()
            XCTAssertEqual(launchColumns(in: sim), [0, 1, 2], "\(state)")
        }
    }

    func testCoveredCellsStay() throws {
        for (material, cover) in [(Material.sand, Material.water), (.water, .solid), (.oil, .solid)] {
            for isCovered in [true, false] {
                var sim = tank(of: material, x: 0...6, y: 0...1)
                if isCovered { fill(&sim, cover, x: 0...6, y: 2...2) }
                sim.queueMaterialThrow(MaterialThrow(cells: rect(x: 0...6, y: 0...1),
                                                     impulse: FixedPoint(x: 64, y: 512), cellLimit: 16,
                                                     matter: thrownMatter(of: material)))
                try sim.advance()
                XCTAssertEqual(sim.debrisState.nextId, isCovered ? 1 : 8,
                               "\(material) \(isCovered ? "under \(cover)" : "in the open")")
            }
        }
    }

    func testThrowTakesOnlyItsMatter() throws {
        for (material, matter) in [(Material.sand, ThrownMatter.liquid), (.water, .sand), (.lava, .liquid),
                                   (.acid, .liquid), (.gold, .sand)] {
            var sim = tank(of: material, x: 0...6, y: 0...1)
            sim.queueMaterialThrow(MaterialThrow(cells: rect(x: 0...6, y: 0...1), impulse: FixedPoint(x: 64, y: 512),
                                                 cellLimit: 16, matter: matter))
            try sim.advance()
            XCTAssertEqual(sim.debrisState, DebrisState(), "\(material) is not \(matter)")
        }
    }

    // MARK: - Beside commands and explosions

    func testFullSplashDoesNotReduceExplosionDebris() throws {
        func blastAndPool(_ debris: DebrisState = DebrisState()) -> Simulation {
            var sim = Simulation(seed: 1)
            addTank(to: &sim, of: .gold, x: 100...130, y: 0...20, top: 40)
            addTank(to: &sim, of: .water, x: 200...270, y: 0...3, top: 20)
            sim.restoreDebris(debris)
            sim.pendingExplosions.append(ExplosionInput(center: p(115, 18), radius: 6, power: 300))
            return sim
        }
        /// What an explosion particle carries, without its id.
        struct Flight: Equatable {
            let material: Material
            let position: FixedPoint
            let velocity: FixedPoint
            let lifetimeTicks: UInt16
        }
        func explosionFlights(in sim: Simulation) -> [Flight] {
            sim.debrisState.particles.filter { $0.origin == .explosion }.map {
                Flight(material: $0.material, position: $0.position, velocity: $0.velocity,
                       lifetimeTicks: $0.lifetimeTicks)
            }
        }

        var calm = blastAndPool()
        var splashing = blastAndPool()
        splashing.queueMaterialThrow(MaterialThrow(cells: rect(x: 200...263, y: 0...5),
                                                   impulse: FixedPoint(x: 64, y: 512),
                                                   cellLimit: maxLiveThrownDebris, matter: .liquid))
        try calm.advance()
        try splashing.advance()
        XCTAssertEqual(splashing.debrisState.particles.count { $0.origin == .thrown }, maxLiveThrownDebris)
        XCTAssertFalse(explosionFlights(in: calm).isEmpty)
        XCTAssertEqual(explosionFlights(in: splashing), explosionFlights(in: calm))
        XCTAssertEqual(splashing.debrisState.nextId, calm.debrisState.nextId + UInt64(maxLiveThrownDebris))

        // One explosion particle below its limit, with the thrown limit full:
        // the blast still gets exactly its last one.
        let waiting = (1..<UInt64(maxLiveDebris)).map {
            DebrisParticle(id: $0, material: .solid, position: .fromCells(x: 235, y: 1),
                           velocity: FixedPoint(x: 0, y: 0), gravityFactor: debrisGravityFactor, lifetimeTicks: 0)
        }
        let thrown = (0..<maxLiveThrownDebris).map {
            DebrisParticle(id: UInt64(maxLiveDebris + $0), material: .water, position: .fromCells(x: 235, y: 10),
                           velocity: FixedPoint(x: 0, y: 512), gravityFactor: debrisGravityFactor,
                           lifetimeTicks: debrisLifetimeTicks, origin: .thrown)
        }
        var full = blastAndPool(DebrisState(particles: waiting + thrown, nextId: UInt64(maxLiveDebrisOfAllOrigins)))
        try full.advance()
        XCTAssertEqual(full.debrisState.nextId, UInt64(maxLiveDebrisOfAllOrigins) + 1)
    }

    func testFullCommandBudgetAppliesInThrowTick() throws {
        var sim = tank(of: .water, x: 0...69, y: 0...3)
        try sim.advance()
        XCTAssertEqual(sim.currentTick, 1, "the first tick has no command budget")
        let spellCells = (0..<Simulation.maxSpellCommandsPerTick).map { p(100 + $0, 50) }
        let paintCells = (0..<10).map { p(100 + $0, 60) }
        for cell in paintCells {
            try sim.enqueue(SimulationCommand(tick: 2, position: cell, material: .solid))
        }
        for cell in spellCells {
            try sim.enqueue(SimulationCommand(tick: 2, position: cell, material: .solid, isSpellCommand: true))
        }
        sim.queueMaterialThrow(MaterialThrow(cells: rect(x: 0...63, y: 0...5), impulse: FixedPoint(x: 64, y: 512),
                                             cellLimit: maxLiveThrownDebris, matter: .liquid))
        try sim.advance()
        XCTAssertEqual(gridCells(of: .solid, in: sim).count, spellCells.count, "every spell cell, no paint")
        XCTAssertTrue(spellCells.allSatisfy { sim.material(at: $0) == .solid })
        XCTAssertEqual(sim.debrisState.nextId, UInt64(maxLiveThrownDebris) + 1, "and the whole throw")
    }

    func testCommandsRunBeforeThrowsOfTheirTick() throws {
        var sim = tank(of: .water, x: 0...4, y: 0...3)
        try sim.enqueue(SimulationCommand(tick: 1, position: p(1, 3), material: .empty))
        try sim.enqueue(SimulationCommand(tick: 1, position: p(3, 4), material: .solid))
        sim.queueMaterialThrow(MaterialThrow(cells: rect(x: 0...4, y: 3...3), impulse: FixedPoint(x: 0, y: 512),
                                             cellLimit: 8, matter: .liquid))
        try sim.advance()
        XCTAssertEqual(launchColumns(in: sim), [0, 2, 4], "an erased and a newly covered cell are not thrown")
    }

    // MARK: - Determinism and residency

    func testThrowIdenticalAcrossWorkerCountsAtNegativeCoordinates() throws {
        // Surface at y -65: the thrown cells start in the chunk row above. Both
        // tanks reach across a vertical chunk edge.
        let tanks: [(material: Material, x: ClosedRange<Int>)] = [(.water, -80...(-49)), (.sand, -144...(-113))]
        var simulations = try [1, 2, 4].map { workers in
            var sim = Simulation(seed: 1, schedule: try .phased(workers: workers))
            for (material, x) in tanks {
                addTank(to: &sim, of: material, x: x, y: -80...(-65), top: -30)
                let left = rect(x: x.lowerBound + 4...x.lowerBound + 15, y: -68...(-60))
                let right = rect(x: x.lowerBound + 16...x.lowerBound + 27, y: -68...(-60))
                for (cells, impulseX) in [(left, Int32(-64)), (right, 64)] {
                    sim.queueMaterialThrow(MaterialThrow(cells: cells, impulse: FixedPoint(x: impulseX, y: 700),
                                                         cellLimit: 10, matter: thrownMatter(of: material)))
                }
            }
            return sim
        }
        var tick = 0
        repeat {
            tick += 1
            for index in simulations.indices { try simulations[index].advance() }
            for sim in simulations.dropFirst() {
                XCTAssertEqual(sim.snapshot.digest, simulations[0].snapshot.digest, "tick \(tick)")
                XCTAssertEqual(sim.debrisState, simulations[0].debrisState, "tick \(tick)")
            }
        } while tick < 300 && !simulations[0].debrisState.particles.isEmpty
        XCTAssertEqual(simulations[0].debrisState, DebrisState(nextId: 41), "four throws of ten cells have landed")
    }

    func testThrowAtNonResidentEdgeMovesOnlyResidentCells() throws {
        let active = ChunkPosition(x: 1, y: -2)
        let neighbor = ChunkPosition(x: 2, y: -2)
        func pool(_ position: ChunkPosition, waterTop: Int) -> ChunkSnapshot {
            let cells: [Material] = (0..<4_096).map {
                $0 / 64 == 0 ? .sanctuaryWall : ($0 / 64 <= waterTop ? .water : .empty)
            }
            return ChunkSnapshot(position: position, cells: cells, thermalStates: cells.map {
                MaterialBehavior.forMaterial($0).initialThermalState(ambient: 0)
            })
        }
        enum Neighbor: CaseIterable { case notResident, frozen }
        for state in Neighbor.allCases {
            // Surface in the middle of the chunk, then in its top row, whose
            // upper neighbours are not resident.
            for (waterTop, expectedColumns) in [(9, Array(122...127)), (63, [])] {
                let label = "\(state), water up to \(waterTop)"
                var sim = try Simulation(seed: 7, streamingWorldRect: ChunkRegion(x: 0...3, y: -4 ... -1), workers: 1)
                try sim.installResidentChunk(pool(active, waterTop: waterTop), externallyModified: false)
                if state == .frozen {
                    try sim.installResidentChunk(pool(neighbor, waterTop: waterTop), externallyModified: false)
                }
                let expected = amount(of: .water, in: sim)
                let surface = active.y * 64 + waterTop
                sim.queueMaterialThrow(MaterialThrow(cells: rect(x: 122...133, y: surface - 2...surface + 2),
                                                     impulse: FixedPoint(x: 64, y: 512), cellLimit: 16,
                                                     matter: .liquid))
                for tick in 1...60 {
                    try sim.advance(activeChunks: ChunkRegion(x: 1...1, y: -2 ... -2))
                    if tick == 1 { XCTAssertEqual(launchColumns(in: sim), expectedColumns, label) }
                    XCTAssertEqual(amount(of: .water, in: sim), expected, "\(label), tick \(tick)")
                }
                XCTAssertEqual(sim.debrisState.nextId, UInt64(expectedColumns.count) + 1, label)
            }
        }
    }

    // MARK: - Queue

    func testQueueCapAndClamp() throws {
        var sim = Simulation(seed: 1)
        let limit = Simulation.coordinateBounds.upperBound
        func materialThrow(x: ClosedRange<Int>, y: ClosedRange<Int>, cellLimit: Int = 4) -> MaterialThrow {
            MaterialThrow(cells: rect(x: x, y: y), impulse: FixedPoint(x: -64, y: 512), cellLimit: cellLimit,
                          matter: .sand)
        }

        sim.queueMaterialThrow(materialThrow(x: limit + 1...limit + 5, y: 0...4))
        sim.queueMaterialThrow(materialThrow(x: 0...4, y: -limit - 9...(-limit - 1)))
        XCTAssertEqual(sim.debrisState.queuedThrows, [], "nothing of the rectangle is inside")

        sim.queueMaterialThrow(materialThrow(x: limit - 3...limit + 5, y: -limit - 5...(-limit + 2)))
        sim.queueMaterialThrow(materialThrow(x: -limit - 5...(-limit), y: limit...limit + 5))
        XCTAssertEqual(sim.debrisState.queuedThrows,
                       [materialThrow(x: limit - 3...limit, y: -limit...(-limit + 2)),
                        materialThrow(x: -limit...(-limit), y: limit...limit)])

        sim.discardQueuedWrites()
        for cellLimit in 1...maxQueuedMaterialThrows + 1 {
            sim.queueMaterialThrow(materialThrow(x: 0...4, y: 0...4, cellLimit: cellLimit))
        }
        XCTAssertEqual(sim.debrisState.queuedThrows.map(\.cellLimit), Array(1...maxQueuedMaterialThrows),
                       "a throw past the limit is ignored")
        try sim.advance()
        XCTAssertEqual(sim.debrisState, DebrisState(), "a tick empties the queue, also without a cell to throw")
    }

    func testCellAtTopOfWorldStays() throws {
        var sim = Simulation(seed: 1)
        let top = Simulation.coordinateBounds.upperBound
        sim.set(.sand, at: p(0, top))
        sim.queueMaterialThrow(MaterialThrow(cells: rect(x: 0...0, y: top - 1...top),
                                             impulse: FixedPoint(x: 64, y: 512), cellLimit: 4, matter: .sand))
        try sim.advance()
        XCTAssertEqual(sim.debrisState.nextId, 1, "no cell above it")
        XCTAssertEqual(amount(of: .sand, in: sim), 1)
    }

    func testDiscardQueuedWritesClearsThrows() throws {
        var sim = tank(of: .water, x: 0...6, y: 0...3)
        sim.queueMaterialThrow(MaterialThrow(cells: rect(x: 0...6, y: 0...4), impulse: FixedPoint(x: 64, y: 512),
                                             cellLimit: 8, matter: .liquid))
        XCTAssertEqual(sim.debrisState.queuedThrows.count, 1)
        sim.discardQueuedWrites()
        XCTAssertEqual(sim.debrisState, DebrisState())
        try sim.advance()
        XCTAssertEqual(sim.debrisState, DebrisState())
    }
}
