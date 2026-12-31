import XCTest
@testable import SimulationCore

/// Debris in the real `Simulation`, with every other pass running: no carried
/// cell is lost or doubled, no solid is crossed, and debris that cannot rest
/// yet waits.
final class DebrisConservationTests: XCTestCase {
    /// A powder and a static solid that reacts with nothing used here. Walls
    /// are sanctuary wall, so carried rock is told apart from them.
    private let carriedMaterials: [Material] = [.sand, .solid]

    // MARK: - World building

    private func p(_ x: Int, _ y: Int) -> CellPosition { CellPosition(x: x, y: y) }

    private func cells(x: ClosedRange<Int>, y: ClosedRange<Int>) -> [CellPosition] {
        y.flatMap { y in x.map { p($0, y) } }
    }

    private func fill(_ sim: inout Simulation, _ material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>) {
        for cell in cells(x: x, y: y) {
            sim.set(material, at: cell)
        }
    }

    /// One-cell walls around an interior, with the cells in `gaps` left out.
    private func wall(_ sim: inout Simulation, x: ClosedRange<Int>, y: ClosedRange<Int>,
                      gaps: Set<CellPosition> = []) {
        let outerX = x.lowerBound - 1...x.upperBound + 1
        let outerY = y.lowerBound - 1...y.upperBound + 1
        for cell in cells(x: outerX, y: outerY)
        where !(x.contains(cell.x) && y.contains(cell.y)) && !gaps.contains(cell) {
            sim.set(.sanctuaryWall, at: cell)
        }
    }

    /// Draws `rows`, top row first, with the lower left character at `corner`.
    private func draw(_ rows: [String], at corner: CellPosition, in sim: inout Simulation) {
        for (rowIndex, row) in rows.reversed().enumerated() {
            for (column, symbol) in row.enumerated() {
                let material: Material
                switch symbol {
                case "#": material = .sanctuaryWall
                case "~": material = .water
                case "s": material = .sand
                case "x": material = .crystal
                default: continue
                }
                sim.set(material, at: p(corner.x + column, corner.y + rowIndex))
            }
        }
    }

    private func flying(_ id: UInt64, _ material: Material, at cell: CellPosition, velocityX: Int32 = 0,
                        velocityY: Int32 = 0, gravity: GravityFactor = debrisGravityFactor,
                        lifetime: UInt16 = debrisLifetimeTicks) -> DebrisParticle {
        DebrisParticle(id: id, material: material, position: .fromCells(x: cell.x, y: cell.y),
                       velocity: FixedPoint(x: velocityX, y: velocityY), gravityFactor: gravity,
                       lifetimeTicks: lifetime)
    }

    /// Waiting particles with ids from `firstId` up, one per cell.
    private func waiting(_ material: Material, at cells: [CellPosition], firstId: UInt64 = 1) -> [DebrisParticle] {
        cells.enumerated().map { index, cell in
            flying(firstId + UInt64(index), material, at: cell, lifetime: 0)
        }
    }

    private func restore(_ particles: [DebrisParticle], in sim: inout Simulation) {
        sim.restoreDebris(DebrisState(particles: particles, nextId: (particles.last?.id ?? 0) + 1))
    }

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

    /// Advances up to `ticks` ticks, or until no debris is left when
    /// `untilLanded`. After every tick the amount of `material` must be
    /// unchanged and all of it inside `region`. Returns the ticks advanced.
    @discardableResult
    private func advance(_ sim: inout Simulation, ticks: Int, conserving material: Material,
                         untilLanded: Bool = false, activeChunks: ChunkRegion? = nil,
                         within region: ((CellPosition) -> Bool)? = nil, _ label: String = "",
                         file: StaticString = #filePath, line: UInt = #line) throws -> Int {
        let expected = amount(of: material, in: sim)
        for tick in 1...ticks {
            try sim.advance(activeChunks: activeChunks)
            XCTAssertEqual(amount(of: material, in: sim), expected, "\(label) \(material) amount, tick \(tick)",
                           file: file, line: line)
            if let region {
                let strays = (gridCells(of: material, in: sim)
                    + sim.debrisState.particles.map { $0.position.cell() }).filter { !region($0) }
                XCTAssertEqual(strays, [], "\(label) \(material) crossed a barrier, tick \(tick)",
                               file: file, line: line)
            }
            if untilLanded && sim.debrisState.particles.isEmpty { return tick }
        }
        return ticks
    }

    // MARK: - Residency-gated worlds

    private let activeChunk = ChunkPosition(x: 1, y: -2)
    private let otherChunk = ChunkPosition(x: 2, y: -2)

    private func cell(_ chunk: ChunkPosition, _ localX: Int, _ localY: Int) -> CellPosition {
        p(chunk.x * 64 + localX, chunk.y * 64 + localY)
    }

    private func content(_ position: ChunkPosition, _ material: (Int, Int) -> Material) -> ChunkSnapshot {
        let cells = (0..<4_096).map { material($0 % 64, $0 / 64) }
        return ChunkSnapshot(position: position, cells: cells,
                             thermalStates: cells.map { MaterialBehavior.forMaterial($0).initialThermalState(ambient: 0) })
    }

    private func region(_ x: ClosedRange<Int>) -> ChunkRegion { ChunkRegion(x: x, y: -2 ... -2) }

    /// `activeChunk` holds a sand block on a floor, `otherChunk` a pool.
    private func gatedSimulation(installingOther: Bool = true) throws -> Simulation {
        var sim = try Simulation(seed: 7, streamingWorldRect: ChunkRegion(x: 0...3, y: -4 ... -1), workers: 1)
        try sim.installResidentChunk(content(activeChunk) { _, y in
            y == 0 ? .sanctuaryWall : (y < 24 ? .gold : .empty)
        }, externallyModified: false)
        if installingOther {
            try sim.installResidentChunk(content(otherChunk) { _, y in
                y == 0 ? .sanctuaryWall : (y < 10 ? .water : .empty)
            }, externallyModified: false)
        }
        return sim
    }

    // MARK: - Criterion 1: conservation

    func testMatterIsConservedEveryTick() throws {
        let edge = Simulation.coordinateBounds.upperBound
        for material in carriedMaterials {
            // Into water.
            do {
                var sim = Simulation(seed: 1)
                wall(&sim, x: -8...8, y: 0...20)
                fill(&sim, .water, x: -8...8, y: 0...7)
                restore((0..<8).map { index in
                    flying(UInt64(index + 1), material, at: p(index - 4, 12 + index % 3),
                           velocityX: Int32(index * 128 - 448), velocityY: Int32(index * 100 - 512))
                }, in: &sim)
                try advance(&sim, ticks: 125, conserving: material, "water")
                XCTAssertTrue(sim.debrisState.particles.isEmpty, "water \(material)")
            }
            // Onto a one-cell floor.
            do {
                var sim = Simulation(seed: 1)
                wall(&sim, x: -8...8, y: 0...20)
                restore((0..<8).map { index in
                    flying(UInt64(index + 1), material, at: p(index - 4, 18), velocityY: -15_872)
                }, in: &sim)
                try advance(&sim, ticks: 125, conserving: material, "floor")
                XCTAssertTrue(sim.debrisState.particles.isEmpty, "floor \(material)")
            }
            // In a full pocket, where it keeps waiting.
            do {
                var sim = Simulation(seed: 1)
                wall(&sim, x: 0...2, y: 0...2)
                fill(&sim, .water, x: 0...2, y: 0...2)
                restore([flying(1, material, at: p(1, 1), velocityX: 256), flying(2, material, at: p(1, 1))], in: &sim)
                try advance(&sim, ticks: 125, conserving: material, "pocket")
                XCTAssertEqual(sim.debrisState.particles.map(\.lifetimeTicks), [0, 0], "pocket \(material)")
            }
            // At the world edge.
            do {
                var sim = Simulation(seed: 1)
                restore([flying(1, material, at: p(edge - 3, 0), velocityX: 512),
                         flying(2, material, at: p(0, edge - 3), velocityY: 1_024)], in: &sim)
                try advance(&sim, ticks: 125, conserving: material, "world edge")
                XCTAssertTrue(sim.debrisState.particles.isEmpty, "world edge \(material)")
            }
            // At the edge of the active region.
            do {
                var sim = Simulation(seed: 1)
                fill(&sim, .sanctuaryWall, x: 0...63, y: 0...0)
                restore([flying(1, material, at: p(60, 30), velocityX: 512),
                         flying(2, material, at: p(3, 30), velocityX: -512)], in: &sim)
                try advance(&sim, ticks: 125, conserving: material, activeChunks: ChunkRegion(x: 0...0, y: 0...0),
                            within: { (0...63).contains($0.x) && (0...63).contains($0.y) }, "frozen edge")
                XCTAssertTrue(sim.debrisState.particles.isEmpty, "frozen edge \(material)")
            }
            // At the edge of the resident chunks.
            do {
                var sim = try gatedSimulation(installingOther: false)
                restore([flying(1, material, at: cell(activeChunk, 60, 40), velocityX: 512),
                         flying(2, material, at: cell(activeChunk, 3, 40), velocityX: -512)], in: &sim)
                let chunk = activeChunk
                try advance(&sim, ticks: 125, conserving: material, activeChunks: region(1...1),
                            within: { ChunkPosition(cell: $0) == chunk }, "non-resident edge")
                XCTAssertTrue(sim.debrisState.particles.isEmpty, "non-resident edge \(material)")
            }
        }
    }

    func testWaitingDebrisDepositsWhenPocketOpens() throws {
        for material in carriedMaterials {
            var sim = Simulation(seed: 1)
            draw(["##x##",
                  "#~~~#",
                  "#~~~#",
                  "#####"], at: p(0, 0), in: &sim)
            restore(waiting(material, at: [p(1, 1)]), in: &sim)
            let sealed = sim.debrisState
            try advance(&sim, ticks: 20, conserving: material)
            XCTAssertEqual(sim.debrisState, sealed)

            sim.set(.empty, at: p(2, 3))
            try advance(&sim, ticks: 1, conserving: material)
            XCTAssertEqual(sim.debrisState.particles, [])
        }
    }

    func testHeldDebrisResumesWhenChunkReturns() throws {
        for material in carriedMaterials {
            for evicts in [false, true] {
                var sim = try gatedSimulation()
                restore([flying(1, material, at: cell(otherChunk, 30, 40), velocityX: 100, lifetime: 100),
                         flying(2, material, at: cell(otherChunk, 20, 3), lifetime: 0)], in: &sim)
                let held = sim.debrisState

                let removed = try evicts ? sim.removeResidentChunk(at: otherChunk) : nil
                try advance(&sim, ticks: 10, conserving: material, activeChunks: region(1...1))
                XCTAssertEqual(sim.debrisState, held, "held debris spends no lifetime")
                if let removed {
                    try sim.installResidentChunk(try XCTUnwrap(removed.content),
                                                 externallyModified: removed.externallyModified)
                }

                try advance(&sim, ticks: 1, conserving: material, activeChunks: region(1...2))
                let resumed = try XCTUnwrap(sim.debrisState.particles.first)
                XCTAssertEqual(sim.debrisState.particles.count, 1, "the waiting particle rests at once")
                XCTAssertEqual(resumed.id, 1)
                XCTAssertEqual(resumed.lifetimeTicks, 99)
                XCTAssertEqual(resumed.age, 1)
                try advance(&sim, ticks: 99, conserving: material, untilLanded: true, activeChunks: region(1...2))
                XCTAssertEqual(sim.debrisState.particles, [])
            }
        }
    }

    func testConservationAndBarriersAcrossNegativeOrigin() throws {
        for material in carriedMaterials {
            // Flight.
            do {
                var sim = Simulation(seed: 1)
                wall(&sim, x: -6...6, y: -6...6)
                restore([flying(1, material, at: p(4, 4), velocityX: -512, velocityY: -300)], in: &sim)
                try advance(&sim, ticks: 125, conserving: material, untilLanded: true,
                            within: { (-6...6).contains($0.x) && (-6...6).contains($0.y) }, "flight")
                let landed = try XCTUnwrap(gridCells(of: material, in: sim).first)
                XCTAssertTrue(landed.x < 0 && landed.y < 0, "\(material) landed at \(landed)")
            }
            // Search: left under the ceiling at y = 0, then up the shaft.
            do {
                var sim = Simulation(seed: 1)
                draw(["#####........",
                      "#...#........",
                      "#...#........",
                      "#~~~#........",
                      "#~~~#........",
                      "#~~~#........",
                      "#~~~#########",
                      "#~~~~~~~~~~~#",
                      "#~~~~~~~~~~~#",
                      "#~~~~~~~~~~~#",
                      "#############"], at: p(-6, -4), in: &sim)
                restore(waiting(material, at: [p(4, -2), p(0, -1), p(1, -3)]), in: &sim)
                try advance(&sim, ticks: 1, conserving: material, within: { $0.x <= -3 && $0.y >= 0 }, "search")
                XCTAssertEqual(sim.debrisState.particles, [], "search \(material)")
            }
            // One-cell barriers at x = -1 and y = -1, then at x = 0 and y = 0.
            for isPositive in [true, false] {
                let interior = isPositive ? 0...10 : -10 ... -1
                let sign: Int32 = isPositive ? -1 : 1
                var sim = Simulation(seed: 1)
                wall(&sim, x: interior, y: interior)
                let middle = isPositive ? 5 : -5
                restore([flying(1, material, at: p(middle, middle), velocityX: 512 * sign, gravity: 0),
                         flying(2, material, at: p(middle, middle), velocityY: 15_872 * sign, gravity: 0)], in: &sim)
                try advance(&sim, ticks: 125, conserving: material, untilLanded: true,
                            within: { interior.contains($0.x) && interior.contains($0.y) }, "barrier")
                XCTAssertEqual(sim.debrisState.particles, [], "barrier \(material)")
            }
        }
    }

    // MARK: - Criterion 2: barriers

    func testDebrisNeverCrossesOneCellBarrier() throws {
        /// A 5 x 5 room with one-cell walls and empty space around it.
        struct Room {
            let label: String
            let particle: DebrisParticle
            var content = Material.empty
            var contentRows = 0
            var gaps: Set<CellPosition> = []
            var lands = true
        }
        for material in carriedMaterials {
            let rooms = [
                Room(label: "path sideways", particle: flying(1, material, at: p(2, 2), velocityX: 1_280)),
                Room(label: "path down", particle: flying(1, material, at: p(2, 4), velocityY: -15_872)),
                // The corner cell is open, the two cells beside it are walls.
                Room(label: "diagonal corner",
                     particle: flying(1, material, at: p(0, 0), velocityX: 512, velocityY: 512, gravity: 0),
                     gaps: [p(5, 5)]),
                // Nowhere to rest: the room is full of steam.
                Room(label: "fallback", particle: flying(1, material, at: p(2, 2), velocityY: -1_024),
                     content: .steam, contentRows: 5, lands: false),
                // Its last tick aims past the wall.
                Room(label: "expiry", particle: flying(1, material, at: p(3, 2), velocityX: 768, gravity: 0, lifetime: 1)),
                Room(label: "search through liquid", particle: flying(1, material, at: p(2, 0), lifetime: 0),
                     content: .water, contentRows: 4),
                Room(label: "covered by powder", particle: flying(1, material, at: p(2, 0), lifetime: 0),
                     content: .sand, contentRows: 3)
            ]
            for room in rooms {
                var sim = Simulation(seed: 1)
                wall(&sim, x: 0...4, y: 0...4, gaps: room.gaps)
                if room.contentRows > 0 {
                    fill(&sim, room.content, x: 0...4, y: 0...(room.contentRows - 1))
                }
                restore([room.particle], in: &sim)
                try advance(&sim, ticks: 40, conserving: material,
                            within: { (0...4).contains($0.x) && (0...4).contains($0.y) }, room.label)
                XCTAssertEqual(sim.debrisState.particles.isEmpty, room.lands, "\(room.label) \(material)")
            }
        }
    }

    /// Walls at `start` and at its neighbours except `openCell`.
    private func encloseExcept(_ openCell: CellPosition, around start: CellPosition, in sim: inout Simulation) {
        for cell in [start, p(start.x - 1, start.y), p(start.x + 1, start.y),
                     p(start.x, start.y - 1), p(start.x, start.y + 1)] where cell != openCell {
            sim.set(.sanctuaryWall, at: cell)
        }
    }

    func testWaitingDebrisNeverRestsBeyondOpenEdge() throws {
        /// Restores one waiting particle and checks that it stays put.
        func assertWaits(_ sim: inout Simulation, _ material: Material, at start: CellPosition,
                         activeChunks: ChunkRegion?, unallocated: ChunkPosition? = nil, _ label: String) throws {
            restore(waiting(material, at: [start]), in: &sim)
            let state = sim.debrisState
            for _ in 0..<5 {
                try advance(&sim, ticks: 1, conserving: material, activeChunks: activeChunks, label)
                XCTAssertEqual(sim.debrisState, state, "\(label) \(material)")
                XCTAssertEqual(gridCells(of: material, in: sim), [], "\(label) \(material)")
                if let unallocated {
                    XCTAssertNil(sim.chunkBuffersForTesting(at: unallocated), "\(label) \(material)")
                }
            }
        }
        func assertRests(_ sim: inout Simulation, _ material: Material, at cell: CellPosition,
                         activeChunks: ChunkRegion, _ label: String) throws {
            try advance(&sim, ticks: 1, conserving: material, activeChunks: activeChunks, label)
            XCTAssertEqual(gridCells(of: material, in: sim), [cell], "\(label) \(material)")
            XCTAssertEqual(sim.debrisState.particles, [], "\(label) \(material)")
        }

        for material in carriedMaterials {
            for isAllocated in [true, false] {
                let label = isAllocated ? "frozen, allocated" : "frozen, unallocated"
                var sim = Simulation(seed: 1)
                encloseExcept(p(64, 30), around: p(63, 30), in: &sim)
                if isAllocated { sim.set(.sanctuaryWall, at: p(120, 5)) }
                try assertWaits(&sim, material, at: p(63, 30), activeChunks: ChunkRegion(x: 0...0, y: 0...0),
                                unallocated: isAllocated ? nil : ChunkPosition(x: 1, y: 0), label)
                try assertRests(&sim, material, at: p(64, 30), activeChunks: ChunkRegion(x: 0...1, y: 0...0), label)
            }
            // Beside a chunk that is not resident.
            do {
                var sim = try gatedSimulation(installingOther: false)
                let start = cell(activeChunk, 63, 40)
                let beyond = cell(otherChunk, 0, 40)
                encloseExcept(beyond, around: start, in: &sim)
                try assertWaits(&sim, material, at: start, activeChunks: region(1...1), "non-resident")
                try sim.installResidentChunk(content(otherChunk) { _, _ in .empty }, externallyModified: false)
                try assertRests(&sim, material, at: beyond, activeChunks: region(1...2), "non-resident")
            }
            // At the four edges of the world.
            let bounds = Simulation.coordinateBounds
            for (start, beyond) in [(p(bounds.upperBound, 0), p(bounds.upperBound + 1, 0)),
                                    (p(0, bounds.upperBound), p(0, bounds.upperBound + 1)),
                                    (p(bounds.lowerBound, 0), p(bounds.lowerBound - 1, 0)),
                                    (p(0, bounds.lowerBound), p(0, bounds.lowerBound - 1))] {
                var sim = Simulation(seed: 1)
                encloseExcept(beyond, around: start, in: &sim)
                try assertWaits(&sim, material, at: start, activeChunks: nil, "world edge at \(start)")
            }
        }
    }

    // MARK: - Criterion 3: waiting debris gets out within the bound

    func testDeepWaitingDebrisReachesOffsetOpeningWithinBound() throws {
        for material in carriedMaterials {
            var sim = Simulation(seed: 1)
            let gap = p(99, 100)
            wall(&sim, x: 0...99, y: 0...99, gaps: [gap])
            fill(&sim, .water, x: 0...99, y: 0...99)
            wall(&sim, x: 80...119, y: 101...110, gaps: [gap])
            fill(&sim, .water, x: 80...119, y: 101...101)
            sim.set(.water, at: gap)
            restore(waiting(material, at: cells(x: 0...7, y: 0...3)), in: &sim)

            try advance(&sim, ticks: 1, conserving: material)
            XCTAssertEqual(sim.debrisState.particles, [], "\(material)")
        }
    }

    func testBudgetDefersOnlyLaterDebris() throws {
        for material in carriedMaterials {
            var sim = Simulation(seed: 1)
            // Two chunks wide and 200 rows deep, so a search enters 400 row
            // pieces, and a little more once sand lies on the water.
            wall(&sim, x: 0...127, y: 0...210)
            fill(&sim, .water, x: 0...127, y: 0...199)
            let particles = waiting(material, at: cells(x: 0...99, y: 0...0))
            restore(particles, in: &sim)

            try advance(&sim, ticks: 1, conserving: material)
            let survivors = sim.debrisState.particles
            XCTAssertEqual(survivors, Array(particles.suffix(survivors.count)), "\(material)")
            let deposited = particles.count - survivors.count
            let unimpeded = (debrisSearchRowsPerTick + 399) / 400
            if material == .solid {
                XCTAssertEqual(deposited, unimpeded)
            } else {
                XCTAssertTrue((1...unimpeded).contains(deposited), "\(deposited) \(material) deposits")
            }
            try advance(&sim, ticks: 99, conserving: material, untilLanded: true)
            XCTAssertEqual(sim.debrisState.particles, [], "\(material)")
        }
    }

    func testWaitingDebrisPassesCeilingNiches() throws {
        for material in carriedMaterials {
            var sim = Simulation(seed: 1)
            draw(["######################",
                  "#....................#",
                  "#....................#",
                  "#~~~~~~~~~~~~~~~~~~~~#",
                  "#################x####",
                  "###~####~~######~~~~~#",
                  "###~####~~######~~~~~#",
                  "###~####~~#~~~##~~~~~#",
                  "#~~~~~~~~~~~~~##~~~~~#",
                  "#~~~~~~~~~~~~~##~~~~~#",
                  "#~~~~~~~~~~~~~##~~~~~#",
                  "#~~~~~~~~~~~~~~~~~~~~#",
                  "######################"], at: p(0, 0), in: &sim)
            // In the one-wide niche, in the two-wide niche, and below them.
            restore(waiting(material, at: [p(3, 7), p(8, 7), p(1, 4), p(12, 5)]), in: &sim)
            let sealed = sim.debrisState
            try advance(&sim, ticks: 1, conserving: material)
            XCTAssertEqual(sim.debrisState, sealed)

            sim.set(.water, at: p(17, 8))
            try advance(&sim, ticks: sealed.particles.count, conserving: material)
            XCTAssertEqual(sim.debrisState.particles, [], "\(material)")
        }
    }

    func testWaitingDebrisLeavesSandUnderRockRoof() throws {
        for material in carriedMaterials {
            var sim = Simulation(seed: 1)
            draw(["#...............#",
                  "#...#########...#",
                  "#..sssssssssss..#",
                  "#.sssssssssssss.#",
                  "#sssssssssssssss#",
                  "#################"], at: p(0, 0), in: &sim)
            restore(waiting(material, at: [p(8, 3)]), in: &sim)
            try advance(&sim, ticks: 1, conserving: material, within: { (1...15).contains($0.x) && $0.y >= 1 })
            XCTAssertEqual(sim.debrisState.particles, [], "\(material)")
        }
    }

    func testSubmergedBlastSurfacesWithinDocumentedBound() throws {
        for material in carriedMaterials {
            var sim = Simulation(seed: 1)
            // A pool 40 wide and 30 deep over a bed of the material.
            wall(&sim, x: 0...39, y: 0...50)
            fill(&sim, material, x: 0...39, y: 0...7)
            fill(&sim, .water, x: 0...39, y: 8...37)
            sim.pendingExplosions.append(ExplosionInput(center: p(20, 7), radius: 6, power: 300))
            try sim.advance()
            let spawned = sim.debrisState.nextId - 1
            XCTAssertGreaterThan(spawned, 0)
            XCTAssertTrue(sim.debrisState.particles.contains { $0.material == material }, "\(material) debris")

            try advance(&sim, ticks: Int(debrisLifetimeTicks) + maxDebrisPerExplosion, conserving: material,
                        untilLanded: true)
            XCTAssertEqual(sim.debrisState.particles, [], "\(material)")
        }
    }

    func testSealedDebrisDoesNotDelayOthers() throws {
        for material in carriedMaterials {
            var sim = Simulation(seed: 1)
            wall(&sim, x: 0...99, y: 0...99)
            fill(&sim, .water, x: 0...99, y: 0...99)
            wall(&sim, x: 110...119, y: 0...9)
            fill(&sim, .water, x: 110...119, y: 0...5)
            let sealed = waiting(material, at: cells(x: 0...9, y: 0...3))
            let free = waiting(material, at: cells(x: 112...115, y: 0...0), firstId: 41)
            restore(sealed + free, in: &sim)
            try advance(&sim, ticks: 1, conserving: material)
            XCTAssertEqual(sim.debrisState.particles, sealed, "\(material)")
        }
    }

    func testFlightDepositIsSeenByLaterSearch() throws {
        for material in carriedMaterials {
            var sim = Simulation(seed: 1)
            // The first particle is sealed in rock, and its search reads the chunk.
            fill(&sim, .sanctuaryWall, x: 19...21, y: 19...21)
            wall(&sim, x: 5...5, y: 1...3)
            sim.set(.water, at: p(5, 1))
            restore([flying(1, material, at: p(20, 20), lifetime: 0),
                     flying(2, material, at: p(5, 2), gravity: 0, lifetime: 1),
                     flying(3, material, at: p(5, 1), lifetime: 0)], in: &sim)
            try advance(&sim, ticks: 1, conserving: material)

            let isPowder = material == .sand
            XCTAssertEqual(gridCells(of: material, in: sim), isPowder ? [p(5, 2), p(5, 3)] : [p(5, 2)], "\(material)")
            XCTAssertEqual(sim.debrisState.particles.map(\.id), isPowder ? [1] : [1, 3], "\(material)")
        }
    }

    // MARK: - Criteria 4 and 5: gas and the player's body

    func testDebrisPassesThroughGasWithoutReplacingIt() throws {
        for material in carriedMaterials {
            var sim = Simulation(seed: 1)
            wall(&sim, x: 0...9, y: 0...2)
            fill(&sim, .steam, x: 0...9, y: 0...2)
            restore([flying(1, material, at: p(1, 1), velocityX: 256, gravity: 0, lifetime: 3)], in: &sim)
            for x in 2...4 {
                try advance(&sim, ticks: 1, conserving: material)
                XCTAssertEqual(sim.debrisState.particles.map { $0.position.cell() }, [p(x, 1)], "\(material)")
                XCTAssertEqual(gridCells(of: .steam, in: sim).count, 30)
            }
            try advance(&sim, ticks: 5, conserving: material)
            XCTAssertEqual(sim.debrisState.particles.map(\.lifetimeTicks), [0], "it waits for an empty cell")
            XCTAssertEqual(gridCells(of: .steam, in: sim).count, 30)

            sim.set(.empty, at: p(8, 2))
            try advance(&sim, ticks: 1, conserving: material)
            XCTAssertEqual(sim.debrisState.particles, [], "\(material)")
            XCTAssertEqual(gridCells(of: .steam, in: sim).count, 29)
        }
    }

    /// A body across the corner of four chunks covers its cells in each of
    /// them. Rock, because sand would fall on after it landed.
    func testWaitingDebrisStaysOutOfABodyAcrossChunks() throws {
        let rooms: [(label: String, body: CellRect, free: [CellPosition])] = [
            ("whole room", CellRect(minX: -2, minY: -2, maxX: 1, maxY: 1), []),
            ("left column free", CellRect(minX: -1, minY: -2, maxX: 1, maxY: 1), cells(x: -2...(-2), y: -2...1)),
            ("right column free", CellRect(minX: -2, minY: -2, maxX: 0, maxY: 1), cells(x: 1...1, y: -2...1)),
            ("bottom row free", CellRect(minX: -2, minY: -1, maxX: 1, maxY: 1), cells(x: -2...1, y: -2...(-2))),
            ("top row free", CellRect(minX: -2, minY: -2, maxX: 1, maxY: 0), cells(x: -2...1, y: 1...1))
        ]
        for room in rooms {
            var sim = Simulation(seed: 1)
            wall(&sim, x: -2...1, y: -2...1)
            sim.ownerBody = room.body
            restore(waiting(.solid, at: cells(x: -1...0, y: -1...0)), in: &sim)
            _ = try advance(&sim, ticks: 3, conserving: .solid)
            XCTAssertEqual(Set(gridCells(of: .solid, in: sim)), Set(room.free), room.label)
            XCTAssertEqual(sim.debrisState.particles.count, 4 - room.free.count, room.label)
        }
    }

    func testBlockingDebrisNeverRestsInOwnerBody() throws {
        func room(_ particle: DebrisParticle, bodyHeight: Int) -> Simulation {
            var sim = Simulation(seed: 1)
            wall(&sim, x: 0...2, y: 0...9)
            sim.ownerBody = CellRect(minX: 0, minY: 0, maxX: 2, maxY: bodyHeight - 1)
            restore([particle], in: &sim)
            return sim
        }
        for material in carriedMaterials {
            let landings = [
                ("falls onto the body", flying(1, material, at: p(1, 8), velocityY: -15_872)),
                ("stops inside the body", flying(1, material, at: p(1, 2), velocityY: -1_024)),
                ("expires inside the body", flying(1, material, at: p(1, 2), gravity: 0, lifetime: 1)),
                ("waits inside the body", flying(1, material, at: p(1, 0), lifetime: 0))
            ]
            for (label, particle) in landings {
                var sim = room(particle, bodyHeight: 4)
                try advance(&sim, ticks: 1, conserving: material)
                XCTAssertEqual(gridCells(of: material, in: sim), [p(1, 4)], "\(label) \(material)")
                XCTAssertEqual(sim.debrisState.particles, [], "\(label) \(material)")
            }
            // Only body cells are empty: it waits until the body moves.
            var sim = room(flying(1, material, at: p(1, 0), lifetime: 0), bodyHeight: 10)
            try advance(&sim, ticks: 5, conserving: material)
            XCTAssertEqual(sim.debrisState.particles.count, 1, "\(material)")
            sim.ownerBody = nil
            try advance(&sim, ticks: 1, conserving: material)
            XCTAssertEqual(gridCells(of: material, in: sim), [p(1, 0)], "\(material)")
        }
        // The body does not bar materials the player can move through.
        var sim = room(flying(1, .water, at: p(1, 0), lifetime: 0), bodyHeight: 4)
        try advance(&sim, ticks: 1, conserving: .water)
        XCTAssertEqual(gridCells(of: .water, in: sim), [p(1, 0)])
    }

    // MARK: - Criteria 6 and 7: spawn limits

    /// A sealed pocket of water for waiting debris, and far from it a block of
    /// gold with a blast due in the next tick.
    private func pocketAndBlast(_ particles: [DebrisParticle]) -> Simulation {
        var sim = Simulation(seed: 1)
        wall(&sim, x: 0...2, y: 0...2)
        fill(&sim, .water, x: 0...2, y: 0...2)
        wall(&sim, x: 100...130, y: 0...40)
        fill(&sim, .gold, x: 100...130, y: 0...20)
        restore(particles, in: &sim)
        sim.pendingExplosions.append(ExplosionInput(center: p(115, 18), radius: 6, power: 300))
        return sim
    }

    func testWaitingDebrisDoesNotUseSpawnLimit() throws {
        for material in carriedMaterials {
            let pocket = Array(repeating: p(1, 1), count: maxDebrisPerExplosion)
            let sealed = waiting(material, at: pocket)
            var sim = pocketAndBlast(sealed)
            let nextId = sim.debrisState.nextId
            try advance(&sim, ticks: 1, conserving: material)
            XCTAssertGreaterThan(sim.debrisState.nextId, nextId, "waiting debris must not stop new debris")
            XCTAssertEqual(Array(sim.debrisState.particles.prefix(sealed.count)), sealed)

            // The same number in flight uses the limit up.
            sim = pocketAndBlast((1...UInt64(maxDebrisPerExplosion)).map {
                flying($0, material, at: p(200, 200), gravity: 0)
            })
            try advance(&sim, ticks: 1, conserving: material)
            XCTAssertEqual(sim.debrisState.nextId, nextId)
        }
    }

    func testHeldFlyingDebrisDoesNotUseSpawnLimit() throws {
        for material in carriedMaterials {
            for evicts in [false, true] {
                var sim = try gatedSimulation()
                let held = (1...UInt64(maxDebrisPerExplosion)).map {
                    flying($0, material, at: cell(otherChunk, Int($0), 40), velocityX: 100)
                }
                restore(held, in: &sim)
                if evicts { _ = try sim.removeResidentChunk(at: otherChunk) }
                let nextId = sim.debrisState.nextId
                sim.pendingExplosions.append(ExplosionInput(center: cell(activeChunk, 32, 22), radius: 6, power: 300))
                try advance(&sim, ticks: 1, conserving: material, activeChunks: region(1...1))
                XCTAssertGreaterThan(sim.debrisState.nextId, nextId, "held debris must not stop new debris")
                XCTAssertEqual(Array(sim.debrisState.particles.prefix(held.count)), held)
            }
        }
    }

    func testSpawnRefusedAtLiveCapKeepsAllParticles() throws {
        for material in carriedMaterials {
            let full = waiting(material, at: Array(repeating: p(1, 1), count: maxLiveDebris))
            var sim = pocketAndBlast(full)
            let state = sim.debrisState
            let gold = amount(of: .gold, in: sim)
            try advance(&sim, ticks: 1, conserving: material)
            XCTAssertLessThan(amount(of: .gold, in: sim), gold, "the blast destroys cells")
            XCTAssertEqual(sim.debrisState, state)

            // One below the cap leaves room for exactly one.
            sim = pocketAndBlast(Array(full.dropLast()))
            try advance(&sim, ticks: 1, conserving: material)
            XCTAssertEqual(sim.debrisState.nextId, UInt64(maxLiveDebris) + 1)
            XCTAssertEqual(Array(sim.debrisState.particles.prefix(maxLiveDebris - 1)), Array(full.dropLast()))
        }
    }
}
