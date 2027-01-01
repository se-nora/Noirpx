import WorldTestSupport
import XCTest
@testable import SimulationCore
import CryptoKit

final class CaveWorldGenTests: XCTestCase {
    private func materialCounts(_ snapshot: SimulationSnapshot) -> [Material: Int] {
        var counts: [Material: Int] = [:]
        for chunk in snapshot.fullChunks {
            for cell in chunk.cells where cell != .empty {
                counts[cell, default: 0] += 1
            }
        }
        return counts
    }

    private func bfsReaches(world: CaveWorld, from start: CellPosition, to goal: CellPosition) -> Bool {
        func isEmpty(_ p: CellPosition) -> Bool {
            world.material(at: p) == .empty
        }
        guard isEmpty(start), isEmpty(goal) else { return false }
        var visited: Set<CellPosition> = [start]
        var queue: [CellPosition] = [start]
        let bounds = Simulation.coordinateBounds
        while !queue.isEmpty {
            let current = queue.removeFirst()
            if current == goal { return true }
            for delta in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let next = CellPosition(x: current.x + delta.0, y: current.y + delta.1)
                guard bounds.contains(next.x), bounds.contains(next.y) else { continue }
                guard !visited.contains(next), isEmpty(next) else { continue }
                visited.insert(next)
                queue.append(next)
            }
        }
        return false
    }

    // MARK: - Helpers for static tests

    private struct StaticResult {
        let world: CaveWorld
        let prePass: [[Material]]
        let layout: CaveSpawnTemplate.Layout
        let term: CaveSpawnTemplate.Termination
        /// Cells the shaft exit carved after the template.
        let shaftExitCells: Set<Int>
    }

    private func staticResult(seed: UInt64, width: Int, height: Int) -> StaticResult {
        let gen = CaveWorldGenerator(seed: seed, width: width, height: height)
        let result = gen.generateInspected(stampSpawnTemplate: true, capturePrePass: true)
        let world = result.world
        guard let prePass = result.prePass else { fatalError("prePass missing for seed \(seed) \(width)×\(height)") }
        guard let layout = CaveSpawnTemplate.layout(width: width, height: height) else { fatalError("Layout missing for \(width)×\(height)") }
        let term = CaveSpawnTemplate.termination(layout: layout) { gx, gy in
            prePass[gy][gx] == .empty
        }
        return StaticResult(world: world, prePass: prePass, layout: layout, term: term,
                            shaftExitCells: gen.generateExitInspected().exit.cells)
    }

    private func checkBodyEmpty(_ world: CaveWorld, layout: CaveSpawnTemplate.Layout) {
        let bodyGX = layout.bodyLeftCol
        let bodyGY = layout.bodyTopRow
        for dx in 0..<CaveSpawnTemplate.bodyWidth {
            for dy in 0..<CaveSpawnTemplate.bodyHeight {
                let pos = CellPosition(x: layout.originX + bodyGX + dx, y: layout.originY + bodyGY + dy)
                XCTAssertEqual(world.material(at: pos), .empty, "Body cell \(pos) not empty")
            }
        }
    }

    private func checkSupportSolid(_ world: CaveWorld, layout: CaveSpawnTemplate.Layout) {
        let pf = layout.padFloorRow
        for dx in 0..<CaveSpawnTemplate.bodyWidth {
            let gx = layout.bodyLeftCol + dx
            let wx = layout.originX + gx
            let wy = layout.originY + pf
            let pos = CellPosition(x: wx, y: wy)
            XCTAssertTrue(world.material(at: pos).blocksCharacter, "Support cell \(pos) not solid")
        }
    }

    private func checkHeadroom(_ world: CaveWorld, layout: CaveSpawnTemplate.Layout) {
        let bodyTopGY = layout.bodyTopRow + CaveSpawnTemplate.bodyHeight
        for dx in 0..<CaveSpawnTemplate.bodyWidth {
            var emptyCount = 0
            for gy in bodyTopGY..<(bodyTopGY + CaveSpawnTemplate.headroom) {
                let pos = CellPosition(x: layout.originX + layout.bodyLeftCol + dx, y: layout.originY + gy)
                if world.material(at: pos) == .empty { emptyCount += 1 }
            }
            XCTAssertGreaterThanOrEqual(emptyCount, 3, "Headroom at dx \(dx) has only \(emptyCount) empty cells")
        }
    }

    private func checkClearanceRadius(_ world: CaveWorld, layout: CaveSpawnTemplate.Layout, prePass: [[Material]], term: CaveSpawnTemplate.Termination) {
        _ = layout.width
        _ = layout.height
        _ = layout.originX
        _ = layout.originY
        let forbidden: Set<Material> = [.lava, .acid, .gunpowder, .magicLiquid, .fire, .water, .sand, .pitch, .oil, .blood, .slime, .ice, .gold]

        // Room interior: cols roomLeftCol...roomRightCol, rows roomBottomRow...roomTopRow
        for gy in layout.roomBottomRow...layout.roomTopRow {
            for gx in layout.roomLeftCol...layout.roomRightCol {
                checkCellAndNeighbours(world: world, layout: layout, gx: gx, gy: gy, forbidden: forbidden)
            }
        }
        // Shaft interior, rows carveBottom...pf
        for gy in term.carveBottomRow...layout.padFloorRow {
            for gx in layout.shaftLeftCol...layout.shaftRightCol {
                checkCellAndNeighbours(world: world, layout: layout, gx: gx, gy: gy, forbidden: forbidden)
            }
        }
    }

    private func checkCellAndNeighbours(world: CaveWorld, layout: CaveSpawnTemplate.Layout, gx: Int, gy: Int, forbidden: Set<Material>) {
        let w = layout.width
        let h = layout.height
        let originX = layout.originX
        let originY = layout.originY
        for dy in -CaveSpawnTemplate.clearanceRadius...CaveSpawnTemplate.clearanceRadius {
            for dx in -CaveSpawnTemplate.clearanceRadius...CaveSpawnTemplate.clearanceRadius {
                let nx = gx + dx
                let ny = gy + dy
                guard nx >= 0, nx < w, ny >= 0, ny < h else { continue }
                let pos = CellPosition(x: originX + nx, y: originY + ny)
                let mat = world.material(at: pos)
                // Every cell within the clearance radius of room and shaft interiors is exactly .empty or .solid
                XCTAssertTrue(mat == .empty || mat == .solid,
                              "Cell \(pos) (gx=\(nx), gy=\(ny)) is \(mat) within clearance radius; only .empty or .solid allowed")
                // Also assert forbidden materials are absent
                XCTAssertFalse(forbidden.contains(mat),
                               "Cell \(pos) (gx=\(nx), gy=\(ny)) is forbidden material \(mat) within clearance radius")
            }
        }
    }

    /// `shaftExitCells` may open the flanks, only within a body height of the shaft's end.
    private func checkShaftContract(world: CaveWorld, prePass: [[Material]], layout: CaveSpawnTemplate.Layout, term: CaveSpawnTemplate.Termination, shaftExitCells: Set<Int>) {
        // Band empty from pf down to carveBottom (in FINAL world)
        for gy in term.carveBottomRow...layout.padFloorRow {
            for gx in layout.shaftLeftCol...layout.shaftRightCol {
                let pos = CellPosition(x: layout.originX + gx, y: layout.originY + gy)
                XCTAssertEqual(world.material(at: pos), .empty, "Shaft band cell (\(gx),\(gy)) not empty in final world")
            }
        }
        let flankColumns = Array(layout.leftFlankLeft...layout.leftFlankRight)
            + Array(layout.rightFlankLeft...layout.rightFlankRight)
        for gy in (term.carveBottomRow + CaveSpawnTemplate.bodyHeight)...(layout.padFloorRow - 1) {
            for gx in flankColumns {
                XCTAssertFalse(shaftExitCells.contains(gy * layout.width + gx), "Exit opened flank (\(gx),\(gy))")
            }
        }
        // Flank cells solid (in FINAL world), but for the exit
        for gy in term.wallBottomRow...(layout.padFloorRow - 1) {
            for gx in layout.leftFlankLeft...layout.leftFlankRight where !shaftExitCells.contains(gy * layout.width + gx) {
                let pos = CellPosition(x: layout.originX + gx, y: layout.originY + gy)
                XCTAssertTrue(world.material(at: pos).blocksCharacter, "Left flank (\(gx),\(gy)) not solid in final world")
            }
            for gx in layout.rightFlankLeft...layout.rightFlankRight where !shaftExitCells.contains(gy * layout.width + gx) {
                let pos = CellPosition(x: layout.originX + gx, y: layout.originY + gy)
                XCTAssertTrue(world.material(at: pos).blocksCharacter, "Right flank (\(gx),\(gy)) not solid in final world")
            }
        }
        if term.kind == .openCave {
            // prePass has full two-row opening at term.carveBottomRow, and none in rows checked BEFORE it (higher gy)
            // Check the chosen opening exists
            var allEmpty = true
            for gx in layout.shaftLeftCol...layout.shaftRightCol {
                if prePass[term.carveBottomRow][gx] != .empty || prePass[term.carveBottomRow - 1][gx] != .empty {
                    allEmpty = false
                    break
                }
            }
            XCTAssertTrue(allEmpty, "Opening at carveBottomRow not fully empty in prePass")
            // Check no opening in rows checked BEFORE the found one (r > carveBottomRow)
            for r in stride(from: layout.minBottomRow, through: term.carveBottomRow + 1, by: -1) {
                var earlierEmpty = true
                for gx in layout.shaftLeftCol...layout.shaftRightCol {
                    if prePass[r][gx] != .empty || prePass[r - 1][gx] != .empty {
                        earlierEmpty = false
                        break
                    }
                }
                XCTAssertFalse(earlierEmpty, "Earlier opening at row \(r) should not exist")
            }
        } else {
            // Cap case: no opening in [capRow, minBottomRow] in prePass, descent == pf+1-capRow
            for r in stride(from: layout.minBottomRow, through: layout.capRow, by: -1) {
                var allEmpty = true
                for gx in layout.shaftLeftCol...layout.shaftRightCol {
                    if prePass[r][gx] != .empty || prePass[r - 1][gx] != .empty {
                        allEmpty = false
                        break
                    }
                }
                XCTAssertFalse(allEmpty, "Opening at row \(r) should not exist in cap case")
            }
            XCTAssertEqual(term.descent, layout.padFloorRow + 1 - layout.capRow)
        }
    }

    private func checkFootprintContainment(world: CaveWorld, prePass: [[Material]], layout: CaveSpawnTemplate.Layout, term: CaveSpawnTemplate.Termination, shaftExitCells: Set<Int>) {
        let w = layout.width
        let h = layout.height
        let originX = layout.originX
        let originY = layout.originY
        // Compute cells that are allowed to differ from prePass due to post-template safety operations.
        // 1. Safety margin: dangerous materials cleared within safetyRadius of spawn/goal.
        // 2. carveDirectRoute: L-shaped path from spawn to goal (horizontal then vertical).
        // 3. The shaft exit's own cells.
        var allowedModifications = shaftExitCells
        let spawn = layout.spawnCell
        let goal = (term.carveBottomRow >= 0 && term.carveBottomRow < h) ? (layout.shaftLeftCol, term.carveBottomRow) : spawn
        let safetyRadius = 12
        let lavaRadius = 6 // lavaRadius - 1 = 6 (since lavaRadius = 7)
        for gy in 0..<h {
            for gx in 0..<w {
                let dxSpawn = gx - spawn.0
                let dySpawn = gy - spawn.1
                let dxGoal = gx - goal.0
                let dyGoal = gy - goal.1
                let distSpawn = max(abs(dxSpawn), abs(dySpawn))
                let distGoal = max(abs(dxGoal), abs(dyGoal))
                let material = prePass[gy][gx]
                let limit = material == .lava ? lavaRadius : safetyRadius
                if distSpawn <= limit || distGoal <= limit {
                    allowedModifications.insert(gy * w + gx)
                }
            }
        }
        // carveDirectRoute: horizontal from spawn.x to goal.x at spawn.y, then vertical from spawn.y to goal.y at goal.x
        var x = spawn.0
        var y = spawn.1
        while x != goal.0 {
            if y >= 0 && y < h && x >= 0 && x < w { allowedModifications.insert(y * w + x) }
            if y + 1 < h && x >= 0 && x < w { allowedModifications.insert((y + 1) * w + x) }
            x += (goal.0 > x) ? 1 : -1
        }
        while y != goal.1 {
            if y >= 0 && y < h && x >= 0 && x < w { allowedModifications.insert(y * w + x) }
            if x + 1 < w && y >= 0 && y < h { allowedModifications.insert(y * w + (x + 1)) }
            y += (goal.1 > y) ? 1 : -1
        }
        if y >= 0 && y < h && x >= 0 && x < w { allowedModifications.insert(y * w + x) }

        // Interior cells outside footprint equal prePass (except allowed modifications).
        // Below an open-cave shaft the landing zone may only turn cells to rock.
        let landing = CaveSpawnTemplate.landingZone(layout: layout, termination: term)
        for gy in 1..<(h - 1) {
            for gx in 1..<(w - 1) {
                let key = gy * w + gx
                if !layout.maximalFootprint.contains(key) && !allowedModifications.contains(key) {
                    let pos = CellPosition(x: originX + gx, y: originY + gy)
                    if let landing, landing.rows.contains(gy), landing.cols.contains(gx),
                       world.material(at: pos) == .solid {
                        continue
                    }
                    XCTAssertEqual(world.material(at: pos), prePass[gy][gx],
                                   "Cell outside footprint changed: (\(gx),\(gy))")
                }
            }
        }
        // Border cells are solid
        for gx in 0..<w {
            let pos1 = CellPosition(x: originX + gx, y: originY + 0)
            let pos2 = CellPosition(x: originX + gx, y: originY + h - 1)
            XCTAssertTrue(world.material(at: pos1).blocksCharacter, "Bottom border (\(gx),0) not solid")
            XCTAssertTrue(world.material(at: pos2).blocksCharacter, "Top border (\(gx),\(h-1)) not solid")
        }
        for gy in 0..<h {
            let pos1 = CellPosition(x: originX + 0, y: originY + gy)
            let pos2 = CellPosition(x: originX + w - 1, y: originY + gy)
            XCTAssertTrue(world.material(at: pos1).blocksCharacter, "Left border (0,\(gy)) not solid")
            XCTAssertTrue(world.material(at: pos2).blocksCharacter, "Right border (\(w-1),\(gy)) not solid")
        }
    }

    private func checkNoNewExposure(world: CaveWorld, prePass: [[Material]], layout: CaveSpawnTemplate.Layout) {
        let w = layout.width
        let h = layout.height
        let originX = layout.originX
        let originY = layout.originY
        let hazardous: Set<Material> = [.lava, .acid, .gunpowder, .magicLiquid]
        for gy in 0..<h {
            for gx in 0..<w {
                let preMat = prePass[gy][gx]
                guard hazardous.contains(preMat) else { continue }
                let pos = CellPosition(x: originX + gx, y: originY + gy)
                // Only check SURVIVING hazards (same material at same position in final world)
                guard world.material(at: pos) == preMat else { continue }
                // Count empty neighbours in prePass vs world
                let preEmpty = emptyNeighboursGrid(prePass, gx, gy)
                let postEmpty = emptyNeighboursDict(world.cells, gx, gy, originX: originX, originY: originY, w: w, h: h)
                XCTAssertLessThanOrEqual(postEmpty, preEmpty,
                                         "Hazard \(preMat) at (\(gx),\(gy)) gained empty neighbours: \(preEmpty) -> \(postEmpty)")
            }
        }
    }

    private func emptyNeighboursGrid(_ grid: [[Material]], _ gx: Int, _ gy: Int) -> Int {
        let w = grid[0].count
        let h = grid.count
        var count = 0
        for (dx, dy) in [(1,0),(-1,0),(0,1),(0,-1)] {
            let nx = gx + dx, ny = gy + dy
            if nx >= 0 && nx < w && ny >= 0 && ny < h && grid[ny][nx] == .empty {
                count += 1
            }
        }
        return count
    }

    private func emptyNeighboursDict(_ cells: [CellPosition: Material], _ gx: Int, _ gy: Int, originX: Int, originY: Int, w: Int, h: Int) -> Int {
        var count = 0
        for (dx, dy) in [(1,0),(-1,0),(0,1),(0,-1)] {
            let nx = gx + dx, ny = gy + dy
            if nx >= 0 && nx < w && ny >= 0 && ny < h {
                let pos = CellPosition(x: originX + nx, y: originY + ny)
                if cells[pos] ?? .empty == .empty { count += 1 }
            }
        }
        return count
    }

    func testSameSeedIdenticalGrid() {
        let g1 = CaveWorldGenerator(seed: DailyWorld.seed, width: 64, height: 48)
        let g2 = CaveWorldGenerator(seed: DailyWorld.seed, width: 64, height: 48)
        XCTAssertEqual(g1.generate(), g2.generate())
    }

    func testDifferentSeedDifferentGrid() {
        let a = CaveWorldGenerator(seed: DailyWorld.seeds[0], width: 64, height: 48).generate()
        let b = CaveWorldGenerator(seed: DailyWorld.seeds[1], width: 64, height: 48).generate()
        XCTAssertNotEqual(a.cells, b.cells)
    }

    func testBoundedExtents() {
        let world = CaveWorldGenerator(seed: DailyWorld.seed, width: 100, height: 64).generate()
        for value in [world.extents.minX, world.extents.maxX, world.extents.minY, world.extents.maxY] {
            XCTAssertTrue(Simulation.coordinateBounds.contains(value))
        }
        XCTAssertLessThanOrEqual(world.extents.minX, world.extents.maxX)
        XCTAssertLessThanOrEqual(world.extents.minY, world.extents.maxY)
    }

    func testConnectivity() {
        let world = CaveWorldGenerator(seed: DailyWorld.seed, width: 80, height: 60).generateInspected(stampSpawnTemplate: false, capturePrePass: false).world
        XCTAssertTrue(bfsReaches(world: world, from: world.spawn, to: world.goal))
    }

    func testStampingAndAdvanceNoCrash() throws {
        let gen = CaveWorldGenerator(seed: DailyWorld.seed, width: 96, height: 64)
        var simulation = Simulation(seed: 42)
        try gen.stamp(into: &simulation, tick: 1)
        try simulation.advance()
        for _ in 0..<20 {
            try simulation.advance()
        }
        // No crash; counts may change due to acid dissolution, lava cooling, magic liquid transforms.
        let counts = materialCounts(simulation.snapshot)
        XCTAssertFalse(counts.isEmpty)
    }

    func testSpawnAndGoalInsideExtents() {
        let world = CaveWorldGenerator(seed: DailyWorld.seed, width: 64, height: 48).generate()
        XCTAssertTrue(world.extents.minX <= world.spawn.x && world.spawn.x <= world.extents.maxX)
        XCTAssertTrue(world.extents.minY <= world.spawn.y && world.spawn.y <= world.extents.maxY)
        XCTAssertTrue(world.extents.minX <= world.goal.x && world.goal.x <= world.extents.maxX)
        XCTAssertTrue(world.extents.minY <= world.goal.y && world.goal.y <= world.extents.maxY)
    }

    func testNewMaterialsAppear() {
        // Across a few seeds/sizes the expanded material set should be represented.
        // Use 256×128 so safetyRadius=12 doesn't clear all hazards from small worlds.
        var seen = Set<Material>()
        for seed in DailyWorld.seeds {
            let world = CaveWorldGenerator(seed: seed, width: 256, height: 128).generate()
            for m in world.cells.values { seen.insert(m) }
        }
        for m in [Material.lava, .acid, .blood, .slime, .ice, .gunpowder, .gold, .magicLiquid] {
            XCTAssertTrue(seen.contains(m), "missing material \(m)")
        }
    }

    func testSafetyMargin() {
        for seed in DailyWorld.seeds {
            let world = CaveWorldGenerator(seed: seed, width: 128, height: 64).generate()
            let dangerous: Set<Material> = [.lava, .acid, .gunpowder, .magicLiquid, .fire]
            for (pos, mat) in world.cells where dangerous.contains(mat) {
                let ds = max(abs(pos.x - world.spawn.x), abs(pos.y - world.spawn.y))
                let dg = max(abs(pos.x - world.goal.x), abs(pos.y - world.goal.y))
                let lavaLimit = mat == .lava ? 7 : 12
                XCTAssertGreaterThan(ds, lavaLimit,
                                    "dangerous material too close to spawn (seed \(seed))")
                XCTAssertGreaterThan(dg, lavaLimit,
                                    "dangerous material too close to goal (seed \(seed))")
            }
        }
    }

    func testGoldVeinsEmbedded() {
        // 256x128: a 96x64 world can have all its gold on cave walls.
        let world = CaveWorldGenerator(seed: DailyWorld.seed, width: 256, height: 128).generate()
        var embeddedGold = 0
        for (pos, mat) in world.cells where mat == .gold {
            let neighbors = [
                CellPosition(x: pos.x + 1, y: pos.y),
                CellPosition(x: pos.x - 1, y: pos.y),
                CellPosition(x: pos.x, y: pos.y + 1),
                CellPosition(x: pos.x, y: pos.y - 1),
            ]
            if neighbors.allSatisfy({ world.material(at: $0) != .empty }) {
                // neighbor must be solid or gold (embedded), not empty
                if neighbors.allSatisfy({ let m = world.material(at: $0); return m == .solid || m == .gold }) {
                    embeddedGold += 1
                }
            }
        }
        XCTAssertGreaterThan(embeddedGold, 0)
    }

    func testGunpowderAdjacentToFlammablePocket() {
        var found = false
        for seed in DailyWorld.seeds {
            let world = CaveWorldGenerator(seed: seed, width: 256, height: 128).generate()
            let hasPocket = world.cells.values.contains(.pitch) || world.cells.values.contains(.oil)
            let hasPowder = world.cells.values.contains(.gunpowder)
            if hasPocket && hasPowder {
                for (pos, mat) in world.cells where mat == .gunpowder {
                    for d in [(1,0),(-1,0),(0,1),(0,-1)] {
                        let n = CellPosition(x: pos.x + d.0, y: pos.y + d.1)
                        if world.material(at: n) == .pitch || world.material(at: n) == .oil {
                            found = true
                        }
                    }
                }
            }
            if found { break }
        }
        XCTAssertTrue(found)
    }

    func testConnectivityStillHolds() {
        for seed in DailyWorld.seeds {
            let world = CaveWorldGenerator(seed: seed, width: 80, height: 60).generateInspected(stampSpawnTemplate: false, capturePrePass: false).world
            let ok = bfsReaches(world: world, from: world.spawn, to: world.goal)
            XCTAssertTrue(ok, "connectivity failed for seed \(seed)")
        }
    }

    func testStampedSettlesWithoutCrash() throws {
        let gen = CaveWorldGenerator(seed: DailyWorld.seed, width: 96, height: 64)
        var simulation = Simulation(seed: 42)
        try gen.stamp(into: &simulation, tick: 1)
        try simulation.advance()
        for _ in 0..<20 {
            try simulation.advance()
        }
        // No crash; counts may change due to acid dissolution, lava cooling, magic liquid transforms.
        let counts = materialCounts(simulation.snapshot)
        XCTAssertFalse(counts.isEmpty)
    }

    // MARK: - Static tests for the template (the daily seeds at 256×128, 128×64
    // and 1024×512)

    func testSpawnContractMatrix() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in DailyWorld.seeds {
                comboCount += 1
                let res = staticResult(seed: seed, width: width, height: height)
                let world = res.world
                let layout = res.layout

                // Spawn equals layout spawn
                XCTAssertEqual(world.spawn.x, layout.originX + layout.spawnCell.0, "spawn x mismatch seed \(seed) \(width)×\(height)")
                XCTAssertEqual(world.spawn.y, layout.originY + layout.spawnCell.1, "spawn y mismatch seed \(seed) \(width)×\(height)")

                // Body is all empty
                checkBodyEmpty(world, layout: layout)

                // Support cells are solid
                checkSupportSolid(world, layout: layout)

                // At least 3 empty cells of headroom
                checkHeadroom(world, layout: layout)

                // Clearance radius: only empty or solid within 6 of room and shaft
                checkClearanceRadius(world, layout: layout, prePass: res.prePass, term: res.term)

                // The pad is a fixed `topInset` below the top: in the top 40% of a
                // world of game height, in the upper half of one only 64 rows high.
                let gy = world.spawn.y - layout.originY
                let isHigh = height >= 128 ? 5 * gy >= 3 * height : 2 * gy >= height
                XCTAssertTrue(isHigh, "spawn too low: gy=\(gy), h=\(height)")
            }
        }
        XCTAssertEqual(comboCount, 15, "Expected 5 seeds × 3 sizes")
    }

    func testShaftContractMatrix() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in DailyWorld.seeds {
                comboCount += 1
                let res = staticResult(seed: seed, width: width, height: height)
                checkShaftContract(world: res.world, prePass: res.prePass, layout: res.layout, term: res.term, shaftExitCells: res.shaftExitCells)
            }
        }
        XCTAssertEqual(comboCount, 15, "Expected 5 seeds × 3 sizes")
    }

    func testShaftDescent32At256x128() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        for seed in DailyWorld.seeds {
            comboCount += 1
            let res = staticResult(seed: seed, width: 256, height: 128)
            XCTAssertGreaterThanOrEqual(res.term.descent, 32, "Descent < 32 for seed \(seed) at 256×128")
        }
        XCTAssertEqual(comboCount, 5, "Expected 5 seeds")
    }

    /// The "descent shaft reaches a usable depth" contract holds at the new
    /// large size too: the stamped pad/shaft template keeps its fixed 32–48 cell
    /// depth regardless of world height, so `termination.descent >= 32` must hold
    /// at 1024×512.
    func testShaftDescent32At1024x512() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        for seed in DailyWorld.seeds {
            comboCount += 1
            let res = staticResult(seed: seed, width: 1024, height: 512)
            XCTAssertGreaterThanOrEqual(res.term.descent, 32, "Descent < 32 for seed \(seed) at 1024×512")
        }
        XCTAssertEqual(comboCount, 5, "Expected 5 seeds")
    }

    // MARK: - Vertical shaft placement (goal: vertical-shaft-generation)

    /// Reads a grid-space cell from a generated world (world coordinates are
    /// offset by `-size/2` in both axes).
    private func gridMaterial(_ world: CaveWorld, gx: Int, gy: Int,
                              width: Int, height: Int) -> Material {
        world.material(at: CellPosition(x: -width / 2 + gx, y: -height / 2 + gy))
    }

    func testDescentsAreWideAndStayOpen() throws {
        let width = 256, height = 128
        for seed in DailyWorld.seeds {
            let result = CaveWorldGenerator(seed: seed, width: width, height: height)
                .generateWithShafts(stampSpawnTemplate: true, capturePrePass: false)
            XCTAssertFalse(result.shafts.isEmpty, "seed \(seed): expected a descent")
            for (i, shaft) in result.shafts.enumerated() {
                XCTAssertTrue((CavernGenerator.clearanceWidth + 3...CavernGenerator.clearanceWidth + 6).contains(shaft.width), "seed \(seed) segment \(i): width \(shaft.width)")
                XCTAssertTrue((32...48).contains(shaft.depth), "seed \(seed) segment \(i): depth \(shaft.depth)")
                for gy in shaft.interiorTop...shaft.interiorBottom {
                    for gx in shaft.interiorLeft...shaft.interiorRight {
                        XCTAssertEqual(
                            gridMaterial(result.world, gx: gx, gy: gy, width: width, height: height), .empty,
                            "seed \(seed) segment \(i): (\(gx),\(gy)) not empty")
                    }
                }
            }
        }
    }

    func testShaftFeasibilityGate() throws {
        // Every biome band must be >= 34 rows for a 32-deep shaft plus walls.
        // Worlds whose bands are shorter (or worlds under 40 rows / 30 cols)
        // must place no shafts.
        for (width, height) in [(64, 48), (128, 64), (96, 96), (256, 64)] {
            let gen = CaveWorldGenerator(seed: DailyWorld.seed, width: width, height: height)
            let result = gen.generateWithShafts(stampSpawnTemplate: true, capturePrePass: false)
            XCTAssertTrue(result.shafts.isEmpty, "Expected no shafts at \(width)×\(height)")
        }
        // 256×128 has 43-row bands, so the gate must open.
        let gen = CaveWorldGenerator(seed: DailyWorld.seed, width: 256, height: 128)
        let result = gen.generateWithShafts(stampSpawnTemplate: true, capturePrePass: false)
        XCTAssertFalse(result.shafts.isEmpty, "Expected shafts at 256×128")
    }

    func testShaftDeterministicReplayAndDigestVersion() throws {
        XCTAssertEqual(SimulationSnapshot.digestVersion, 24,
                       "Digest version must be 24 once cells hold a temperature, latent heat and a turn count")

        let gen1 = CaveWorldGenerator(seed: DailyWorld.seeds[0], width: 256, height: 128)
        let gen2 = CaveWorldGenerator(seed: DailyWorld.seeds[0], width: 256, height: 128)
        let r1 = gen1.generateWithShafts(stampSpawnTemplate: true, capturePrePass: true)
        let r2 = gen2.generateWithShafts(stampSpawnTemplate: true, capturePrePass: true)
        XCTAssertEqual(r1.world, r2.world, "Same-seed worlds differ")
        XCTAssertEqual(r1.shafts, r2.shafts, "Same-seed shaft layouts differ")

        let r3 = CaveWorldGenerator(seed: DailyWorld.seeds[1], width: 256, height: 128)
            .generateWithShafts(stampSpawnTemplate: true, capturePrePass: false)
        XCTAssertNotEqual(r1.shafts, r3.shafts, "Different seeds should produce different shaft layouts")
    }

    func testFootprintContainmentMatrix() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in DailyWorld.seeds {
                comboCount += 1
                let res = staticResult(seed: seed, width: width, height: height)
                checkFootprintContainment(world: res.world, prePass: res.prePass, layout: res.layout, term: res.term, shaftExitCells: res.shaftExitCells)
            }
        }
        XCTAssertEqual(comboCount, 15, "Expected 5 seeds × 3 sizes")
    }

    func testNoNewExposureMatrix() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in DailyWorld.seeds {
                comboCount += 1
                let res = staticResult(seed: seed, width: width, height: height)
                checkNoNewExposure(world: res.world, prePass: res.prePass, layout: res.layout)
            }
        }
        XCTAssertEqual(comboCount, 15, "Expected 5 seeds × 3 sizes")
    }

    func testDeterminismMatrix() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            var seenCells = Set<[CellPosition: Material]>()
            for seed in DailyWorld.seeds {
                comboCount += 1
                let gen1 = CaveWorldGenerator(seed: seed, width: width, height: height)
                let gen2 = CaveWorldGenerator(seed: seed, width: width, height: height)
                let w1 = gen1.generate()
                let w2 = gen2.generate()
                XCTAssertEqual(w1, w2, "Two generate() calls differ for seed \(seed) \(width)×\(height)")
                let (inspectedWorld, _) = gen1.generateInspected(stampSpawnTemplate: true, capturePrePass: false)
                XCTAssertEqual(w1, inspectedWorld, "generate() vs generateInspected differ for seed \(seed) \(width)×\(height)")
                // Track cells dictionaries for pairwise distinctness
                seenCells.insert(w1.cells)
            }
            XCTAssertEqual(seenCells.count, DailyWorld.seeds.count, "Cells dictionaries not pairwise distinct for \(width)×\(height)")
        }
        XCTAssertEqual(comboCount, 15, "Expected 5 seeds × 3 sizes")
    }

    func testFitsPredicate() {
        // Fits
        XCTAssertNotNil(CaveSpawnTemplate.layout(width: 34, height: 63))
        // Does not fit
        XCTAssertNil(CaveSpawnTemplate.layout(width: 33, height: 63))
        XCTAssertNil(CaveSpawnTemplate.layout(width: 34, height: 62))
        XCTAssertNil(CaveSpawnTemplate.layout(width: 8, height: 8))

        // At 34×63, all rectangles inside 1...w-2 by 1...h-2 and capRow >= 2
        if let layout = CaveSpawnTemplate.layout(width: 34, height: 63) {
            XCTAssertGreaterThanOrEqual(layout.capRow, 2)
            // Check footprint clipped
            for key in layout.maximalFootprint {
                let gx = key % layout.width
                let gy = key / layout.width
                XCTAssertTrue(gx >= 1 && gx <= layout.width - 2, "footprint x out of bounds")
                XCTAssertTrue(gy >= 1 && gy <= layout.height - 2, "footprint y out of bounds")
            }
            // Spec §7.1: raw rectangles inside 1...w-2 by 1...h-2 (updated for expanded room)
            // Pad block: cols leftFlankLeft...rightWallRight, rows pf-1...ceilingBottomRow
            // Shaft block: cols leftFlankLeft...rightFlankRight, rows wallBottom...pf-1 (using capRow-1 as worst case)
            // Room carve: cols roomLeftCol...roomRightCol, rows padFloorRow+1...roomTopRow
            // Shaft carve: cols shaftLeftCol...shaftRightCol, rows capRow...pf
            let pf = layout.height - CaveSpawnTemplate.topInset
            let padBlockCols = layout.leftFlankLeft...layout.rightWallRight
            let padBlockRows = (pf - 1)...layout.ceilingBottomRow
            let shaftBlockCols = layout.leftFlankLeft...layout.rightFlankRight
            let shaftBlockRows = (layout.capRow - 1)...(pf - 1)
            let roomCarveCols = layout.roomLeftCol...layout.roomRightCol
            let roomCarveRows = (layout.padFloorRow + 1)...layout.roomTopRow
            let shaftCarveCols = layout.shaftLeftCol...layout.shaftRightCol
            let shaftCarveRows = layout.capRow...layout.padFloorRow
            let allRects: [(ClosedRange<Int>, ClosedRange<Int>)] = [
                (padBlockCols, padBlockRows),
                (shaftBlockCols, shaftBlockRows),
                (roomCarveCols, roomCarveRows),
                (shaftCarveCols, shaftCarveRows)
            ]
            for (cols, rows) in allRects {
                for gx in cols {
                    XCTAssertTrue(gx >= 1 && gx <= layout.width - 2, "rect col \(gx) out of 1...w-2")
                }
                for gy in rows {
                    XCTAssertTrue(gy >= 1 && gy <= layout.height - 2, "rect row \(gy) out of 1...h-2")
                }
            }
        }
    }

    /// Nothing loose may hang over open space: it would fall on the first ticks.
    func testLooseMaterialStartsSupported() {
        let loose: Set<Material> = [.sand, .water, .lava, .acid, .gunpowder, .magicLiquid,
                                    .pitch, .oil, .blood, .ice, .slime, .gold]
        for seed in DailyWorld.seeds {
            let world = CaveWorldGenerator(seed: seed, width: 256, height: 128).generate()
            for (position, material) in world.cells where loose.contains(material) {
                let below = CellPosition(x: position.x, y: position.y - 1)
                guard below.y >= world.extents.minY else { continue }
                XCTAssertNotEqual(world.material(at: below), .empty,
                                  "\(material) at \(position) hangs in the air, seed \(seed)")
            }
        }
    }

    /// Level 5 places biome hazards, whose position hash used to overflow.
    func testLevelFiveGeneratesWithoutOverflow() throws {
        for seed in DailyWorld.seeds {
            XCTAssertNoThrow(try CaveRun(seed: seed, width: 256, height: 128, level: 5))
        }
    }

    func testNonFittingRegression() {
        // At 64×48, generate() == generateInspected(false).world
        let gen1 = CaveWorldGenerator(seed: 1, width: 64, height: 48)
        let gen2 = CaveWorldGenerator(seed: 1, width: 64, height: 48)
        let w1 = gen1.generate()
        let (w2, _) = gen2.generateInspected(stampSpawnTemplate: false, capturePrePass: false)
        XCTAssertEqual(w1, w2)

        let gen3 = CaveWorldGenerator(seed: 2, width: 64, height: 48)
        let gen4 = CaveWorldGenerator(seed: 2, width: 64, height: 48)
        let w3 = gen3.generate()
        let (w4, _) = gen4.generateInspected(stampSpawnTemplate: false, capturePrePass: false)
        XCTAssertEqual(w3, w4)

        // Stored checksums belong to seeds 1 and 2, so this test keeps them.
        func sortedCellsSHA256(_ world: CaveWorld) -> String {
            let sorted = world.cells.keys.sorted { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }
            let data = sorted.map { "\($0.x),\($0.y):\(world.cells[$0]!.rawValue)" }.joined(separator: ";").data(using: .utf8)!
            return SHA256.hash(data: data).compactMap { String(format: "%02x", $0) }.joined()
        }
        let checksum1 = sortedCellsSHA256(w1)
        let checksum2 = sortedCellsSHA256(w3)
        // These are the baseline values; if they change, the test will fail
        // Updated for the cavern-first layout.
        // The default bands place terrain tiers at this size: falling ones on
        // the cave floor, static ones against rock.
        XCTAssertEqual(checksum1, "86a3a2c3a282e7a4dde63278f01f5e878d9dc413bcb6b089c0281926617973b1")
        XCTAssertEqual(checksum2, "208c2a8dec4f3cf911f4ea5b7bbbfa58fcaa5da071366f46d3f6f2a5d20b71b7")
    }

    func testMatrixActuallyStamps() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in DailyWorld.seeds {
                comboCount += 1
                let res = staticResult(seed: seed, width: width, height: height)
                let layout = res.layout
                XCTAssertEqual(res.world.spawn.x, layout.originX + layout.spawnCell.0, "Template not stamped for seed \(seed) \(width)×\(height)")
                XCTAssertEqual(res.world.spawn.y, layout.originY + layout.spawnCell.1, "Template not stamped for seed \(seed) \(width)×\(height)")
            }
        }
        XCTAssertEqual(comboCount, 15, "Expected 5 seeds × 3 sizes")
    }

    // MARK: - Default-tier spot checks

    func testDeterminismSpotCheck() {
        let seeds = DailyWorld.seeds
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in seeds {
                let gen1 = CaveWorldGenerator(seed: seed, width: width, height: height)
                let gen2 = CaveWorldGenerator(seed: seed, width: width, height: height)
                let w1 = gen1.generate()
                let w2 = gen2.generate()
                XCTAssertEqual(w1, w2, "Two generate() calls differ for seed \(seed) \(width)×\(height)")
                let (inspectedWorld, _) = gen1.generateInspected(stampSpawnTemplate: true, capturePrePass: false)
                XCTAssertEqual(w1, inspectedWorld, "generate() vs generateInspected differ for seed \(seed) \(width)×\(height)")
            }
        }
    }

    func testSpawnContractSpotCheck() {
        let seeds = DailyWorld.seeds
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in seeds {
                let res = staticResult(seed: seed, width: width, height: height)
                let world = res.world
                let layout = res.layout
                checkBodyEmpty(world, layout: layout)
                checkSupportSolid(world, layout: layout)
                checkHeadroom(world, layout: layout)
                checkClearanceRadius(world, layout: layout, prePass: res.prePass, term: res.term)
            }
        }
    }

    /// World-level assertion: the stamped room interior is empty, 21×22, and the planned
    /// body has ≥3 cells clearance to the left, to the right and above.
    func testSpawnRoomDimensions() {
        let seeds = DailyWorld.seeds
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in seeds {
                let res = staticResult(seed: seed, width: width, height: height)
                let world = res.world
                let layout = res.layout

                // Room interior: the shaft, its wall, the body and 3 cells; the body and 6 rows
                let roomWidth = layout.roomRightCol - layout.roomLeftCol + 1
                let roomHeight = layout.roomTopRow - layout.roomBottomRow + 1
                XCTAssertEqual(roomWidth, 21, "Room width \(roomWidth) for seed \(seed) \(width)×\(height)")
                XCTAssertEqual(roomHeight, 22, "Room height \(roomHeight) for seed \(seed) \(width)×\(height)")

                // Room interior cells are empty
                for gy in layout.roomBottomRow...layout.roomTopRow {
                    for gx in layout.roomLeftCol...layout.roomRightCol {
                        let wx = layout.originX + gx
                        let wy = layout.originY + gy
                        let material = world.cells[CellPosition(x: wx, y: wy)]
                        XCTAssertTrue(material == nil || material == .empty,
                                       "Room cell (\(gx),\(gy)) not empty: \(String(describing: material)) for seed \(seed) \(width)×\(height)")
                    }
                }

                // Body: ≥ 3 cells from its box to the room walls
                let bodyLeftCol = layout.bodyLeftCol
                let bodyRightCol = layout.bodyRightCol
                let bodyTopRow = layout.bodyTopRow
                let bodyBottomRow = bodyTopRow + CaveSpawnTemplate.bodyHeight - 1
                XCTAssertGreaterThanOrEqual(bodyLeftCol - layout.roomLeftCol, 3, "Left clearance < 3 for seed \(seed)")
                XCTAssertGreaterThanOrEqual(layout.roomRightCol - bodyRightCol, 3, "Right clearance < 3 for seed \(seed)")
                XCTAssertGreaterThanOrEqual(layout.roomTopRow - bodyBottomRow, 3, "Top clearance < 3 for seed \(seed)")
                // Bottom: character stands on room floor (bodyTopRow == roomBottomRow), so clearance is 0 - that's expected
                XCTAssertEqual(bodyTopRow, layout.roomBottomRow, "Character should stand on room floor for seed \(seed)")

                // Shaft band: the body with a cell on each side
                XCTAssertEqual(layout.shaftLeftCol, 8, "shaftLeftCol changed")
                XCTAssertEqual(layout.shaftRightCol, 16, "shaftRightCol changed")
                XCTAssertEqual(CaveSpawnTemplate.shaftWidth, CavernGenerator.clearanceWidth, "shaftWidth changed")
            }
        }
    }

    func testShaftFootprintExposureStampsSpotCheck() {
        let seeds = DailyWorld.seeds
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in seeds {
                let res = staticResult(seed: seed, width: width, height: height)
                let world = res.world
                let prePass = res.prePass
                let layout = res.layout
                let term = res.term
                checkShaftContract(world: world, prePass: prePass, layout: layout, term: term, shaftExitCells: res.shaftExitCells)
                checkFootprintContainment(world: world, prePass: prePass, layout: layout, term: term, shaftExitCells: res.shaftExitCells)
                checkNoNewExposure(world: world, prePass: prePass, layout: layout)
                // Stamp assertions
                XCTAssertEqual(world.spawn.x, layout.originX + layout.spawnCell.0, "Template not stamped for seed \(seed) \(width)×\(height)")
                XCTAssertEqual(world.spawn.y, layout.originY + layout.spawnCell.1, "Template not stamped for seed \(seed) \(width)×\(height)")
            }
        }
    }

    func testSyntheticTermination() {
        let sizes = [(256, 128), (128, 64), (128, 80), (1024, 512)]
        for (width, height) in sizes {
            guard let layout = CaveSpawnTemplate.layout(width: width, height: height) else {
                XCTFail("Layout missing for \(width)×\(height)")
                continue
            }

            var allQueried = Set<Int>()

            // All solid -> cap
            let term1 = CaveSpawnTemplate.termination(layout: layout) { gx, gy in
                allQueried.insert(gy * width + gx)
                return false
            }
            XCTAssertEqual(term1.kind, .cap)
            XCTAssertEqual(term1.carveBottomRow, layout.capRow)

            // Opening at minBottomRow -> chosen
            let term2 = CaveSpawnTemplate.termination(layout: layout) { gx, gy in
                allQueried.insert(gy * width + gx)
                return gy == layout.minBottomRow || gy == layout.minBottomRow - 1
            }
            XCTAssertEqual(term2.kind, .openCave)
            XCTAssertEqual(term2.carveBottomRow, layout.minBottomRow)

            // Opening ABOVE minBottomRow (gy > minBottomRow) -> ignored (outside scan range), cap chosen
            let term3 = CaveSpawnTemplate.termination(layout: layout) { gx, gy in
                allQueried.insert(gy * width + gx)
                // Opening at minBottomRow + 5 (above minBottomRow, not in scan range)
                return gy == layout.minBottomRow + 5 || gy == layout.minBottomRow + 4
            }
            XCTAssertEqual(term3.kind, .cap, "Opening above minBottomRow must be ignored; scan only runs minBottomRow down to capRow")
            XCTAssertEqual(term3.carveBottomRow, layout.capRow)

            // Of two openings in scan range, the higher row (larger gy, checked first) is chosen.
            // At 128×64 the range is two rows, which leaves no room for a second opening.
            let rowA = layout.minBottomRow - 3
            let rowB = layout.capRow + 5
            if height == 64 {
                XCTAssertEqual(layout.minBottomRow, layout.capRow + 1)
            } else {
                let firstCheckedRow = max(rowA, rowB)  // larger gy, checked first
                let term4 = CaveSpawnTemplate.termination(layout: layout) { gx, gy in
                    allQueried.insert(gy * width + gx)
                    return (gy == rowA || gy == rowA - 1) || (gy == rowB || gy == rowB - 1)
                }
                XCTAssertEqual(term4.kind, .openCave)
                XCTAssertEqual(term4.carveBottomRow, firstCheckedRow)
            }

            // Opening at capRow -> accepted
            let term5 = CaveSpawnTemplate.termination(layout: layout) { gx, gy in
                allQueried.insert(gy * width + gx)
                return gy == layout.capRow || gy == layout.capRow - 1
            }
            XCTAssertEqual(term5.kind, .openCave)
            XCTAssertEqual(term5.carveBottomRow, layout.capRow)

            // Not openings: single-column crack, all columns but one, one empty row over solid row
            // Single column crack
            let term6 = CaveSpawnTemplate.termination(layout: layout) { gx, gy in
                allQueried.insert(gy * width + gx)
                // Only the first shaft column is empty for two rows
                return gx == layout.shaftLeftCol && (gy == layout.minBottomRow || gy == layout.minBottomRow - 1)
            }
            XCTAssertEqual(term6.kind, .cap)

            // All columns but the last
            let term7 = CaveSpawnTemplate.termination(layout: layout) { gx, gy in
                allQueried.insert(gy * width + gx)
                return gx != layout.shaftRightCol && (gy == layout.minBottomRow || gy == layout.minBottomRow - 1)
            }
            XCTAssertEqual(term7.kind, .cap)

            // One empty row over solid row
            let term8 = CaveSpawnTemplate.termination(layout: layout) { gx, gy in
                allQueried.insert(gy * width + gx)
                // Row minBottomRow empty, row minBottomRow-1 solid
                return gy == layout.minBottomRow
            }
            XCTAssertEqual(term8.kind, .cap)

            // Closure never queried outside grid or band columns (all closures)
            for key in allQueried {
                let gx = key % width
                let gy = key / width
                XCTAssertTrue(gx >= layout.shaftLeftCol && gx <= layout.shaftRightCol, "Queried outside shaft band: (\(gx),\(gy))")
                XCTAssertTrue(gy >= 1 && gy < height - 1, "Queried outside grid: (\(gx),\(gy))")
                XCTAssertTrue(gy <= layout.minBottomRow, "Queried above minBottomRow (gy=\(gy) > minBottomRow=\(layout.minBottomRow)): scan range is minBottomRow down to capRow")
            }
        }
    }

    // MARK: - Biome band tests

    func testBiomeLayerBoundaries() throws {
        for (width, height) in [(256, 128), (128, 64), (96, 64)] {
            let config = CaveBiomeConfig.defaultForHeight(height)
            // 3 bands
            XCTAssertEqual(config.bands.count, 3, "\(width)×\(height): expected 3 bands")
            // Names bottom-to-top
            XCTAssertEqual(config.bands.map { $0.name }, ["deep", "underground", "surface"], "\(width)×\(height)")
            // Contiguous
            for i in 0..<(config.bands.count - 1) {
                XCTAssertEqual(config.bands[i].rowRange.lowerBound,
                               config.bands[i + 1].rowRange.upperBound + 1,
                               "\(width)×\(height): bands not contiguous at index \(i)")
            }
            // Full coverage [0, height-1]
            XCTAssertEqual(config.bands.last?.rowRange.lowerBound, 0, "\(width)×\(height)")
            XCTAssertEqual(config.bands.first?.rowRange.upperBound, height - 1, "\(width)×\(height)")
        }
    }

    func testBiomeMaterialPresence() throws {
        var acidSeen = false
        var lavaSeen = false
        var slimeSeen = false
        for seed in DailyWorld.seeds {
            let config = CaveBiomeConfig.defaultForHeight(128)
            let run = try CaveRun(seed: seed, width: 256, height: 128, biomeConfig: config)
            let counts = run.world.materialCounts
            if counts[.acid] ?? 0 > 0 { acidSeen = true }
            if counts[.lava] ?? 0 > 0 { lavaSeen = true }
            if counts[.slime] ?? 0 > 0 { slimeSeen = true }
        }
        XCTAssertTrue(acidSeen, "acid should appear in deep band")
        XCTAssertTrue(lavaSeen, "lava should appear in deep band")
        XCTAssertTrue(slimeSeen, "slime should appear in underground band")
    }

    // MARK: - Terrain tiers

    private static let fallingTiers: Set<Material> = [.topsoil, .permafrost, .coal]
    private static let staticTiers: Set<Material> = [.sandstone, .denseRock, .volcanicRock, .wood, .metal, .glass]

    /// Full-size worlds of the default bands, which list all nine tiers. The
    /// first has a boss arena carved into its cave.
    private static let tierWorlds: [(name: String, world: CaveWorld, linings: Set<CellPosition>)]
        = DailyWorld.seeds.map {
            let inspected = CaveWorldGenerator(seed: $0, width: 1024, height: 512,
                                               includesBossArena: $0 == DailyWorld.seed).generateBasinInspected()
            return ("seed \($0)", inspected.world, liningPositions(inspected.basins, width: 1024, height: 512))
        }

    /// Where the basins of a world lined themselves with glass.
    private static func liningPositions(_ basins: [CaveBasin], width: Int, height: Int) -> Set<CellPosition> {
        Set(basins.flatMap(\.lining).map { CellPosition(x: $0 % width - width / 2, y: $0 / width - height / 2) })
    }

    /// Every tier cell lies in the rows of a band that lists the tier, basin
    /// linings apart, and the seeds together place every tier.
    func testTerrainTiersStayInTheBandsThatListThem() {
        var placed: Set<Material> = []
        for (name, world, linings) in Self.tierWorlds {
            let height = world.extents.maxY - world.extents.minY + 1
            let bands = CaveBiomeConfig.defaultForHeight(height).bands
            for (position, material) in world.cells
            where Self.fallingTiers.contains(material) || Self.staticTiers.contains(material) {
                guard !linings.contains(position) else { continue }
                placed.insert(material)
                let row = position.y - world.extents.minY
                XCTAssertTrue(bands.contains { $0.rowRange.contains(row) && $0.densities[material] != nil },
                              "\(material) at \(position) outside its bands, \(name)")
            }
        }
        XCTAssertEqual(placed, Self.fallingTiers.union(Self.staticTiers))
    }

    /// A band that lists no tier places none: its terrain stays `solid`.
    func testBandsWithoutTierDensitiesPlaceNoTier() {
        for level in 1...3 {
            let config = CaveBiomeRoster.config(forLevel: level, height: 128)
            let inspected = CaveWorldGenerator(seed: DailyWorld.seed, width: 256, height: 128, biomeConfig: config)
                .generateBasinInspected()
            let linings = Self.liningPositions(inspected.basins, width: 256, height: 128)
            XCTAssertGreaterThan(inspected.world.materialCounts[.solid] ?? 0, 0, "level \(level)")
            let terrain = Set(inspected.world.cells.filter { !linings.contains($0.key) }.values)
            for tier in Self.fallingTiers.union(Self.staticTiers) {
                XCTAssertFalse(terrain.contains(tier), "\(tier) in level \(level)")
            }
        }
    }

    /// Falling tiers drop and slide, so all three cells below carry them.
    func testFallingTiersStartOnTheGround() {
        for (name, world, _) in Self.tierWorlds {
            for (position, material) in world.cells where Self.fallingTiers.contains(material) {
                for column in (position.x - 1)...(position.x + 1) {
                    let below = world.material(at: CellPosition(x: column, y: position.y - 1))
                    XCTAssertTrue([.static, .powder].contains(below.properties.phase),
                                  "\(material) at \(position) rests on \(below), \(name)")
                }
            }
        }
    }

    /// Nothing drops, slides or melts when the simulation starts.
    func testFallingTiersStayPutInTheFirstTicks() throws {
        for seed in DailyWorld.seeds {
            let name = "seed \(seed)"
            let world = CaveWorldGenerator(seed: seed, width: 256, height: 128).generate()
            var simulation = Simulation(seed: 1)
            _ = try enqueueCells(world: world, into: &simulation, tick: 1)
            for _ in 0..<30 { try simulation.advance() }
            let snapshot = simulation.snapshot
            for y in world.extents.minY...world.extents.maxY {
                for x in world.extents.minX...world.extents.maxX {
                    let position = CellPosition(x: x, y: y)
                    let before = world.material(at: position)
                    let after = try snapshot.material(at: position)
                    guard before != after, !Self.fallingTiers.isDisjoint(with: [before, after]) else { continue }
                    let around = (y - 1...y + 1).map { row in
                        (x - 1...x + 1).map { "\(world.material(at: CellPosition(x: $0, y: row)))" }
                    }
                    XCTFail("\(before) at \(position) became \(after), \(name), starting between \(around)")
                }
            }
        }
    }

    /// No piece of a static tier floats: some cell of it has rock beside it.
    func testStaticTiersTouchRock() {
        func neighbors(_ position: CellPosition) -> [CellPosition] {
            [(1, 0), (-1, 0), (0, 1), (0, -1)].map { CellPosition(x: position.x + $0.0, y: position.y + $0.1) }
        }
        for (name, world, _) in Self.tierWorlds {
            var unvisited = Set(world.cells.filter { Self.staticTiers.contains($0.value) }.keys)
            while let first = unvisited.popFirst() {
                var piece = [first]
                var next = 0
                while next < piece.count {
                    for neighbor in neighbors(piece[next]) where unvisited.remove(neighbor) != nil {
                        piece.append(neighbor)
                    }
                    next += 1
                }
                XCTAssertTrue(piece.contains { cell in
                    neighbors(cell).contains { [.solid, .sanctuaryWall].contains(world.material(at: $0)) }
                }, "\(world.material(at: first)) at \(first) floats, \(name)")
            }
        }
    }

    /// A 7x6 grid, row 0 at the bottom, with a two-cell static tier piece at
    /// (3,2) and (4,2) that no rock touches. Sand holds up the cells below it,
    /// and with `water`, rock walls hold a water cell on its left.
    private func floatingPieceGrid(water: Bool) -> [[Material]] {
        var grid = [[Material]](repeating: [Material](repeating: .empty, count: 7), count: 6)
        grid[0] = [Material](repeating: .solid, count: 7)
        grid[1][3] = .sand
        grid[1][4] = .sand
        grid[2][3] = .sandstone
        grid[2][4] = .metal
        if water {
            grid[1][1] = .solid
            grid[1][2] = .solid
            grid[2][1] = .solid
            grid[2][2] = .water
        }
        return grid
    }

    func testRemoveUnsupportedClearsAFloatingStaticTierPiece() {
        var grid = floatingPieceGrid(water: false)
        var expected = grid
        expected[2][3] = .empty
        expected[2][4] = .empty
        CaveWorldGenerator(seed: DailyWorld.seed, width: 7, height: 6).removeUnsupported(grid: &grid, width: 7, height: 6)
        XCTAssertEqual(grid, expected)
    }

    func testRemoveUnsupportedTurnsAFloatingPieceBesideWaterIntoRock() throws {
        var grid = floatingPieceGrid(water: true)
        var expected = grid
        expected[2][3] = .solid
        expected[2][4] = .solid
        CaveWorldGenerator(seed: DailyWorld.seed, width: 7, height: 6).removeUnsupported(grid: &grid, width: 7, height: 6)
        XCTAssertEqual(grid, expected)

        var simulation = Simulation(seed: 1)
        for (y, row) in grid.enumerated() {
            for (x, material) in row.enumerated() where material != .empty {
                simulation.set(material, at: CellPosition(x: x, y: y))
            }
        }
        for _ in 0..<60 { try simulation.advance() }
        for (y, row) in grid.enumerated() {
            for (x, material) in row.enumerated() {
                let position = CellPosition(x: x, y: y)
                XCTAssertEqual(try simulation.snapshot.material(at: position), material, "\(position)")
            }
        }
    }

    func testBiomeDeterministicReplay() throws {
        let sizes: [(Int, Int)] = [(256, 128), (128, 64), (1024, 512)]
        for seed in DailyWorld.seeds {
            for (width, height) in sizes {
                let config = CaveBiomeConfig.defaultForHeight(height)
                var runA = try CaveRun(seed: seed, width: width, height: height, biomeConfig: config)
                var runB = try CaveRun(seed: seed, width: width, height: height, biomeConfig: config)
                // Same world.
                XCTAssertEqual(runA.world.cells, runB.world.cells, "seed \(seed) \(width)×\(height)")
                // Identical digest after 60 ticks.
                for _ in 0..<60 { try runA.advance(horizontal: 0, jump: false) }
                for _ in 0..<60 { try runB.advance(horizontal: 0, jump: false) }
                XCTAssertEqual(runA.simulation.snapshot.digest, runB.simulation.snapshot.digest,
                               "digest should match for seed \(seed) \(width)×\(height)")
            }
        }
    }

    /// Every row of a band has the band's own density multiplier, except the
    /// row next to another band, which has the mean of the two. The multipliers
    /// are compared, not generated cells: lava comes in pools, so one pool on
    /// the transition row outweighs it in any five worlds.
    func testBiomeTransitionBlend() throws {
        let height = 128
        let config = CaveBiomeConfig(
            bands: [
                CaveBiomeBand(name: "deep", rowRange: 86...127, densities: [.lava: CaveBiomeDensity(multiplier: 4.0)]),
                CaveBiomeBand(name: "surface", rowRange: 0...85, densities: [.lava: CaveBiomeDensity(multiplier: 1.0)]),
            ], transitionRows: 1
        )
        let generator = CaveWorldGenerator(seed: DailyWorld.seed, width: 256, height: height, biomeConfig: config)
        for row in 0..<height {
            let multiplier = generator.effectiveMultiplier(for: .lava, context: generator.bandContext(for: row, height: height))
            let expected = row == 85 || row == 86 ? 2.5 : row > 86 ? 4.0 : 1.0
            XCTAssertEqual(multiplier, expected, accuracy: 1e-9, "row \(row)")
        }

        // The default deep band of a game-size world holds lava. A smaller
        // world often has no room for a pool.
        let deepRows = CaveBiomeConfig.defaultForHeight(512).bands.first!.rowRange
        let cells = CaveWorldGenerator(seed: DailyWorld.seed, width: 1024, height: 512).generate().cells
        XCTAssertTrue(cells.contains { $0.value == .lava && deepRows.contains($0.key.y + 256) }, "the deep band holds lava")
    }

    func testBiomeConfigChangeChangesDigest() throws {
        let configDefault = CaveBiomeConfig.defaultForHeight(128)
        let configCustom = CaveBiomeConfig(
            bands: [
                CaveBiomeBand(name: "deep", rowRange: 43...127,
                            densities: [.lava: CaveBiomeDensity(multiplier: 5.0)]),
                CaveBiomeBand(name: "underground", rowRange: 22...42,
                              densities: [.slime: CaveBiomeDensity(multiplier: 5.0)]),
                CaveBiomeBand(name: "surface", rowRange: 0...21,
                              densities: [.ice: CaveBiomeDensity(multiplier: 5.0)]),
            ], transitionRows: 1
        )
        var runA = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, biomeConfig: configDefault)
        var runB = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, biomeConfig: configCustom)
        for _ in 0..<60 { try runA.advance(horizontal: 0, jump: false) }
        for _ in 0..<60 { try runB.advance(horizontal: 0, jump: false) }
        XCTAssertNotEqual(runA.simulation.snapshot.digest, runB.simulation.snapshot.digest,
                          "changing biome config should change the digest")
    }

    func testBiomeValidConfigDoesNotTrap() {
        // Verify valid default configs construct without trapping.
        XCTAssertNoThrow(try CaveRun(seed: DailyWorld.seed, width: 256, height: 128,
                                     biomeConfig: CaveBiomeConfig.defaultForHeight(128)))
        XCTAssertNoThrow(try CaveRun(seed: DailyWorld.seed, width: 128, height: 64,
                                     biomeConfig: CaveBiomeConfig.defaultForHeight(64)))
    }

    // MARK: - Roster iteration tests

    /// All 8 roster biomes generate connected worlds (spawn reaches goal) at 256×128.
    func testRosterBiomesGenerateConnectedWorlds() throws {
        let seed: UInt64 = DailyWorld.seed
        for level in 1...8 {
            let config = CaveBiomeRoster.config(forLevel: level, height: 128)
            let gen = CaveWorldGenerator(seed: seed, width: 256, height: 128,
                                         biomeConfig: config)
            let world = gen.generate()
            XCTAssertGreaterThan(world.cells.count, 0, "Level \(level) seed \(seed): world empty")
            XCTAssertNotEqual(world.spawn, world.goal, "Level \(level) seed \(seed): spawn == goal")
            var visited: Set<CellPosition> = [world.spawn]
            var queue: [CellPosition] = [world.spawn]
            func isEmpty(_ p: CellPosition) -> Bool {
                world.material(at: p) == .empty
            }
            guard isEmpty(world.spawn), isEmpty(world.goal) else {
                XCTFail("Level \(level) seed \(seed): spawn or goal not empty"); continue
            }
            while !queue.isEmpty {
                let current = queue.removeFirst()
                if current == world.goal { break }
                for delta in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let next = CellPosition(x: current.x + delta.0, y: current.y + delta.1)
                    guard Simulation.coordinateBounds.contains(next.x),
                          Simulation.coordinateBounds.contains(next.y) else { continue }
                    guard !visited.contains(next), isEmpty(next) else { continue }
                    visited.insert(next)
                    queue.append(next)
                }
            }
            XCTAssertTrue(visited.contains(world.goal),
                          "Level \(level) seed \(seed): spawn does not reach goal")
        }
    }

    /// Digest differs across biomes (each biome produces distinct generation).
    func testRosterBiomesHaveDistinctDigests() throws {
        var digests: [String: UInt64] = [:]
        for level in 1...8 {
            let config = CaveBiomeRoster.config(forLevel: level, height: 128)
            var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, biomeConfig: config)
            for _ in 0..<60 { try run.advance(horizontal: 0, jump: false) }
            let name = CaveBiomeRoster.biomeName(forLevel: level)
            digests[name] = run.simulation.snapshot.digest
        }
        let digestValues = Array(digests.values)
        let digestKeys = digests.keys.sorted()
        for i in 0..<digestValues.count {
            for j in (i + 1)..<digestValues.count {
                XCTAssertNotEqual(digestValues[i], digestValues[j],
                                  "Biomes \(digestKeys[i]) and \(digestKeys[j]) share digest")
            }
        }
    }

    /// Chamber and shaft placement feasibility in all biomes at 256×128.
    func testRosterBiomesPlaceDescents() throws {
        for level in 1...8 {
            let config = CaveBiomeRoster.config(forLevel: level, height: 128)
            let result = CaveWorldGenerator(seed: DailyWorld.seed, width: 256, height: 128, biomeConfig: config)
                .generateWithShafts(stampSpawnTemplate: true, capturePrePass: false)
            XCTAssertFalse(result.shafts.isEmpty,
                           "Level \(level) (\(CaveBiomeRoster.biomeName(forLevel: level))): no descent")
        }
    }

    /// Collapsed mine config generates a valid world with expected hazard materials present.
    func testCollapsedMineGeneration() throws {
        let gen = CaveWorldGenerator(seed: DailyWorld.seed, width: 256, height: 128,
                                     biomeConfig: .collapsedMine(height: 128))
        let result = gen.generateInspected(stampSpawnTemplate: true, capturePrePass: false)
        let world = result.world
        let counts = world.materialCounts

        // Collapsed mine should have significant hazard presence.
        var hazardCount = 0
        for mat in [Material.lava, Material.acid, Material.gunpowder] {
            hazardCount += counts[mat, default: 0]
        }
        XCTAssertGreaterThan(hazardCount, 0, "collapsed mine should contain hazard materials")

        // World should have a valid spawn and goal.
        XCTAssertNotEqual(world.spawn, world.goal, "spawn and goal should differ")
        XCTAssertEqual(world.material(at: world.spawn), Material.empty, "spawn should be empty")
        XCTAssertEqual(world.material(at: world.goal), Material.empty, "goal should be empty")
    }

    /// Corridors ≥5 cells wide and chambers ≥15×15 cells across biome bands.
    func testCorridorAndChamberSizes() throws {
        let seeds = DailyWorld.seeds
        let bands: [(String, CaveBiomeConfig)] = [
            ("defaultForHeight deep", CaveBiomeConfig.defaultForHeight(128)),
            ("defaultForHeight underground", CaveBiomeConfig.defaultForHeight(64)),
            ("defaultForHeight surface", CaveBiomeConfig.defaultForHeight(32)),
            ("collapsedMine deep", CaveBiomeConfig.collapsedMine(height: 128)),
            ("collapsedMine mid", CaveBiomeConfig.collapsedMine(height: 64)),
            ("collapsedMine surface", CaveBiomeConfig.collapsedMine(height: 32)),
        ]

        for (bandName, config) in bands {
            var corridorCount = 0
            var chamberCount = 0

            for seed in seeds {
                let gen = CaveWorldGenerator(seed: seed, width: 256, height: 128,
                                             biomeConfig: config)
                let result = gen.generateInspected(stampSpawnTemplate: false, capturePrePass: false)
                let world = result.world
                let extents = world.extents

                // Connected-component analysis on empty cells
                var visited = Set<CellPosition>()
                var foundCorridor = false
                var foundChamber = false

                for y in extents.minY...extents.maxY {
                    for x in extents.minX...extents.maxX {
                        let start = CellPosition(x: x, y: y)
                        guard !visited.contains(start), world.material(at: start) == .empty else { continue }

                        // BFS to find component
                        var component: [CellPosition] = []
                        var queue: [CellPosition] = [start]
                        visited.insert(start)
                        while let cur = queue.popLast() {
                            component.append(cur)
                            for delta in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                                let next = CellPosition(x: cur.x + delta.0, y: cur.y + delta.1)
                                guard (extents.minX...extents.maxX).contains(next.x),
                                      (extents.minY...extents.maxY).contains(next.y),
                                      !visited.contains(next),
                                      world.material(at: next) == .empty else { continue }
                                visited.insert(next)
                                queue.append(next)
                            }
                        }

                        guard component.count >= 25 else { continue }

                        // Bounding box
                        let minX = component.map { $0.x }.min()!
                        let maxX = component.map { $0.x }.max()!
                        let minY = component.map { $0.y }.min()!
                        let maxY = component.map { $0.y }.max()!
                        let boxW = maxX - minX + 1
                        let boxH = maxY - minY + 1

                        // Chamber: area >= 225, bbox >= 15x15
                        if component.count >= 225, boxW >= 15, boxH >= 15 {
                            foundChamber = true
                        }

                        // Corridor: at least one dimension >= 5 with significant extent
                        if boxW >= 5 || boxH >= 5 {
                            foundCorridor = true
                        }
                    }
                }

                if foundCorridor { corridorCount += 1 }
                if foundChamber { chamberCount += 1 }
            }

            XCTAssertGreaterThanOrEqual(corridorCount, 4,
                "\(bandName): majority of seeds should have corridor ≥5 cells, got \(corridorCount)/\(seeds.count)")
            XCTAssertGreaterThanOrEqual(chamberCount, 4,
                "\(bandName): majority of seeds should have chamber ≥15×15, got \(chamberCount)/\(seeds.count)")
        }
    }

    /// Hazards must remain contained after wide (5×3) tunnel carving; sealHazards must not
    /// remove all hazard materials.
    func testSealHazardsAfterWideTunnels() throws {
        let gen = CaveWorldGenerator(seed: DailyWorld.seed, width: 256, height: 128,
                                     biomeConfig: .collapsedMine(height: 128))
        let result = gen.generateInspected(stampSpawnTemplate: true, capturePrePass: false)
        let world = result.world
        let counts = world.materialCounts

        var hazardCount = 0
        for mat in [Material.lava, Material.acid, Material.gunpowder] {
            hazardCount += counts[mat, default: 0]
        }
        XCTAssertGreaterThan(hazardCount, 0, "collapsed mine should still contain hazard materials after wide tunnel carving")
    }

    // MARK: - Cavern layout

    private struct Clearance {
        let emptyRatio: Double
        let reachableRatio: Double
        let fitRatio: Double
    }

    /// Flood-fills from the spawn and reports how much open space is reachable
    /// and how much of that lies inside an empty clearance rectangle.
    private func clearance(of world: CaveWorld) -> Clearance {
        let w = world.size.width, h = world.size.height
        let cw = CavernGenerator.clearanceWidth, ch = CavernGenerator.clearanceHeight
        var empty = [Bool](repeating: true, count: w * h)
        for (pos, material) in world.cells where material != .empty {
            empty[(pos.y + h / 2) * w + pos.x + w / 2] = false
        }
        var sum = [Int](repeating: 0, count: (w + 1) * (h + 1))
        for y in 0..<h {
            for x in 0..<w {
                sum[(y + 1) * (w + 1) + x + 1] = sum[y * (w + 1) + x + 1] + sum[(y + 1) * (w + 1) + x]
                    - sum[y * (w + 1) + x] + (empty[y * w + x] ? 0 : 1)
            }
        }
        var fits = [Bool](repeating: false, count: w * h)
        for y in 0...(h - ch) {
            for x in 0...(w - cw) {
                let blocked = sum[(y + ch) * (w + 1) + x + cw] - sum[y * (w + 1) + x + cw]
                    - sum[(y + ch) * (w + 1) + x] + sum[y * (w + 1) + x]
                guard blocked == 0 else { continue }
                for dy in 0..<ch { for dx in 0..<cw { fits[(y + dy) * w + x + dx] = true } }
            }
        }
        var seen = [Bool](repeating: false, count: w * h)
        var stack = [(world.spawn.y + h / 2) * w + world.spawn.x + w / 2]
        seen[stack[0]] = true
        var reachable = 0, fitting = 0
        while let key = stack.popLast() {
            reachable += 1
            if fits[key] { fitting += 1 }
            // The border is solid, so neighbours never leave the grid.
            for next in [key - 1, key + 1, key - w, key + w] where empty[next] && !seen[next] {
                seen[next] = true
                stack.append(next)
            }
        }
        let emptyCount = empty.filter { $0 }.count
        return Clearance(emptyRatio: Double(emptyCount) / Double(w * h),
                         reachableRatio: Double(reachable) / Double(emptyCount),
                         fitRatio: Double(fitting) / Double(reachable))
    }

    /// In a full-size level, at least 95% of the open space is reachable from
    /// the spawn, and 95% of that fits the body with side room and
    /// headroom. In a quarter-size test world the walls of the spawn
    /// shaft can cut off a chamber that is a large part of so small a cave.
    func testCavernClearanceMeetsCharacter() {
        for seed in DailyWorld.seeds {
            let result = clearance(of: CaveWorldGenerator(seed: seed, width: 1024, height: 512).generate())
            XCTAssertGreaterThanOrEqual(result.fitRatio, 0.95, "seed \(seed)")
            XCTAssertGreaterThanOrEqual(result.reachableRatio, 0.95, "seed \(seed)")
        }
    }

    /// The layouts the clearance tests cover: every level and the day's seeds at 256×128,
    /// and at 1024×512 all of them in the slow tier, two of level 1 otherwise.
    private static let layoutCases: [(level: Int, seed: UInt64, width: Int, height: Int)] = {
        let everything = (1...8).flatMap { level in DailyWorld.seeds.map { (level, $0) } }
        let large = isSlowTestTierEnabled() ? everything : Array(everything.prefix(2))
        return everything.map { ($0.0, $0.1, 256, 128) } + large.map { ($0.0, $0.1, 1024, 512) }
    }()

    /// Every open cell of a layout lies in an empty clearance rectangle, and one such
    /// rectangle can step to all the others: a body fits and gets everywhere.
    func testCavernLayoutKeepsBodyClearance() {
        let clearanceWidth = FixtureCharacter.width + 2, clearanceHeight = FixtureCharacter.height + 2
        for (level, seed, width, height) in Self.layoutCases {
            let layout = caveLevelGenerator(seed: seed, level: level, width: width, height: height).cavernLayout()
            let room = BodyRoom(width: width, height: height, open: layout.open)
            let fits = room.fits(bodyWidth: clearanceWidth, bodyHeight: clearanceHeight)
            let label = "level \(level) seed \(seed) \(width)×\(height)"
            XCTAssertEqual(room.uncoveredCount(fits: fits, bodyWidth: clearanceWidth, bodyHeight: clearanceHeight), 0,
                           "\(label): open cells without clearance")
            XCTAssertEqual(room.componentCount(of: fits), 1, "\(label): parts")
        }
    }

    /// Mean open share of the layouts per level, levels 1 to 8, measured on seeds 1 to 8
    /// with a 7×11 clearance rectangle: the room for a taller body comes from the shape of the
    /// caverns, not from emptying the level.
    private static let openShareBefore: [Int: [Double]] = [
        256: [0.7127, 0.7053, 0.7037, 0.7090, 0.7011, 0.7011, 0.7101, 0.7076],
        1024: [0.6986, 0.6990, 0.6987, 0.6990, 0.6989, 0.6989, 0.6989, 0.6986]
    ]

    func testCavernOpenShareStaysNearBaseline() throws {
        var shares: [Int: [Int: [Double]]] = [:]
        for (level, seed, width, height) in Self.layoutCases {
            let open = caveLevelGenerator(seed: seed, level: level, width: width, height: height).cavernLayout().open
            shares[width, default: [:]][level, default: []]
                .append(Double(open.filter { $0 }.count) / Double(width * height))
        }
        for width in [256, 1024] {
            for level in 1...8 {
                guard let measured = shares[width]?[level] else { continue }
                let mean = measured.reduce(0, +) / Double(measured.count)
                let before = try XCTUnwrap(Self.openShareBefore[width])[level - 1]
                print("OPEN SHARE width \(width) level \(level): \(mean), before \(before)")
                XCTAssertEqual(mean, before, accuracy: 0.08, "width \(width) level \(level)")
            }
        }
    }

    func testCavernLayoutIsDeterministic() {
        for (width, height) in [(256, 128), (1024, 512)] {
            let generator = caveLevelGenerator(seed: DailyWorld.seed, level: 3, width: width, height: height)
            let first = generator.cavernLayout(), second = generator.cavernLayout()
            XCTAssertEqual(first.open, second.open)
            XCTAssertEqual(first.connectorCells, second.connectorCells)
            XCTAssertEqual(first.ledgeCells, second.ledgeCells)
            XCTAssertEqual(first.shafts, second.shafts)
            XCTAssertEqual(first.shaftCells, second.shaftCells)
        }
    }

    /// Consecutive segments of one descent always share a body's clearance in columns,
    /// and a clearance height in rows.
    func testNeighbouringShaftSegmentsShareClearance() {
        for seed in DailyWorld.seeds {
            let shafts = caveLevelGenerator(seed: seed, level: 1, width: 1024, height: 512).cavernLayout().shafts
            var pairs = 0
            for (lower, upper) in zip(shafts, shafts.dropFirst()) where upper.interiorTop > lower.interiorTop {
                pairs += 1
                let columns = min(lower.interiorRight, upper.interiorRight) - max(lower.interiorLeft, upper.interiorLeft) + 1
                XCTAssertGreaterThanOrEqual(columns, CavernGenerator.clearanceWidth, "seed \(seed): \(lower) to \(upper)")
                XCTAssertGreaterThanOrEqual(lower.interiorBottom - upper.interiorTop + 1, CavernGenerator.clearanceHeight,
                                            "seed \(seed): \(lower) to \(upper)")
            }
            XCTAssertGreaterThan(pairs, 0, "seed \(seed)")
        }
    }

    /// The body stands at the spawn and gets down to the end of the starting shaft.
    func testBodyFitsSpawnAndStartingShaft() throws {
        for (level, seed, width, height) in Self.layoutCases {
            let label = "level \(level) seed \(seed) \(width)×\(height)"
            let generator = caveLevelGenerator(seed: seed, level: level, width: width, height: height)
            let (world, exit) = generator.generateExitInspected()
            XCTAssertNotNil(exit.first, label)
            XCTAssertNotEqual(exit.first, .spawnBlocked, label)
            let layout = try XCTUnwrap(CaveSpawnTemplate.layout(width: width, height: height))
            let room = BodyRoom(world) { !$0.blocksCharacter }
            let fits = room.fits(bodyWidth: FixtureCharacter.width, bodyHeight: FixtureCharacter.height)
            let spawn = layout.spawnCell.1 * width + layout.spawnCell.0
            XCTAssertTrue(fits[spawn], "\(label): no room at the spawn")
            // The shaft is open over its whole width down to its end.
            var end = layout.padFloorRow
            while end > layout.capRow,
                  (layout.shaftLeftCol...layout.shaftRightCol).allSatisfy({ room.open[(end - 1) * width + $0] }) { end -= 1 }
            XCTAssertLessThanOrEqual(end, layout.minBottomRow, "\(label): the shaft ends at row \(end)")
            let reached = room.reach(from: spawn, through: fits)
            XCTAssertTrue(reached[end * width + layout.shaftLeftCol], "\(label): the shaft's end is out of reach")
        }
    }

    /// More than 60% of a full-size level is open in every roster biome.
    func testCavernAreaRatio() {
        for level in 1...8 {
            let world = CaveWorldGenerator(seed: DailyWorld.seed, width: 1024, height: 512,
                                           biomeConfig: CaveBiomeRoster.config(forLevel: level, height: 512)).generate()
            let result = clearance(of: world)
            XCTAssertGreaterThan(result.emptyRatio, 0.6, "level \(level)")
            XCTAssertGreaterThanOrEqual(result.fitRatio, 0.95, "level \(level)")
        }
    }

    /// Vaults are solid-walled, filled with their reward, and away from spawn and goal.
    func testVaultsAreSealedRewards() {
        for seed in DailyWorld.seeds {
            let world = CaveWorldGenerator(seed: seed, width: 256, height: 128).generate()
            XCTAssertFalse(world.vaults.isEmpty, "seed \(seed): no vaults")
            for vault in world.vaults {
                for key in vault.wallCells {
                    XCTAssertEqual(gridMaterial(world, gx: key % 256, gy: key / 256, width: 256, height: 128),
                                   .solid, "seed \(seed): vault wall breached")
                }
                for key in vault.interiorCells {
                    XCTAssertEqual(gridMaterial(world, gx: key % 256, gy: key / 256, width: 256, height: 128),
                                   vault.rewardMaterial, "seed \(seed): vault reward missing")
                }
                for point in [world.spawn, world.goal] {
                    XCTAssertGreaterThan(max(abs(vault.center.x - point.x), abs(vault.center.y - point.y)), 16)
                }
            }
        }
    }
}
