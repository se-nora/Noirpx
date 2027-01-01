import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// Residency of the streamed world: ceilings, install order, visibility at the
/// declared camera speed, and what survives an unload and reload.
final class StreamedWorldResidencyTests: XCTestCase {
    private let seed: UInt64 = DailyWorld.seed
    /// A focus in band 0 on the guide corridor's side, away from the world edges.
    private let home = CellPosition(x: 4_000, y: -3_000)
    private let faraway = CellPosition(x: 12_000, y: -20_000)

    // MARK: - Criterion 5: ceilings and allocation

    func testFreshWorldAllocatesNothing() throws {
        let world = try StreamedWorld(seed: seed)
        XCTAssertEqual(world.stats, StreamedWorld.Stats(
            residentGenerationChunks: 0, residentSimulationChunks: 0, allocatedSimulationChunks: 0,
            residentCells: 0, storedModifiedChunks: 0, revertedModifiedChunks: 0, installBacklog: 0,
            actingCellsInSimulatedRegion: 0))
        XCTAssertTrue(world.snapshot.chunks.fullKeys.isEmpty)
        XCTAssertTrue(world.residentChunks.isEmpty)
        XCTAssertNil(world.focus)
        XCTAssertNil(world.simulatedRegion)
        XCTAssertEqual(world.simulation.allocatedChunkCount, 0)
    }

    private func assertWithinCeilings(_ world: StreamedWorld, _ report: StreamedWorld.StepReport, tick: Int,
                                      file: StaticString = #filePath, line: UInt = #line) {
        let stats = report.stats
        XCTAssertEqual(stats, world.stats, file: file, line: line)
        XCTAssertLessThanOrEqual(stats.residentGenerationChunks, StreamedWorld.maxResidentGenerationChunks,
                                 "tick \(tick)", file: file, line: line)
        XCTAssertLessThanOrEqual(stats.residentSimulationChunks, StreamedWorld.maxResidentSimulationChunks,
                                 "tick \(tick)", file: file, line: line)
        XCTAssertLessThanOrEqual(stats.allocatedSimulationChunks, stats.residentSimulationChunks,
                                 "tick \(tick)", file: file, line: line)
        XCTAssertLessThanOrEqual(stats.residentCells, StreamedWorld.maxResidentCells, "tick \(tick)",
                                 file: file, line: line)
        let resident = world.residentChunks
        XCTAssertTrue(world.snapshot.chunks.fullKeys.isSubset(of: resident), "tick \(tick): allocated ⊄ resident",
                      file: file, line: line)
        if let simulated = world.simulatedRegion {
            XCTAssertTrue(simulated.positions.allSatisfy(resident.contains), "tick \(tick): simulated ⊄ resident",
                          file: file, line: line)
        }
    }

    func testCeilingsHoldEveryTickOfRandomWalkWithRecenterJump() throws {
        var world = try StreamedWorld(seed: seed)
        var focus = home
        let fill = try world.recenter(on: focus)
        assertWithinCeilings(world, fill, tick: 0)
        var shuffler = DeterministicShuffler(seed: 0x00C0_FFEE)
        let bounds = StreamedWorld.worldCells
        for tick in 1...256 {
            if tick == 128 {
                focus = CellPosition(x: focus.x + 4_096, y: focus.y - 4_096)
                // Everything resident is out of reach after the jump, including
                // chunks at distance 7 and 8 kept from earlier steps.
                let residentBefore = world.residentChunks
                let report = try world.recenter(on: focus)
                XCTAssertEqual(report.installed.count, 169)
                XCTAssertEqual(Set(report.evicted), residentBefore)
                assertWithinCeilings(world, report, tick: tick)
                continue
            }
            let dx = Int(shuffler.next() % 17) - 8
            let dy = Int(shuffler.next() % 17) - 8
            focus = CellPosition(x: min(bounds.maxX, max(bounds.minX, focus.x + dx)),
                                 y: min(bounds.maxY, max(bounds.minY, focus.y + dy)))
            let report = try world.advance(focus: focus)
            XCTAssertLessThanOrEqual(report.installed.count, StreamedWorld.maxInstallsPerTick)
            assertWithinCeilings(world, report, tick: tick)
        }
    }

    func testSandColumnAtSimulatedRegionEdgeStaysInsideResidentChunks() throws {
        var world = try StreamedWorld(seed: seed)
        let focus = CellPosition(x: world.generator.corridorCenterX(atY: -6_000), y: -6_000)
        _ = try world.recenter(on: focus)
        let generator = world.generator
        let simulated = try XCTUnwrap(world.simulatedRegion)
        // A sand column in the guide corridor on the bottom row of the simulated region.
        let edgeY = simulated.y.lowerBound * 64 + 10
        let centerX = generator.corridorCenterX(atY: edgeY)
        var tick = world.currentTick + 1
        for y in edgeY...(edgeY + 20) {
            try world.enqueue(SimulationCommand(tick: tick, position: CellPosition(x: centerX, y: y), material: .sand))
        }
        for _ in 0..<40 {
            let report = try world.advance(focus: focus)
            assertWithinCeilings(world, report, tick: Int(tick))
            tick += 1
        }
        // The column reached the region's bottom edge and stopped there.
        let bottomRow = CellPosition(x: centerX, y: simulated.y.lowerBound * 64)
        XCTAssertEqual(world.simulation.material(at: bottomRow), .sand, "sand rests on the simulated-region edge")
        let below = CellPosition(x: centerX, y: simulated.y.lowerBound * 64 - 1)
        XCTAssertEqual(world.simulation.material(at: below), generator.material(at: below),
                       "nothing crossed into the frozen chunk below")
    }

    /// The acting-cell stat is the published snapshot's acting count over the
    /// simulated region, right after the install and while the region settles.
    func testActingCellStatEqualsSnapshotAndGeneratorCounts() throws {
        var world = try StreamedWorld(seed: seed)
        _ = try world.recenter(on: home)
        let region = try XCTUnwrap(world.simulatedRegion)
        XCTAssertEqual(region.positions.count, 81)
        let generated = world.generator.materials(in: SimulationCore.CellRect(
            minX: region.x.lowerBound * 64, minY: region.y.lowerBound * 64,
            maxX: region.x.upperBound * 64 + 63, maxY: region.y.upperBound * 64 + 63))
        XCTAssertEqual(generated.count, 81 * 4_096)
        let generatedActing = generated.filter { MaterialBehavior.acts(for: $0) }.count

        let snapshotActing = StreamedWorld.actingCellCount(in: world.snapshot, region: region)
        XCTAssertGreaterThan(snapshotActing, 0)
        XCTAssertEqual(world.stats.actingCellsInSimulatedRegion, snapshotActing)
        XCTAssertEqual(snapshotActing, generatedActing, "installed content keeps every generated acting cell")

        for _ in 0..<30 {
            _ = try world.advance(focus: home)
        }
        XCTAssertEqual(world.stats.actingCellsInSimulatedRegion,
                       StreamedWorld.actingCellCount(in: world.snapshot, region: region))
    }

    // MARK: - Criterion 6: install order and visibility

    func testBacklogInstallsInNondecreasingDistanceWithYXTies() throws {
        var world = try StreamedWorld(seed: seed, installBudgetPerTick: 1)
        let center = ChunkPosition(cell: home)
        var order: [ChunkPosition] = []
        for _ in 0..<175 {
            let report = try world.stream(focus: home)
            XCTAssertLessThanOrEqual(report.installed.count, 1)
            order.append(contentsOf: report.installed)
        }
        XCTAssertEqual(order.count, 169)
        XCTAssertEqual(world.stats.installBacklog, 0)
        func key(_ position: ChunkPosition) -> (Int, Int, Int) {
            (max(abs(position.x - center.x), abs(position.y - center.y)), position.y, position.x)
        }
        for (previous, next) in zip(order, order.dropFirst()) {
            XCTAssertTrue(key(previous) < key(next), "\(previous) before \(next)")
        }
        XCTAssertEqual(order.first, center)
    }

    /// Every visible in-world chunk is resident, and every allocated one is in
    /// the snapshot, after each step.
    private func assertVisibleResident(_ world: StreamedWorld, focus: CellPosition, step: Int,
                                       file: StaticString = #filePath, line: UInt = #line) throws {
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 1_018, drawableHeight: 1_018, center: focus))
        let visible = viewport.visibleChunks
        let bounds = StreamedWorld.worldChunks
        let snapshotKeys = world.snapshot.chunks.fullKeys
        // Published keys are allocated chunks; equal counts mean every
        // allocated chunk, visible ones included, is published.
        XCTAssertEqual(snapshotKeys.count, world.simulation.allocatedChunkCount, "step \(step)",
                       file: file, line: line)
        for y in max(visible.y.lowerBound, bounds.y.lowerBound)...min(visible.y.upperBound, bounds.y.upperBound) {
            for x in max(visible.x.lowerBound, bounds.x.lowerBound)...min(visible.x.upperBound, bounds.x.upperBound) {
                let chunk = ChunkPosition(x: x, y: y)
                guard world.isResident(chunk) else {
                    return XCTFail("step \(step): visible chunk \(chunk) not resident", file: file, line: line)
                }
            }
        }
    }

    func testVisibleChunksResidentAtMaxSpeed_Diagonal() throws {
        var world = try StreamedWorld(seed: seed)
        var focus = home
        _ = try world.recenter(on: focus)
        for step in 1...160 {
            focus = CellPosition(x: focus.x + 8, y: focus.y - 8)
            _ = try world.advance(focus: focus)
            try assertVisibleResident(world, focus: focus, step: step)
        }
    }

    func testVisibleChunksResidentAtMaxSpeed_ChunkCornerOscillation() throws {
        var world = try StreamedWorld(seed: seed)
        let corner = CellPosition(x: 64 * 70, y: -64 * 50)
        _ = try world.recenter(on: corner)
        for step in 1...400 {
            let sign = step % 2 == 0 ? 1 : -1
            let focus = CellPosition(x: corner.x + sign * 4, y: corner.y - sign * 4)
            _ = try world.stream(focus: focus)
            try assertVisibleResident(world, focus: focus, step: step)
        }
    }

    func testVisibleChunksResidentAtMaxSpeed_DescentPath() throws {
        var world = try StreamedWorld(seed: seed)
        let generator = world.generator
        var focus = CellPosition(x: generator.corridorCenterX(atY: -1), y: -1)
        _ = try world.recenter(on: focus)
        for step in 1...600 {
            let y = focus.y - 8
            let target = generator.corridorCenterX(atY: y)
            focus = CellPosition(x: focus.x + max(-8, min(8, target - focus.x)), y: y)
            _ = try world.stream(focus: focus)
            try assertVisibleResident(world, focus: focus, step: step)
        }
    }

    func testVisibleWindowResidentOnRandomWalkAtMaxSpeed() throws {
        var world = try StreamedWorld(seed: seed)
        var focus = CellPosition(x: 300, y: -300)
        _ = try world.recenter(on: focus)
        var shuffler = DeterministicShuffler(seed: 0xBEEF)
        let cells = StreamedWorld.worldCells
        for step in 1...2_000 {
            // Biased toward the corner region so edges are exercised too.
            let dx = Int(shuffler.next() % 17) - 8
            let dy = Int(shuffler.next() % 17) - 8
            focus = CellPosition(x: min(cells.maxX, max(cells.minX, focus.x + dx)),
                                 y: min(cells.maxY, max(cells.minY, focus.y + dy)))
            _ = try world.stream(focus: focus)
            try assertVisibleResident(world, focus: focus, step: step)
        }
    }

    // MARK: - Criterion 7: unload and reload

    /// Full content of `chunk` as published, or all-empty when unallocated.
    private func published(_ world: StreamedWorld, _ chunk: ChunkPosition) -> ChunkSnapshot {
        world.snapshot.chunks.chunk(at: chunk)
            ?? ChunkSnapshot(position: chunk, cells: [Material](repeating: .empty, count: 4_096))
    }

    private func assertSameContent(_ actual: ChunkSnapshot, _ expected: ChunkSnapshot, _ message: String,
                                   file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.position, expected.position, file: file, line: line)
        XCTAssertTrue(actual.cells == expected.cells, "\(message): cells differ", file: file, line: line)
        XCTAssertTrue(actual.thermalStates == expected.thermalStates, "\(message): thermal differs",
                      file: file, line: line)
        XCTAssertTrue(actual.velocityYQ8 == expected.velocityYQ8, "\(message): velocity differs",
                      file: file, line: line)
        XCTAssertTrue(actual.travelRemainderQ8 == expected.travelRemainderQ8, "\(message): remainder differs",
                      file: file, line: line)
    }

    func testUnmodifiedChunkReloadEqualsFreshGenerationAndOriginal() throws {
        var world = try StreamedWorld(seed: seed)
        _ = try world.recenter(on: home)
        let center = ChunkPosition(cell: home)
        // A resident chunk outside the simulated region: never simulated.
        let watched = ChunkPosition(x: center.x + 6, y: center.y - 6)
        XCTAssertTrue(world.isResident(watched))
        let original = published(world, watched)
        // Paint two other chunks.
        let tick = world.currentTick + 1
        for dx in 0..<40 {
            try world.enqueue(SimulationCommand(tick: tick, position: CellPosition(x: home.x - 60 + dx, y: home.y),
                                                material: .solid))
        }
        _ = try world.advance(focus: home)
        let painted = Set(world.residentChunks.filter { world.simulation.isExternallyModified($0) })
        XCTAssertGreaterThanOrEqual(painted.count, 1)
        XCTAssertFalse(painted.contains(watched))

        let away = try world.recenter(on: faraway)
        XCTAssertTrue(away.evicted.contains(watched))
        XCTAssertEqual(Set(away.stored), painted, "only the painted chunks are stored")
        XCTAssertNil(world.store.chunk(at: watched))

        let back = try world.recenter(on: home)
        XCTAssertEqual(Set(back.installedFromStore), painted)
        XCTAssertEqual(world.store.count, 0, "every stored chunk moved back out of the store")
        let reloaded = published(world, watched)
        let fresh = world.generator.simulationChunkContent(at: watched)
        assertSameContent(reloaded, original, "reload vs original")
        XCTAssertTrue(reloaded.cells == fresh.cells && reloaded.thermalStates == fresh.thermalStates,
                      "reload equals fresh generation")
    }

    /// Evicts by recentering far away and back; returns the stored content of
    /// `chunks` at eviction. Asserts the reload equals it, cell for cell.
    @discardableResult
    private func assertSurvivesUnloadReload(_ world: inout StreamedWorld, focus: CellPosition,
                                            chunks: Set<ChunkPosition>, file: StaticString = #filePath,
                                            line: UInt = #line) throws -> [ChunkSnapshot] {
        let before = chunks.map { published(world, $0) }
        let away = try world.recenter(on: faraway)
        XCTAssertTrue(chunks.isSubset(of: Set(away.stored)), "modified chunks are stored", file: file, line: line)
        let stored = try chunks.map { try XCTUnwrap(world.store.chunk(at: $0), file: file, line: line) }
        for (content, expected) in zip(stored, before) {
            assertSameContent(content, expected, "stored vs evicted", file: file, line: line)
        }
        let back = try world.recenter(on: focus)
        XCTAssertTrue(chunks.isSubset(of: Set(back.installedFromStore)), file: file, line: line)
        for (position, expected) in zip(chunks, before) {
            assertSameContent(published(world, position), expected, "reload vs evicted", file: file, line: line)
            XCTAssertTrue(world.simulation.isExternallyModified(position), "reloaded chunk stays flagged",
                          file: file, line: line)
        }
        return stored
    }

    func testCommandChunkSurvivesUnloadReload() throws {
        var world = try StreamedWorld(seed: seed)
        let focus = CellPosition(x: world.generator.corridorCenterX(atY: -6_000), y: -6_000)
        _ = try world.recenter(on: focus)
        let y = focus.y + 30
        let centerX = world.generator.corridorCenterX(atY: y)
        let tick = world.currentTick + 1
        for x in (centerX - 10)...(centerX + 10) {
            try world.enqueue(SimulationCommand(tick: tick, position: CellPosition(x: x, y: y), material: .sand))
        }
        for _ in 0..<4 {
            _ = try world.advance(focus: focus)
        }
        let modified = Set(world.residentChunks.filter { world.simulation.isExternallyModified($0) })
        XCTAssertFalse(modified.isEmpty)
        let stored = try assertSurvivesUnloadReload(&world, focus: focus, chunks: modified)
        XCTAssertTrue(stored.contains { $0.velocityYQ8.contains { $0 != 0 } }, "the sand was evicted mid-fall")
    }

    func testErasedCellChunkSurvivesUnloadReload() throws {
        var world = try StreamedWorld(seed: seed)
        _ = try world.recenter(on: home)
        // The generator places no sand, so the test paints one grain on a
        // 3-wide rock floor: it can neither fall nor slide, and the material
        // pass never flags a chunk, so only the two commands do.
        let snapshot = world.snapshot
        var floored: CellPosition?
        for chunk in snapshot.chunks.fullChunks where floored == nil {
            for index in chunk.cells.indices where floored == nil && chunk.cells[index] == .empty {
                let cell = CellPosition(x: chunk.position.x * 64 + index % 64, y: chunk.position.y * 64 + index / 64)
                let floor = (-1...1).allSatisfy {
                    world.simulation.material(at: CellPosition(x: cell.x + $0, y: cell.y - 1)) == .solid
                }
                if floor { floored = cell }
            }
        }
        let cell = try XCTUnwrap(floored, "no empty cell on a 3-wide solid floor")
        try world.enqueue(SimulationCommand(tick: world.currentTick + 1, position: cell, material: .sand))
        _ = try world.advance(focus: home)
        XCTAssertEqual(world.simulation.material(at: cell), .sand)
        try world.enqueue(SimulationCommand(tick: world.currentTick + 1, position: cell, material: .empty))
        _ = try world.advance(focus: home)
        XCTAssertEqual(world.simulation.material(at: cell), .empty)
        let chunk = ChunkPosition(cell: cell)
        XCTAssertEqual(Set(world.residentChunks.filter { world.simulation.isExternallyModified($0) }), [chunk])
        try assertSurvivesUnloadReload(&world, focus: home, chunks: [chunk])
        XCTAssertEqual(world.simulation.material(at: cell), .empty)
    }

    /// The first chunk, in (y, x) order of a fixed window inside band 6
    /// (depth 25,536...28,159), whose generated content holds lava.
    private func lavaChunk(_ generator: StreamedWorldGenerator) -> ChunkPosition? {
        for y in -440 ... -400 {
            for x in 30...200 {
                let position = ChunkPosition(x: x, y: y)
                if generator.simulationChunkContent(at: position).cells.contains(.lava) { return position }
            }
        }
        return nil
    }

    func testExplosionChunkSurvivesUnloadReload() throws {
        var world = try StreamedWorld(seed: seed)
        let radius = 6
        let target = try XCTUnwrap(lavaChunk(world.generator), "the band-6 window must hold lava")
        let focus = CellPosition(x: target.x * 64 + 32, y: target.y * 64 + 32)
        _ = try world.recenter(on: focus)
        // The blast sits on rock out of reach of the chunk's lava, so it hits
        // material and leaves the lava, and so its heat, behind.
        let cells = world.generator.simulationChunkContent(at: target).cells
        let lava = cells.indices.filter { cells[$0] == .lava }
        let rockIndex = try XCTUnwrap(cells.indices.first { index in
            cells[index] == .solid && lava.allSatisfy { other in
                let dx = index % 64 - other % 64
                let dy = index / 64 - other / 64
                return dx * dx + dy * dy > 4 * radius * radius
            }
        }, "the chunk must hold rock away from its lava")
        let center = CellPosition(x: target.x * 64 + rockIndex % 64, y: target.y * 64 + rockIndex / 64)
        try world.queueExplosion(ExplosionInput(center: center, radius: radius, power: 100))
        _ = try world.advance(focus: focus)
        XCTAssertTrue(world.simulation.isExternallyModified(target))
        let modified = Set(world.residentChunks.filter { world.simulation.isExternallyModified($0) })
        let stored = try assertSurvivesUnloadReload(&world, focus: focus, chunks: modified)
        let targetContent = try XCTUnwrap(stored.first { $0.position == target })
        XCTAssertTrue(targetContent.thermalStates.contains { $0 != .zero }, "the evicted chunk holds heat")
    }

    /// A chunk within `radius` of `center` that holds some cells but not all
    /// 4,096, whose eight neighbors hold no acting cell: nothing can flow into
    /// it once it is emptied.
    private func isolatedPocketChunk(_ generator: StreamedWorldGenerator, around center: ChunkPosition,
                                     radius: Int) -> ChunkPosition? {
        func actingCount(_ position: ChunkPosition) -> Int {
            generator.simulationChunkContent(at: position).cells.filter { MaterialBehavior.acts(for: $0) }.count
        }
        for y in (center.y - radius)...(center.y + radius) {
            for x in (center.x - radius)...(center.x + radius) {
                let position = ChunkPosition(x: x, y: y)
                let occupied = generator.simulationChunkContent(at: position).cells.filter { $0 != .empty }.count
                guard occupied > 0, occupied < 4_096 else { continue }
                var neighborsAct = false
                for dy in -1...1 {
                    for dx in -1...1 where (dx, dy) != (0, 0) {
                        neighborsAct = neighborsAct || actingCount(ChunkPosition(x: x + dx, y: y + dy)) > 0
                    }
                }
                if !neighborsAct { return position }
            }
        }
        return nil
    }

    /// Emptying every cell of a chunk by commands leaves it unallocated but
    /// flagged: it is stored as all-empty content and returns empty, not
    /// regenerated. The focus lies in band 1, whose pockets are few enough that
    /// a chunk's neighbors can hold no acting cell.
    func testExternallyEmptiedChunkIsStoredEmptyAndStaysEmpty() throws {
        var world = try StreamedWorld(seed: seed)
        let generator = world.generator
        let sparseHome = CellPosition(x: 4_000, y: -7_000)
        let chunk = try XCTUnwrap(isolatedPocketChunk(generator, around: ChunkPosition(cell: sparseHome), radius: 3),
                                  "a pocket chunk with inert neighbors must exist near the focus")
        _ = try world.recenter(on: sparseHome)
        let original = generator.simulationChunkContent(at: chunk)
        XCTAssertTrue(world.isResident(chunk))
        // Tick 1 is exempt from the command budget.
        let tick = world.currentTick + 1
        XCTAssertEqual(tick, 1)
        for (index, material) in original.cells.enumerated() where material != .empty {
            try world.enqueue(SimulationCommand(
                tick: tick, position: CellPosition(x: chunk.x * 64 + index % 64, y: chunk.y * 64 + index / 64),
                material: .empty))
        }
        _ = try world.advance(focus: sparseHome)
        XCTAssertNil(world.snapshot.chunks.chunk(at: chunk), "the emptied chunk is unallocated")
        XCTAssertTrue(world.simulation.isExternallyModified(chunk))

        let away = try world.recenter(on: faraway)
        XCTAssertTrue(away.stored.contains(chunk))
        let stored = try XCTUnwrap(world.store.chunk(at: chunk))
        XCTAssertTrue(stored.cells.allSatisfy { $0 == .empty })
        XCTAssertTrue(stored.cells != original.cells)

        let back = try world.recenter(on: sparseHome)
        XCTAssertTrue(back.installedFromStore.contains(chunk))
        let reloaded = published(world, chunk)
        XCTAssertTrue(reloaded.cells.allSatisfy { $0 == .empty }, "the chunk stays empty")
        XCTAssertTrue(reloaded.cells != generator.simulationChunkContent(at: chunk).cells,
                      "the chunk is not regenerated")
        XCTAssertNil(world.snapshot.chunks.chunk(at: chunk))
        XCTAssertTrue(world.simulation.isExternallyModified(chunk))
    }

    /// The number of cells in `chunk`'s generated content, within the local
    /// columns `columns` and rows `rows`, that a blast of `power` can destroy.
    private func destructibleCount(_ generator: StreamedWorldGenerator, chunk: ChunkPosition,
                                   columns: ClosedRange<Int>, rows: ClosedRange<Int>, power: Int) -> Int {
        let cells = generator.simulationChunkContent(at: chunk).cells
        var count = 0
        for row in rows {
            for column in columns {
                let material = cells[row * 64 + column]
                guard material != .empty, !material.isIndestructible else { continue }
                if power - MaterialBehavior.forMaterial(material).hardness > 0 { count += 1 }
            }
        }
        return count
    }

    /// A blast in the outermost kept ring, and one on the simulated region's
    /// edge reaching into the frozen ring, never touch a chunk outside the
    /// simulated region and never allocate a non-resident chunk. Both blasts
    /// sit on a row where the generated content holds destructible cells on
    /// each side of the boundary, so a blast that ignored the boundary would
    /// change the protected chunk, and the in-region blast is seen to fire.
    func testExplosionsAtResidentAndSimulatedBoundariesStayInside() throws {
        var world = try StreamedWorld(seed: seed)
        _ = try world.recenter(on: home)
        // Two chunks east: the old column 6 west of the home chunk is now
        // 8 chunks away (resident, frozen) and the column beyond it is not.
        var focus = home
        for _ in 0..<16 {
            focus = CellPosition(x: focus.x + 8, y: focus.y)
            _ = try world.advance(focus: focus)
        }
        let center = ChunkPosition(cell: focus)
        XCTAssertEqual(center.x, ChunkPosition(cell: home).x + 2)
        // A blast at column 1 of its chunk covers columns 0...9 of that chunk
        // and columns 57...63 of the chunk to its west.
        let generator = world.generator
        let power = 120
        func blastRow(own: ChunkPosition, west: ChunkPosition?) -> Int? {
            (8...55).first { row in
                let rows = (row - 8)...(row + 8)
                guard destructibleCount(generator, chunk: own, columns: 0...9, rows: rows, power: power) > 0 else {
                    return false
                }
                guard let west else { return true }
                return destructibleCount(generator, chunk: west, columns: 57...63, rows: rows, power: power) > 0
            }
        }
        // Caves are open in places, so each blast takes the nearest chunk row
        // with destructible cells there.
        let chunkRows = [0, 1, -1, 2, -2, 3, -3].map { center.y + $0 }
        let (keepEdge, keepEdgeRow) = try XCTUnwrap(chunkRows.lazy.compactMap { y in
            let own = ChunkPosition(x: center.x - 8, y: y)
            return blastRow(own: own, west: nil).map { (own, $0) }
        }.first, "the keep-edge blast must reach destructible cells in the kept chunk")
        let (simulatedEdge, simulatedEdgeRow) = try XCTUnwrap(chunkRows.lazy.compactMap { y in
            let own = ChunkPosition(x: center.x - 4, y: y)
            return blastRow(own: own, west: ChunkPosition(x: center.x - 5, y: y)).map { (own, $0) }
        }.first, "the edge blast must reach destructible cells on both sides")
        let outside = ChunkPosition(x: center.x - 9, y: keepEdge.y)
        let frozen = ChunkPosition(x: center.x - 5, y: simulatedEdge.y)
        XCTAssertTrue(world.isResident(keepEdge))
        XCTAssertFalse(world.isResident(outside))
        XCTAssertTrue(world.simulatedRegion?.contains(simulatedEdge) ?? false)
        XCTAssertFalse(world.simulatedRegion?.contains(frozen) ?? true)
        // The frozen chunk was simulated before the focus moved on, so its own
        // material may have moved since it was generated.
        let before = [keepEdge, frozen].map { (chunk: $0, cells: published(world, $0).cells) }
        try world.queueExplosion(ExplosionInput(
            center: CellPosition(x: keepEdge.x * 64 + 1, y: keepEdge.y * 64 + keepEdgeRow), radius: 8, power: power))
        try world.queueExplosion(ExplosionInput(
            center: CellPosition(x: simulatedEdge.x * 64 + 1, y: simulatedEdge.y * 64 + simulatedEdgeRow),
            radius: 8, power: power))
        for tick in 0..<6 {
            _ = try world.advance(focus: focus)
            XCTAssertTrue(world.snapshot.chunks.fullKeys.isSubset(of: world.residentChunks), "tick \(tick)")
            XCTAssertTrue(world.simulation.verifyAllocatedIndex(), "tick \(tick)")
            XCTAssertFalse(world.isResident(outside))
            XCTAssertNil(world.snapshot.chunks.chunk(at: outside), "tick \(tick)")
        }
        XCTAssertTrue(world.simulation.pendingExplosions.isEmpty)
        XCTAssertTrue(world.simulation.isExternallyModified(simulatedEdge), "the in-region blast fired")
        for (chunk, cells) in before {
            XCTAssertFalse(world.simulation.isExternallyModified(chunk), "\(chunk) is outside the simulated region")
            XCTAssertTrue(published(world, chunk).cells == cells, "\(chunk) is untouched")
        }
    }

    func testStoreHoldsExactlyExternallyWrittenChunks() throws {
        var world = try StreamedWorld(seed: seed)
        let generator = world.generator
        var target: ChunkPosition?
        search: for y in -60 ... -40 {
            for x in 40...60 {
                let cells = generator.simulationChunkContent(at: ChunkPosition(x: x, y: y)).cells
                let solidBlock = (16..<48).allSatisfy { row in (16..<48).allSatisfy { cells[row * 64 + $0] == .solid } }
                if solidBlock {
                    target = ChunkPosition(x: x, y: y)
                    break search
                }
            }
        }
        let chunk = try XCTUnwrap(target, "an all-solid 32 × 32 block must exist")
        let focus = CellPosition(x: chunk.x * 64 + 32, y: chunk.y * 64 + 32)
        _ = try world.recenter(on: focus)
        try world.queueExplosion(ExplosionInput(center: focus, radius: 8, power: 120))
        for _ in 0..<30 {
            _ = try world.advance(focus: focus)
        }
        let flagged = Set(world.residentChunks.filter { world.simulation.isExternallyModified($0) })
        XCTAssertTrue(flagged.contains(chunk))
        let away = try world.recenter(on: faraway)
        XCTAssertEqual(Set(away.stored), flagged)
        XCTAssertEqual(Set(world.store.chunks.keys), flagged, "the store holds exactly the written chunks")
        XCTAssertTrue(Set(world.store.chunks.keys).isDisjoint(with: world.residentChunks))
    }

    /// Material-pass changes alone never reach the store: the chunks
    /// regenerate when they return.
    func testDoesNotPersistSettleOnlyChunks() throws {
        var world = try StreamedWorld(seed: seed)
        let focus = try XCTUnwrap(fallingWaterCell(world.generator), "band 3 must hold water above an empty cell")
        _ = try world.recenter(on: focus)
        let simulated = try XCTUnwrap(world.simulatedRegion)
        for _ in 0..<30 {
            _ = try world.advance(focus: focus)
        }
        let settled = simulated.positions.filter {
            published(world, $0).cells != world.generator.simulationChunkContent(at: $0).cells
        }
        XCTAssertFalse(settled.isEmpty, "the material pass must have moved something")
        XCTAssertTrue(world.residentChunks.allSatisfy { !world.simulation.isExternallyModified($0) })
        let away = try world.recenter(on: faraway)
        XCTAssertTrue(away.stored.isEmpty)
        XCTAssertEqual(world.store.count, 0)
        _ = try world.recenter(on: focus)
        for position in settled {
            XCTAssertTrue(published(world, position).cells == world.generator.simulationChunkContent(at: position).cells,
                          "\(position) regenerates")
        }
    }

    /// A band-3 water cell with an empty cell below it, so the material pass
    /// moves it on the first ticks. Most cells hold no pocket, so a fixed
    /// position could hold none.
    private func fallingWaterCell(_ generator: StreamedWorldGenerator) -> CellPosition? {
        let span = 256
        let bandTop = StreamedWorldGenerator.bandSpacing * 3
        let bandBottom = bandTop + StreamedWorldGenerator.bandSpacing
        for topDepth in stride(from: bandTop + 1_024, to: bandBottom - 1_024, by: span) {
            for minX in stride(from: 1_024, to: 15_000, by: span) {
                let rect = SimulationCore.CellRect(minX: minX, minY: -1 - (topDepth + span - 1),
                                                   maxX: minX + span - 1, maxY: -1 - topDepth)
                let cells = generator.materials(in: rect)
                for index in span..<cells.count where cells[index] == .water && cells[index - span] == .empty {
                    return CellPosition(x: minX + index % span, y: rect.minY + index / span)
                }
            }
        }
        return nil
    }

    /// Normalization is defensive: writers already clear empty cells. A
    /// hand-built content with a hot empty cell is normalized, and the result
    /// installs.
    func testEvictedContentIsNormalizedAndReinstallable() throws {
        var cells = [Material](repeating: .solid, count: 4_096)
        cells[7] = .empty
        var thermal = [ThermalCellState](repeating: .zero, count: 4_096)
        var velocity = [Int32](repeating: 0, count: 4_096)
        var remainder = [Int32](repeating: 0, count: 4_096)
        thermal[7] = ThermalCellState(temperature: 90)
        velocity[7] = -300
        remainder[7] = 12
        thermal[8] = ThermalCellState(temperature: 40)
        let position = ChunkPosition(x: 12, y: -30)
        let raw = ChunkSnapshot(position: position, cells: cells, thermalStates: thermal, velocityYQ8: velocity,
                                travelRemainderQ8: remainder)
        let normalized = StreamedResidency.normalized(raw)
        XCTAssertEqual(normalized.thermalStates[7], .zero)
        XCTAssertEqual(normalized.velocityYQ8[7], 0)
        XCTAssertEqual(normalized.travelRemainderQ8[7], 0)
        XCTAssertEqual(normalized.thermalStates[8], ThermalCellState(temperature: 40), "occupied cells keep their state")
        XCTAssertEqual(normalized.cells, raw.cells)

        var simulation = try Simulation(seed: 1, streamingWorldRect: StreamedWorld.worldChunks, workers: 1)
        XCTAssertThrowsError(try simulation.installResidentChunk(raw, externallyModified: true))
        try simulation.installResidentChunk(normalized, externallyModified: true)
        XCTAssertTrue(simulation.isExternallyModified(position))
        XCTAssertEqual(simulation.snapshot.chunks.chunk(at: position)?.thermalStates, normalized.thermalStates)

        let clean = StreamedWorldGenerator(seed: DailyWorld.seed).simulationChunkContent(at: position)
        XCTAssertEqual(StreamedResidency.normalized(clean).cellsBuffer.bufferIdentity, clean.cellsBuffer.bufferIdentity,
                      "normal content passes through sharing its buffers")
    }

    /// A built 16 x 16 patch in the spawn room and a dug one in solid rock
    /// near it survive a trip down the guide corridor to depth 30,000 in
    /// 512-row recenters and back: the store keeps their chunks the whole way
    /// and reverts none.
    func testDugAndBuiltPatchesSurviveDeepRoundTrip() throws {
        var world = try StreamedWorld(seed: seed)
        let generator = world.generator
        let spawnX = generator.corridorCenterX(atY: StreamedRun.spawnCenterRowY)
        let start = StreamedRun.focus(forCameraCenter: CellPosition(x: spawnX, y: StreamedRun.spawnCenterRowY))
        _ = try world.recenter(on: start)
        let simulated = Set(StreamedWorld.chunkWindow(around: start, radius: StreamedWorld.simulatedRadius).positions)
        func patch(minX: Int, minDepth: Int) -> [CellPosition] {
            (minDepth..<minDepth + 16).flatMap { depth in
                (minX..<minX + 16).map { CellPosition(x: $0, y: -1 - depth) }
            }
        }
        func isSimulated(_ cells: [CellPosition]) -> Bool {
            cells.allSatisfy { simulated.contains(ChunkPosition(cell: $0)) }
        }
        let built = patch(minX: spawnX - 40, minDepth: 40)
        XCTAssertTrue(built.allSatisfy { generator.material(at: $0) == .empty }, "the spawn room is open there")
        XCTAssertTrue(isSimulated(built))
        // A dug patch whose one-cell rim is rock too, so nothing flows in.
        var found: [CellPosition]?
        search: for minDepth in stride(from: 80, through: 400, by: 8) {
            for minX in stride(from: spawnX - 240, through: spawnX + 224, by: 8) {
                let rim = SimulationCore.CellRect(minX: minX - 1, minY: -1 - (minDepth + 16),
                                                  maxX: minX + 16, maxY: -minDepth)
                let cells = patch(minX: minX, minDepth: minDepth)
                if isSimulated(cells), generator.materials(in: rim).allSatisfy({ $0 == .solid }) {
                    found = cells
                    break search
                }
            }
        }
        let dug = try XCTUnwrap(found, "a solid 18 x 18 window in the simulated region near the spawn")
        // Tick 1 is exempt from the command budget.
        let tick = world.currentTick + 1
        XCTAssertEqual(tick, 1)
        for cell in built {
            try world.enqueue(SimulationCommand(tick: tick, position: cell, material: .solid))
        }
        for cell in dug {
            try world.enqueue(SimulationCommand(tick: tick, position: cell, material: .empty))
        }
        _ = try world.advance(focus: start)
        func assertPatches(_ step: String, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(built.allSatisfy { world.simulation.material(at: $0) == .solid }, "built, \(step)",
                          file: file, line: line)
            XCTAssertTrue(dug.allSatisfy { world.simulation.material(at: $0) == .empty }, "dug, \(step)",
                          file: file, line: line)
        }
        assertPatches("after the writes")
        let patchChunks = Set((built + dug).map { ChunkPosition(cell: $0) })

        let depths = Array(stride(from: 512, through: 30_000, by: 512))
        for depth in depths {
            let y = -1 - depth
            _ = try world.recenter(on: StreamedRun.focus(forCameraCenter: CellPosition(
                x: generator.corridorCenterX(atY: y), y: y)))
        }
        XCTAssertTrue(patchChunks.allSatisfy { world.store.chunk(at: $0) != nil }, "stored at the deepest point")
        let storedAtDeepest = world.store.count
        for depth in depths.reversed().dropFirst() {
            let y = -1 - depth
            _ = try world.recenter(on: StreamedRun.focus(forCameraCenter: CellPosition(
                x: generator.corridorCenterX(atY: y), y: y)))
        }
        _ = try world.recenter(on: start)
        assertPatches("back at the spawn")
        XCTAssertEqual(world.store.revertedCount, 0)
        print("DEEP-ROUND-TRIP seed=\(seed) patchChunks=\(patchChunks.count) storedAtDeepest=\(storedAtDeepest) "
              + "storedBack=\(world.store.count) reverted=\(world.store.revertedCount)")
    }

    // MARK: - Store bound

    private func ceilings(storedChunks: Int) -> StreamedWorld.Ceilings {
        StreamedWorld.Ceilings(generationChunks: StreamedWorld.maxResidentGenerationChunks,
                               simulationChunks: StreamedWorld.maxResidentSimulationChunks,
                               cells: StreamedWorld.maxResidentCells, storedChunks: storedChunks)
    }

    private func centerCell(_ chunk: ChunkPosition) -> CellPosition {
        CellPosition(x: chunk.x * 64 + 32, y: chunk.y * 64 + 32)
    }

    /// Queues for the next tick a paint of `cell` with a material other than its own.
    private func paintDifferently(_ world: inout StreamedWorld, at cell: CellPosition) throws {
        let material: Material = world.simulation.material(at: cell) == .solid ? .empty : .solid
        try world.enqueue(SimulationCommand(tick: world.currentTick + 1, position: cell, material: material))
    }

    /// A step at a full store that stores one chunk and installs another
    /// from the store reverts nothing: the revert runs after the installs.
    func testRevertRunsAfterInstalls() throws {
        var world = try StreamedWorld(seed: seed, installBudgetPerTick: StreamedWorld.maxInstallsPerTick,
                                      ceilings: ceilings(storedChunks: 1), workers: 1)
        let homeChunk = ChunkPosition(cell: home)
        let farawayChunk = ChunkPosition(cell: faraway)
        let returning = ChunkPosition(x: homeChunk.x - 3, y: homeChunk.y)
        let leaving = ChunkPosition(x: farawayChunk.x + 3, y: farawayChunk.y)
        _ = try world.recenter(on: home)
        try paintDifferently(&world, at: centerCell(returning))
        _ = try world.advance(focus: home)
        let away = try world.recenter(on: faraway)
        XCTAssertEqual(away.stored, [returning])
        try paintDifferently(&world, at: centerCell(leaving))
        _ = try world.advance(focus: faraway)
        XCTAssertEqual(world.store.count, world.store.bound, "the store is full before the step")

        let back = try world.recenter(on: home)
        XCTAssertEqual(back.stored, [leaving])
        XCTAssertEqual(back.installedFromStore, [returning])
        XCTAssertEqual(back.stats.revertedModifiedChunks, 0, "the install made room before the revert ran")
        XCTAssertEqual(world.store.order, [leaving])
        XCTAssertTrue(world.simulation.isExternallyModified(returning))
    }

    /// An eviction past the bound forgets the stored chunk farthest from the
    /// focus; it returns regenerated and unflagged, and the stats count it.
    func testOverflowingEvictionRevertsAndReinstallRegenerates() throws {
        var world = try StreamedWorld(seed: seed, installBudgetPerTick: StreamedWorld.maxInstallsPerTick,
                                      ceilings: ceilings(storedChunks: 1), workers: 1)
        let homeChunk = ChunkPosition(cell: home)
        let farawayChunk = ChunkPosition(cell: faraway)
        // Stored first in (y, x) eviction order, and nearer to the faraway focus.
        let kept = ChunkPosition(x: homeChunk.x, y: homeChunk.y - 3)
        let reverted = ChunkPosition(x: homeChunk.x, y: homeChunk.y + 3)
        XCTAssertGreaterThan(abs(reverted.y - farawayChunk.y), abs(kept.y - farawayChunk.y))
        XCTAssertGreaterThan(abs(reverted.y - farawayChunk.y), abs(reverted.x - farawayChunk.x))
        _ = try world.recenter(on: home)
        let generated = world.generator.simulationChunkContent(at: reverted)
        try paintDifferently(&world, at: centerCell(kept))
        try paintDifferently(&world, at: centerCell(reverted))
        _ = try world.advance(focus: home)
        XCTAssertNotEqual(published(world, reverted).cells, generated.cells, "the paint changed the chunk")

        let away = try world.recenter(on: faraway)
        XCTAssertEqual(away.stored, [kept, reverted])
        XCTAssertEqual(away.stats.storedModifiedChunks, 1)
        XCTAssertEqual(away.stats.revertedModifiedChunks, 1)
        XCTAssertEqual(world.store.order, [kept])
        XCTAssertNil(world.store.chunk(at: reverted))

        let back = try world.recenter(on: home)
        XCTAssertEqual(back.installedFromStore, [kept])
        XCTAssertTrue(back.installed.contains(reverted))
        XCTAssertTrue(world.simulation.isExternallyModified(kept))
        XCTAssertFalse(world.simulation.isExternallyModified(reverted), "a reverted chunk installs unflagged")
        assertSameContent(published(world, reverted), generated, "reverted chunk vs generation")
        XCTAssertEqual(back.stats.revertedModifiedChunks, 1)
        XCTAssertEqual(world.store.count, 0)
    }
}
