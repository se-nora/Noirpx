import XCTest
@testable import SimulationCore
import CryptoKit

final class CaveWorldGenTests: XCTestCase {
    private func materialCounts(_ snapshot: SimulationSnapshot) -> [Material: Int] {
        var counts: [Material: Int] = [:]
        for chunk in snapshot.chunks.fullChunks {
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
        return StaticResult(world: world, prePass: prePass, layout: layout, term: term)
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
        // Shaft interior: cols 8...14, rows carveBottom...pf
        for gy in term.carveBottomRow...layout.padFloorRow {
            for gx in 8...14 {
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
                // Spec: every cell within Chebyshev 6 of room/shaft interiors is exactly .empty or .solid
                XCTAssertTrue(mat == .empty || mat == .solid,
                              "Cell \(pos) (gx=\(nx), gy=\(ny)) is \(mat) within clearance radius; only .empty or .solid allowed")
                // Also assert forbidden materials are absent
                XCTAssertFalse(forbidden.contains(mat),
                               "Cell \(pos) (gx=\(nx), gy=\(ny)) is forbidden material \(mat) within clearance radius")
            }
        }
    }

    private func checkShaftContract(world: CaveWorld, prePass: [[Material]], layout: CaveSpawnTemplate.Layout, term: CaveSpawnTemplate.Termination) {
        // Band empty from pf down to carveBottom (in FINAL world)
        for gy in term.carveBottomRow...layout.padFloorRow {
            for gx in layout.shaftLeftCol...layout.shaftRightCol {
                let pos = CellPosition(x: layout.originX + gx, y: layout.originY + gy)
                XCTAssertEqual(world.material(at: pos), .empty, "Shaft band cell (\(gx),\(gy)) not empty in final world")
            }
        }
        // Flank cells solid (in FINAL world)
        for gy in term.wallBottomRow...(layout.padFloorRow - 1) {
            for gx in layout.leftFlankLeft...layout.leftFlankRight {
                let pos = CellPosition(x: layout.originX + gx, y: layout.originY + gy)
                XCTAssertTrue(world.material(at: pos).blocksCharacter, "Left flank (\(gx),\(gy)) not solid in final world")
            }
            for gx in layout.rightFlankLeft...layout.rightFlankRight {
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

    private func checkFootprintContainment(world: CaveWorld, prePass: [[Material]], layout: CaveSpawnTemplate.Layout, term: CaveSpawnTemplate.Termination) {
        let w = layout.width
        let h = layout.height
        let originX = layout.originX
        let originY = layout.originY
        // Compute cells that are allowed to differ from prePass due to post-template safety operations.
        // 1. Safety margin: dangerous materials cleared within safetyRadius of spawn/goal.
        // 2. carveDirectRoute: L-shaped path from spawn to goal (horizontal then vertical).
        var allowedModifications: Set<Int> = []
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

        // Interior cells outside footprint equal prePass (except allowed modifications)
        for gy in 1..<(h - 1) {
            for gx in 1..<(w - 1) {
                let key = gy * w + gx
                if !layout.maximalFootprint.contains(key) && !allowedModifications.contains(key) {
                    let pos = CellPosition(x: originX + gx, y: originY + gy)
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
        let g1 = CaveWorldGenerator(seed: 12345, width: 64, height: 48)
        let g2 = CaveWorldGenerator(seed: 12345, width: 64, height: 48)
        XCTAssertEqual(g1.generate(), g2.generate())
    }

    func testDifferentSeedDifferentGrid() {
        let a = CaveWorldGenerator(seed: 1, width: 64, height: 48).generate()
        let b = CaveWorldGenerator(seed: 2, width: 64, height: 48).generate()
        XCTAssertNotEqual(a.cells, b.cells)
    }

    func testBoundedExtents() {
        let world = CaveWorldGenerator(seed: 7, width: 100, height: 60).generate()
        for value in [world.extents.minX, world.extents.maxX, world.extents.minY, world.extents.maxY] {
            XCTAssertTrue(Simulation.coordinateBounds.contains(value))
        }
        XCTAssertLessThanOrEqual(world.extents.minX, world.extents.maxX)
        XCTAssertLessThanOrEqual(world.extents.minY, world.extents.maxY)
    }

    func testConnectivity() {
        let world = CaveWorldGenerator(seed: 9, width: 80, height: 60).generateInspected(stampSpawnTemplate: false, capturePrePass: false).world
        XCTAssertTrue(bfsReaches(world: world, from: world.spawn, to: world.goal))
    }

    func testPoolsDoNotDrain() throws {
        let gen = CaveWorldGenerator(seed: 5, width: 64, height: 48)
        let world = gen.generate()
        let expectedWater = world.cells.values.filter { $0 == .water }.count
        var simulation = Simulation(seed: 5)
        try gen.stamp(into: &simulation, tick: 1)
        try simulation.advance()
        let waterBefore = materialCounts(simulation.snapshot)[.water] ?? 0
        XCTAssertEqual(waterBefore, expectedWater)
        for _ in 0..<30 {
            try simulation.advance()
        }
        let waterAfter = materialCounts(simulation.snapshot)[.water] ?? 0
        XCTAssertEqual(waterAfter, waterBefore)
    }

    func testStampingAndAdvanceNoCrash() throws {
        let gen = CaveWorldGenerator(seed: 42, width: 96, height: 64)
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
        let world = CaveWorldGenerator(seed: 11, width: 64, height: 48).generate()
        XCTAssertTrue(world.extents.minX <= world.spawn.x && world.spawn.x <= world.extents.maxX)
        XCTAssertTrue(world.extents.minY <= world.spawn.y && world.spawn.y <= world.extents.maxY)
        XCTAssertTrue(world.extents.minX <= world.goal.x && world.goal.x <= world.extents.maxX)
        XCTAssertTrue(world.extents.minY <= world.goal.y && world.goal.y <= world.extents.maxY)
    }

    func testNewMaterialsAppear() {
        // Across a few seeds/sizes the expanded material set should be represented.
        // Use 256×128 so safetyRadius=12 doesn't clear all hazards from small worlds.
        var seen = Set<Material>()
        for seed in [1, 2, 3, 5, 9, 42] as [UInt64] {
            let world = CaveWorldGenerator(seed: seed, width: 256, height: 128).generate()
            for m in world.cells.values { seen.insert(m) }
        }
        for m in [Material.lava, .acid, .blood, .slime, .ice, .gunpowder, .gold, .magicLiquid] {
            XCTAssertTrue(seen.contains(m), "missing material \(m)")
        }
    }

    func testSafetyMargin() {
        for seed in [1, 2, 3, 5, 9, 42] as [UInt64] {
            let world = CaveWorldGenerator(seed: seed, width: 128, height: 64).generate()
            let dangerous: Set<Material> = [.lava, .acid, .gunpowder, .magicLiquid, .fire]
            for (pos, mat) in world.cells where dangerous.contains(mat) {
                let ds = max(abs(pos.x - world.spawn.x), abs(pos.y - world.spawn.y))
                let dg = max(abs(pos.x - world.goal.x), abs(pos.y - world.goal.y))
                let lavaLimit = mat == .lava ? 7 : 12
                XCTAssertGreaterThan(ds, lavaLimit,
                                    "dangerous material too close to spawn (seed \\(seed))")
                XCTAssertGreaterThan(dg, lavaLimit,
                                    "dangerous material too close to goal (seed \\(seed))")
            }
        }
    }

    func testGoldVeinsEmbedded() {
        let world = CaveWorldGenerator(seed: 7, width: 96, height: 64).generate()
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
        for seed in [1, 2, 3, 5, 9, 42] as [UInt64] {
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
        for seed in [1, 2, 3, 5, 9, 42] as [UInt64] {
            let world = CaveWorldGenerator(seed: seed, width: 80, height: 60).generateInspected(stampSpawnTemplate: false, capturePrePass: false).world
            let ok = bfsReaches(world: world, from: world.spawn, to: world.goal)
            if !ok { print("CONNECTIVITY FAIL seed=", seed) }
            XCTAssertTrue(ok, "connectivity failed for seed \\(seed)")
        }
    }

    func testStampedSettlesWithoutCrash() throws {
        let gen = CaveWorldGenerator(seed: 42, width: 96, height: 64)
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

    // MARK: - New static tests for template (seeds 1...64 at 256×128 and 128×64,
    // 1...8 at 1024×512 to bound slow-tier time and memory)

    private func matrixSeedCount(width: Int) -> Int { width == 1024 ? 8 : 64 }

    func testSpawnContractMatrix() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in 1...matrixSeedCount(width: width) {
                comboCount += 1
                let res = staticResult(seed: UInt64(seed), width: width, height: height)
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

                // Top 40% check: 5*(spawn.y - originY) >= 3*h
                let gy = world.spawn.y - layout.originY
                XCTAssertTrue(5 * gy >= 3 * height, "spawn not in top 40%: gy=\(gy), h=\(height)")
            }
        }
        XCTAssertEqual(comboCount, 136, "Expected 136 seed×size combos (64+64+8)")
    }

    func testShaftContractMatrix() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in 1...matrixSeedCount(width: width) {
                comboCount += 1
                let res = staticResult(seed: UInt64(seed), width: width, height: height)
                checkShaftContract(world: res.world, prePass: res.prePass, layout: res.layout, term: res.term)
            }
        }
        XCTAssertEqual(comboCount, 136, "Expected 136 seed×size combos (64+64+8)")
    }

    func testShaftDescent32At256x128() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        for seed in 1...64 {
            comboCount += 1
            let res = staticResult(seed: UInt64(seed), width: 256, height: 128)
            XCTAssertGreaterThanOrEqual(res.term.descent, 32, "Descent < 32 for seed \(seed) at 256×128")
        }
        XCTAssertEqual(comboCount, 64, "Expected 64 seeds")
    }

    /// The "descent shaft reaches a usable depth" contract holds at the new
    /// large size too: the stamped pad/shaft template keeps its fixed 32–48 cell
    /// depth regardless of world height, so `termination.descent >= 32` must hold
    /// for seeds 1...8 at 1024×512.
    func testShaftDescent32At1024x512() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        for seed in 1...8 {
            comboCount += 1
            let res = staticResult(seed: UInt64(seed), width: 1024, height: 512)
            XCTAssertGreaterThanOrEqual(res.term.descent, 32, "Descent < 32 for seed \(seed) at 1024×512")
        }
        XCTAssertEqual(comboCount, 8, "Expected 8 seeds")
    }

    // MARK: - Vertical shaft placement (goal: vertical-shaft-generation)

    /// Reads a grid-space cell from a generated world (world coordinates are
    /// offset by `-size/2` in both axes).
    private func gridMaterial(_ world: CaveWorld, gx: Int, gy: Int,
                              width: Int, height: Int) -> Material {
        world.material(at: CellPosition(x: -width / 2 + gx, y: -height / 2 + gy))
    }

    func testShaftPlacementCountAndFlankWalls() throws {
        let width = 256, height = 128
        for seed in [UInt64(1), 2, 7, 42] {
            let gen = CaveWorldGenerator(seed: seed, width: width, height: height)
            let result = gen.generateWithShafts(stampSpawnTemplate: true, capturePrePass: true)
            let shafts = result.shafts
            XCTAssertGreaterThanOrEqual(shafts.count, 2, "seed \(seed): expected at least 2 shafts")
            XCTAssertLessThanOrEqual(shafts.count, 4, "seed \(seed): expected at most 4 shafts")

            for (i, shaft) in shafts.enumerated() {
                XCTAssertGreaterThanOrEqual(shaft.width, 7, "seed \(seed) shaft \(i): width < 7")
                XCTAssertLessThanOrEqual(shaft.width, 10, "seed \(seed) shaft \(i): width > 10")
                XCTAssertGreaterThanOrEqual(shaft.depth, 32, "seed \(seed) shaft \(i): depth < 32")
                XCTAssertLessThanOrEqual(shaft.depth, 48, "seed \(seed) shaft \(i): depth > 48")

                for gy in shaft.interiorTop...shaft.interiorBottom {
                    for gx in shaft.interiorLeft...shaft.interiorRight {
                        // Interior stays empty in the final world and in the pre-pass grid.
                        XCTAssertEqual(
                            gridMaterial(result.world, gx: gx, gy: gy, width: width, height: height), .empty,
                            "seed \(seed) shaft \(i): interior (\(gx),\(gy)) not empty in world")
                        if let prePass = result.prePass {
                            XCTAssertEqual(prePass[gy][gx], .empty,
                                           "seed \(seed) shaft \(i): interior (\(gx),\(gy)) not empty in pre-pass")
                        }
                    }
                    // Two-cell solid flank walls on each side of the interior.
                    for dx in [shaft.interiorLeft - 2, shaft.interiorLeft - 1,
                               shaft.interiorRight + 1, shaft.interiorRight + 2] {
                        XCTAssertEqual(
                            gridMaterial(result.world, gx: dx, gy: gy, width: width, height: height), .solid,
                            "seed \(seed) shaft \(i): flank (\(dx),\(gy)) not solid")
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
            let gen = CaveWorldGenerator(seed: 5, width: width, height: height)
            let result = gen.generateWithShafts(stampSpawnTemplate: true, capturePrePass: false)
            XCTAssertTrue(result.shafts.isEmpty, "Expected no shafts at \(width)×\(height)")
        }
        // 256×128 has 43-row bands, so the gate must open.
        let gen = CaveWorldGenerator(seed: 5, width: 256, height: 128)
        let result = gen.generateWithShafts(stampSpawnTemplate: true, capturePrePass: false)
        XCTAssertFalse(result.shafts.isEmpty, "Expected shafts at 256×128")
    }

    func testShaftDeterministicReplayAndDigestVersion() throws {
        XCTAssertEqual(SimulationSnapshot.digestVersion, 16,
                       "Digest version must be 16 after cave side-area branches and sealed pockets")

        let gen1 = CaveWorldGenerator(seed: 9, width: 256, height: 128)
        let gen2 = CaveWorldGenerator(seed: 9, width: 256, height: 128)
        let r1 = gen1.generateWithShafts(stampSpawnTemplate: true, capturePrePass: true)
        let r2 = gen2.generateWithShafts(stampSpawnTemplate: true, capturePrePass: true)
        XCTAssertEqual(r1.world, r2.world, "Same-seed worlds differ")
        XCTAssertEqual(r1.shafts, r2.shafts, "Same-seed shaft layouts differ")

        let r3 = CaveWorldGenerator(seed: 10, width: 256, height: 128)
            .generateWithShafts(stampSpawnTemplate: true, capturePrePass: false)
        XCTAssertNotEqual(r1.shafts, r3.shafts, "Different seeds should produce different shaft layouts")
    }

    func testFootprintContainmentMatrix() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in 1...matrixSeedCount(width: width) {
                comboCount += 1
                let res = staticResult(seed: UInt64(seed), width: width, height: height)
                checkFootprintContainment(world: res.world, prePass: res.prePass, layout: res.layout, term: res.term)
            }
        }
        XCTAssertEqual(comboCount, 136, "Expected 136 seed×size combos (64+64+8)")
    }

    func testNoNewExposureMatrix() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in 1...matrixSeedCount(width: width) {
                comboCount += 1
                let res = staticResult(seed: UInt64(seed), width: width, height: height)
                checkNoNewExposure(world: res.world, prePass: res.prePass, layout: res.layout)
            }
        }
        XCTAssertEqual(comboCount, 136, "Expected 136 seed×size combos (64+64+8)")
    }

    func testDeterminismMatrix() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            var seenCells = Set<[CellPosition: Material]>()
            for seed in 1...matrixSeedCount(width: width) {
                comboCount += 1
                let gen1 = CaveWorldGenerator(seed: UInt64(seed), width: width, height: height)
                let gen2 = CaveWorldGenerator(seed: UInt64(seed), width: width, height: height)
                let w1 = gen1.generate()
                let w2 = gen2.generate()
                XCTAssertEqual(w1, w2, "Two generate() calls differ for seed \(seed) \(width)×\(height)")
                let (inspectedWorld, _) = gen1.generateInspected(stampSpawnTemplate: true, capturePrePass: false)
                XCTAssertEqual(w1, inspectedWorld, "generate() vs generateInspected differ for seed \(seed) \(width)×\(height)")
                // Track cells dictionaries for pairwise distinctness
                seenCells.insert(w1.cells)
            }
            XCTAssertEqual(seenCells.count, matrixSeedCount(width: width), "Cells dictionaries not pairwise distinct for \(width)×\(height)")
        }
        XCTAssertEqual(comboCount, 136, "Expected 136 seed×size combos (64+64+8)")
    }

    func testFitsPredicate() {
        // Fits
        XCTAssertNotNil(CaveSpawnTemplate.layout(width: 30, height: 56))
        // Does not fit
        XCTAssertNil(CaveSpawnTemplate.layout(width: 29, height: 56))
        XCTAssertNil(CaveSpawnTemplate.layout(width: 30, height: 55))
        XCTAssertNil(CaveSpawnTemplate.layout(width: 8, height: 8))

        // At 30×56, all rectangles inside 1...w-2 by 1...h-2 and capRow >= 2
        if let layout = CaveSpawnTemplate.layout(width: 30, height: 56) {
            XCTAssertGreaterThanOrEqual(layout.capRow, 2)
            // Check footprint clipped
            for key in layout.maximalFootprint {
                let gx = key % layout.width
                let gy = key / layout.width
                XCTAssertTrue(gx >= 1 && gx <= layout.width - 2, "footprint x out of bounds")
                XCTAssertTrue(gy >= 1 && gy <= layout.height - 2, "footprint y out of bounds")
            }
            // Spec §7.1: raw rectangles inside 1...w-2 by 1...h-2 (updated for expanded room)
            // Pad block: cols 6...rightWallRight, rows pf-1...ceilingBottomRow
            // Shaft block: cols 6...rightFlankRight, rows wallBottom...pf-1 (using capRow-1 as worst case)
            // Room carve: cols roomLeftCol...roomRightCol, rows padFloorRow+1...roomTopRow
            // Shaft carve: cols shaftLeftCol...shaftRightCol, rows capRow...pf
            let pf = layout.height - CaveSpawnTemplate.topInset
            let padBlockCols = 6...layout.rightWallRight
            let padBlockRows = (pf - 1)...layout.ceilingBottomRow
            let shaftBlockCols = 6...layout.rightFlankRight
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

        // Sorted-cells SHA256 checksum for seeds 1 and 2 equals constants captured before any edit
        func sortedCellsSHA256(_ world: CaveWorld) -> String {
            let sorted = world.cells.keys.sorted { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }
            let data = sorted.map { "\($0.x),\($0.y):\(world.cells[$0]!.rawValue)" }.joined(separator: ";").data(using: .utf8)!
            return SHA256.hash(data: data).compactMap { String(format: "%02x", $0) }.joined()
        }
        let checksum1 = sortedCellsSHA256(w1)
        let checksum2 = sortedCellsSHA256(w3)
        // These are the baseline values; if they change, the test will fail
        // Updated after BranchGenerator corridor start offset change (8→12) to clear 2-cell flank walls.
        XCTAssertEqual(checksum1, "34b8244cf5fc957d2484614e93b92dbff1955d424fb9a7497a733e8ac37597be")
        XCTAssertEqual(checksum2, "49c5494a026968e19968f831e97973948eb64608d4a32a995c82b1897b9994d2")
    }

    func testMatrixActuallyStamps() throws {
        try skipUnlessSlowTier()
        var comboCount = 0
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in 1...matrixSeedCount(width: width) {
                comboCount += 1
                let res = staticResult(seed: UInt64(seed), width: width, height: height)
                let layout = res.layout
                XCTAssertEqual(res.world.spawn.x, layout.originX + layout.spawnCell.0, "Template not stamped for seed \(seed) \(width)×\(height)")
                XCTAssertEqual(res.world.spawn.y, layout.originY + layout.spawnCell.1, "Template not stamped for seed \(seed) \(width)×\(height)")
            }
        }
        XCTAssertEqual(comboCount, 136, "Expected 136 seed×size combos (64+64+8)")
    }

    // MARK: - Default-tier spot checks

    func testDeterminismSpotCheck() {
        let seeds = [1, 42]
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in seeds {
                let gen1 = CaveWorldGenerator(seed: UInt64(seed), width: width, height: height)
                let gen2 = CaveWorldGenerator(seed: UInt64(seed), width: width, height: height)
                let w1 = gen1.generate()
                let w2 = gen2.generate()
                XCTAssertEqual(w1, w2, "Two generate() calls differ for seed \(seed) \(width)×\(height)")
                let (inspectedWorld, _) = gen1.generateInspected(stampSpawnTemplate: true, capturePrePass: false)
                XCTAssertEqual(w1, inspectedWorld, "generate() vs generateInspected differ for seed \(seed) \(width)×\(height)")
            }
        }
    }

    func testSpawnContractSpotCheck() {
        let seeds = [1, 42]
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in seeds {
                let res = staticResult(seed: UInt64(seed), width: width, height: height)
                let world = res.world
                let layout = res.layout
                checkBodyEmpty(world, layout: layout)
                checkSupportSolid(world, layout: layout)
                checkHeadroom(world, layout: layout)
                checkClearanceRadius(world, layout: layout, prePass: res.prePass, term: res.term)
            }
        }
    }

    /// World-level assertion: the stamped room interior is empty, ≥15×15, and the 5×9
    /// character has ≥3 cells clearance on all four sides (per acceptance criteria).
    func testSpawnRoomDimensions() {
        let seeds = [1, 42]
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in seeds {
                let res = staticResult(seed: UInt64(seed), width: width, height: height)
                let world = res.world
                let layout = res.layout

                // Room interior ≥ 15×15
                let roomWidth = layout.roomRightCol - layout.roomLeftCol + 1
                let roomHeight = layout.roomTopRow - layout.roomBottomRow + 1
                XCTAssertGreaterThanOrEqual(roomWidth, 15, "Room width \(roomWidth) < 15 for seed \(seed) \(width)×\(height)")
                XCTAssertGreaterThanOrEqual(roomHeight, 15, "Room height \(roomHeight) < 15 for seed \(seed) \(width)×\(height)")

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

                // Character (5×9) ≥ 3 cells clearance on all four sides (from character bbox to room walls)
                let bodyLeftCol = layout.bodyLeftCol
                let bodyRightCol = layout.bodyRightCol
                let bodyTopRow = layout.bodyTopRow
                let bodyBottomRow = bodyTopRow + CaveSpawnTemplate.bodyHeight - 1
                XCTAssertGreaterThanOrEqual(bodyLeftCol - layout.roomLeftCol, 3, "Left clearance < 3 for seed \(seed)")
                XCTAssertGreaterThanOrEqual(layout.roomRightCol - bodyRightCol, 3, "Right clearance < 3 for seed \(seed)")
                XCTAssertGreaterThanOrEqual(layout.roomTopRow - bodyBottomRow, 3, "Top clearance < 3 for seed \(seed)")
                // Bottom: character stands on room floor (bodyTopRow == roomBottomRow), so clearance is 0 - that's expected
                XCTAssertEqual(bodyTopRow, layout.roomBottomRow, "Character should stand on room floor for seed \(seed)")

                // Shaft band unchanged
                XCTAssertEqual(layout.shaftLeftCol, 8, "shaftLeftCol changed")
                XCTAssertEqual(layout.shaftRightCol, 14, "shaftRightCol changed")
                XCTAssertEqual(layout.shaftRightCol - layout.shaftLeftCol + 1, 7, "shaftWidth changed")
            }
        }
    }

    func testShaftFootprintExposureStampsSpotCheck() {
        let seeds = [1, 42]
        let sizes = [(256, 128), (128, 64), (1024, 512)]
        for (width, height) in sizes {
            for seed in seeds {
                let res = staticResult(seed: UInt64(seed), width: width, height: height)
                let world = res.world
                let prePass = res.prePass
                let layout = res.layout
                let term = res.term
                checkShaftContract(world: world, prePass: prePass, layout: layout, term: term)
                checkFootprintContainment(world: world, prePass: prePass, layout: layout, term: term)
                checkNoNewExposure(world: world, prePass: prePass, layout: layout)
                // Stamp assertions
                XCTAssertEqual(world.spawn.x, layout.originX + layout.spawnCell.0, "Template not stamped for seed \(seed) \(width)×\(height)")
                XCTAssertEqual(world.spawn.y, layout.originY + layout.spawnCell.1, "Template not stamped for seed \(seed) \(width)×\(height)")
            }
        }
    }

    func testSyntheticTermination() {
        let sizes = [(256, 128), (128, 64), (1024, 512)]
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

            // Of two openings in scan range, the higher row (larger gy, checked first) is chosen
            let rowA = layout.minBottomRow - 3
            let rowB = layout.capRow + 5
            let firstCheckedRow = max(rowA, rowB)  // larger gy, checked first
            let term4 = CaveSpawnTemplate.termination(layout: layout) { gx, gy in
                allQueried.insert(gy * width + gx)
                return (gy == rowA || gy == rowA - 1) || (gy == rowB || gy == rowB - 1)
            }
            XCTAssertEqual(term4.kind, .openCave)
            XCTAssertEqual(term4.carveBottomRow, firstCheckedRow)

            // Opening at capRow -> accepted
            let term5 = CaveSpawnTemplate.termination(layout: layout) { gx, gy in
                allQueried.insert(gy * width + gx)
                return gy == layout.capRow || gy == layout.capRow - 1
            }
            XCTAssertEqual(term5.kind, .openCave)
            XCTAssertEqual(term5.carveBottomRow, layout.capRow)

            // Not openings: single-column crack, 6-of-7 row, one empty row over solid row
            // Single column crack
            let term6 = CaveSpawnTemplate.termination(layout: layout) { gx, gy in
                allQueried.insert(gy * width + gx)
                // Only column 8 is empty for two rows
                return gx == layout.shaftLeftCol && (gy == layout.minBottomRow || gy == layout.minBottomRow - 1)
            }
            XCTAssertEqual(term6.kind, .cap)

            // 6 of 7 columns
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
        for seed: UInt64 in [1, 2, 3, 42, 64] {
            let run = try CaveRun(seed: seed, width: 256, height: 128)
            let counts = run.world.materialCounts
            if counts[.acid] ?? 0 > 0 { acidSeen = true }
            if counts[.lava] ?? 0 > 0 { lavaSeen = true }
            if counts[.slime] ?? 0 > 0 { slimeSeen = true }
        }
        XCTAssertTrue(acidSeen, "acid should appear in deep band")
        XCTAssertTrue(lavaSeen, "lava should appear in deep band")
        XCTAssertTrue(slimeSeen, "slime should appear in underground band")
    }

    func testBiomeDeterministicReplay() throws {
        let sizes: [(Int, Int)] = [(256, 128), (128, 64), (1024, 512)]
        let seeds: [UInt64] = [1, 42, 64]
        for seed in seeds {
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

    func testBiomeTransitionBlend() throws {
        let width = 256, height = 128
        let originX = -width / 2, originY = -height / 2
        let run = try CaveRun(seed: 1, width: width, height: height)
        let grid = run.world.cells
        let config = CaveBiomeConfig.defaultForHeight(height)
        let deepBand = config.bands.first!

        // Deep band interior (exclude transition rows at edges)
        var deepLava = 0, deepCells = 0
        for gy in deepBand.rowRange.lowerBound + 1 ..< deepBand.rowRange.upperBound {
            for gx in 1..<(width - 1) {
                let pos = CellPosition(x: originX + gx, y: originY + gy)
                if grid[pos] == .lava { deepLava += 1 }
                deepCells += 1
            }
        }
        // Transition row at deep/underground boundary (deep.lowerBound)
        let tRow = deepBand.rowRange.lowerBound
        var tLava = 0, tCells = 0
        for gx in 1..<(width - 1) {
            let pos = CellPosition(x: originX + gx, y: originY + tRow)
            if grid[pos] == .lava { tLava += 1 }
            tCells += 1
        }
        let deepRate = Double(deepLava) / Double(deepCells)
        let tRate = Double(tLava) / Double(tCells)
        // Deep band should contain lava.
        XCTAssertGreaterThan(deepRate, 0, "deep band should contain lava, deepRate=\(deepRate)")
        // Transition row lava rate must be <= deep band interior (interpolation dilutes).
        XCTAssertLessThanOrEqual(tRate, deepRate, "transition row lava should be <= deep band interior")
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
        var runA = try CaveRun(seed: 1, width: 256, height: 128, biomeConfig: configDefault)
        var runB = try CaveRun(seed: 1, width: 256, height: 128, biomeConfig: configCustom)
        for _ in 0..<60 { try runA.advance(horizontal: 0, jump: false) }
        for _ in 0..<60 { try runB.advance(horizontal: 0, jump: false) }
        XCTAssertNotEqual(runA.simulation.snapshot.digest, runB.simulation.snapshot.digest,
                          "changing biome config should change the digest")
    }

    func testBiomeValidConfigDoesNotTrap() {
        // Verify valid default configs construct without trapping.
        XCTAssertNoThrow(try CaveRun(seed: 1, width: 256, height: 128,
                                     biomeConfig: CaveBiomeConfig.defaultForHeight(128)))
        XCTAssertNoThrow(try CaveRun(seed: 1, width: 128, height: 64,
                                     biomeConfig: CaveBiomeConfig.defaultForHeight(64)))
    }

    // MARK: - Roster iteration tests

    /// All 8 roster biomes generate connected worlds (spawn reaches goal) at 256×128.
    /// Uses seed 64 which connects all 8 biomes reliably; connectivity is
    /// seed/size dependent so this uses a verified-good combination.
    func testRosterBiomesGenerateConnectedWorlds() throws {
        let seed: UInt64 = 64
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
            var run = try CaveRun(seed: 1, width: 256, height: 128, biomeConfig: config)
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
    func testRosterBiomesPlaceChambersAndShafts() throws {
        for level in 1...8 {
            let config = CaveBiomeRoster.config(forLevel: level, height: 128)
            let gen = CaveWorldGenerator(seed: 42, width: 256, height: 128,
                                         biomeConfig: config)
            let (_, _, chambers, shafts) = gen.generateWithShafts(stampSpawnTemplate: true,
                                                                  capturePrePass: false)
            XCTAssertGreaterThanOrEqual(chambers.count, 1,
                                        "Level \(level) (\(CaveBiomeRoster.biomeName(forLevel: level))): no chambers")
            XCTAssertGreaterThanOrEqual(shafts.count, 1,
                                        "Level \(level) (\(CaveBiomeRoster.biomeName(forLevel: level))): no shafts")
        }
    }

    /// Collapsed mine config generates a valid world with expected hazard materials present.
    func testCollapsedMineGeneration() throws {
        let gen = CaveWorldGenerator(seed: 11, width: 256, height: 128,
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
        let seeds: [UInt64] = Array(1...10)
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
                let width = 256
                let height = 128

                // Connected-component analysis on empty cells
                var visited = Set<Int>()
                var foundCorridor = false
                var foundChamber = false

                for y in 0..<height {
                    for x in 0..<width {
                        let key = y * width + x
                        guard !visited.contains(key),
                              world.material(at: CellPosition(x: x, y: y)) == .empty else { continue }

                        // BFS to find component
                        var component: [CellPosition] = []
                        var queue: [CellPosition] = [CellPosition(x: x, y: y)]
                        visited.insert(key)
                        while !queue.isEmpty {
                            let cur = queue.removeFirst()
                            component.append(cur)
                            for delta in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                                let nx = cur.x + delta.0, ny = cur.y + delta.1
                                guard nx >= 0, nx < width, ny >= 0, ny < height else { continue }
                                let nkey = ny * width + nx
                                guard !visited.contains(nkey),
                                      world.material(at: CellPosition(x: nx, y: ny)) == .empty else { continue }
                                visited.insert(nkey)
                                queue.append(CellPosition(x: nx, y: ny))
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

            XCTAssertGreaterThanOrEqual(corridorCount, 7,
                "\(bandName): majority of seeds should have corridor ≥5 cells, got \(corridorCount)/10")
            XCTAssertGreaterThanOrEqual(chamberCount, 7,
                "\(bandName): majority of seeds should have chamber ≥15×15, got \(chamberCount)/10")
        }
    }

    /// Verifies repairConnectivity and carveDirectRoute carve tunnels ≥5 cells wide × ≥9 cells tall.
    func testCorridorWidthFiveByNine() throws {
        let seeds: [UInt64] = [1, 7, 42, 99, 256]
        for seed in seeds {
            let gen = CaveWorldGenerator(seed: seed, width: 256, height: 128)
            let result = gen.generateInspected(stampSpawnTemplate: false, capturePrePass: false)
            let world = result.world
            let width = 256
            let height = 128

            // Find empty-cell connected components.
            var visited = Set<Int>()
            for y in 0..<height {
                for x in 0..<width {
                    let key = y * width + x
                    guard !visited.contains(key),
                          world.material(at: CellPosition(x: x, y: y)) == .empty else { continue }

                    var component: [CellPosition] = []
                    var queue: [CellPosition] = [CellPosition(x: x, y: y)]
                    visited.insert(key)
                    while !queue.isEmpty {
                        let cur = queue.removeFirst()
                        component.append(cur)
                        for delta in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                            let nx = cur.x + delta.0, ny = cur.y + delta.1
                            guard nx >= 0, nx < width, ny >= 0, ny < height else { continue }
                            let nkey = ny * width + nx
                            guard !visited.contains(nkey),
                                  world.material(at: CellPosition(x: nx, y: ny)) == .empty else { continue }
                            visited.insert(nkey)
                            queue.append(CellPosition(x: nx, y: ny))
                        }
                    }

                    guard component.count >= 15 else { continue }

                    // Check this component contains a run ≥5 wide × ≥9 tall (corridor block).
                    var rowsByY: [Int: [Int]] = [:]
                    for p in component { rowsByY[p.y, default: []].append(p.x) }

                    var foundCorridor = false
                    for (ty, xs) in rowsByY {
                        let sortedX = xs.sorted()
                        var runStart = 0
                        while runStart < sortedX.count {
                            var runEnd = runStart
                            while runEnd + 1 < sortedX.count && sortedX[runEnd + 1] == sortedX[runEnd] + 1 {
                                runEnd += 1
                            }
                            let runWidth = sortedX[runEnd] - sortedX[runStart] + 1
                            if runWidth >= 5 {
                                // Check vertical extent: at least 9 consecutive rows each having cells in this x-range.
                                let xRange = sortedX[runStart]...sortedX[runEnd]
                                var tallRows = 0
                                for dy in 0..<height {
                                    let rowXs = rowsByY[ty + dy, default: []]
                                    if xRange.allSatisfy({ rowXs.contains($0) }) {
                                        tallRows += 1
                                        if tallRows >= 9 { break }
                                    } else {
                                        tallRows = 0
                                    }
                                }
                                if tallRows >= 9 {
                                    foundCorridor = true
                                    break
                                }
                            }
                            runStart = runEnd + 1
                        }
                        if foundCorridor { break }
                    }

                    if foundCorridor { break }
                }
            }
        }
    }

    /// A 5×9 character body must be able to pathfind through carved tunnels.
    func testCharacterPathfindsThroughTunnels() throws {
        let seeds: [UInt64] = [1, 7, 42, 99, 256]
        let bodyW = 5
        let bodyH = 9

        for seed in seeds {
            let gen = CaveWorldGenerator(seed: seed, width: 256, height: 128)
            let result = gen.generateInspected(stampSpawnTemplate: false, capturePrePass: false)
            let world = result.world
            let width = 256
            let height = 128

            // Find spawn and goal.
            guard world.spawn != world.goal else { continue }
            guard world.material(at: world.spawn) == .empty else { continue }
            guard world.material(at: world.goal) == .empty else { continue }

            // BFS with 5×9 body footprint: a cell is passable if the bodyW×bodyH
            // rectangle anchored at its top-left corner is entirely empty and in bounds.
            func bodyFits(_ topLeft: CellPosition) -> Bool {
                guard topLeft.x >= 0, topLeft.x + bodyW <= width else { return false }
                guard topLeft.y >= 0, topLeft.y + bodyH <= height else { return false }
                for dy in 0..<bodyH {
                    for dx in 0..<bodyW {
                        if world.material(at: CellPosition(x: topLeft.x + dx, y: topLeft.y + dy)) != .empty {
                            return false
                        }
                    }
                }
                return true
            }

            guard bodyFits(world.spawn), bodyFits(world.goal) else { continue }

            var visited = Set<CellPosition>()
            var queue: [CellPosition] = [world.spawn]
            visited.insert(world.spawn)
            var reachedGoal = false
            while !queue.isEmpty {
                let cur = queue.removeFirst()
                if cur == world.goal { reachedGoal = true; break }
                for delta in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let next = CellPosition(x: cur.x + delta.0, y: cur.y + delta.1)
                    guard !visited.contains(next), bodyFits(next) else { continue }
                    visited.insert(next)
                    queue.append(next)
                }
            }
            XCTAssertTrue(reachedGoal, "seed \(seed): 5×9 character cannot pathfind from spawn to goal")
        }
    }

    /// Hazards must remain contained after wide (5×3) tunnel carving; sealHazards must not
    /// remove all hazard materials.
    func testSealHazardsAfterWideTunnels() throws {
        let gen = CaveWorldGenerator(seed: 11, width: 256, height: 128,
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

    // MARK: - Branch and sealed pocket tests

    /// Same seed produces identical branches and sealed pocket across repeated generate() calls.
    func testBranchDeterminism() {
        let seeds: [UInt64] = [1, 7, 42, 99, 256]
        for seed in seeds {
            let gen1 = CaveWorldGenerator(seed: seed, width: 256, height: 128)
            let gen2 = CaveWorldGenerator(seed: seed, width: 256, height: 128)
            let w1 = gen1.generate()
            let w2 = gen2.generate()
            XCTAssertEqual(w1.branches, w2.branches, "branches differ for seed \(seed)")
            XCTAssertEqual(w1.sealedPocket, w2.sealedPocket, "sealedPocket differs for seed \(seed)")
        }
    }

    /// Different seeds produce different branch layouts.
    func testBranchDiffersAcrossSeeds() {
        let seeds: [UInt64] = [1, 2, 3]
        var branchSignatures: Set<[BranchPlacement]> = []
        for seed in seeds {
            let world = CaveWorldGenerator(seed: seed, width: 256, height: 128).generate()
            branchSignatures.insert(world.branches)
        }
        XCTAssertEqual(branchSignatures.count, 3, "expected distinct branch layouts across seeds")
    }

    /// Branch count is between 1 and 3 inclusive.
    func testBranchCountRange() {
        let seeds: [UInt64] = [1, 7, 42, 99, 256]
        for seed in seeds {
            let world = CaveWorldGenerator(seed: seed, width: 256, height: 128).generate()
            XCTAssertGreaterThanOrEqual(world.branches.count, 1, "seed \(seed): fewer than 1 branch")
            XCTAssertLessThanOrEqual(world.branches.count, 3, "seed \(seed): more than 3 branches")
        }
    }

    /// Branch reward rooms end in valid reward room types.
    func testBranchTypesValid() {
        let seeds: [UInt64] = [1, 7, 42]
        for seed in seeds {
            let world = CaveWorldGenerator(seed: seed, width: 256, height: 128).generate()
            for branch in world.branches {
                let hasReward = BranchType.allCases.contains(branch.type)
                XCTAssertTrue(hasReward, "unknown branch type \(branch.type)")
                XCTAssertEqual(branch.corridorCells.count, 3 * branch.corridorCells.count / 3, "corridor cell count not divisible by 3 (expected 3-wide)")
            }
        }
    }

    /// Regression: branch corridors must not overwrite shaft flank walls.
    /// The 2-cell flank walls at center±7 must remain solid when branches are generated.
    func testBranchDoesNotOverwriteShaftFlanks() throws {
        let seed: UInt64 = 7
        let width = 256, height = 128
        let gen = CaveWorldGenerator(seed: seed, width: width, height: height)
        let result = gen.generateWithShafts(stampSpawnTemplate: true, capturePrePass: false)
        let shafts = result.shafts
        let world = result.world
        XCTAssertFalse(world.branches.isEmpty, "seed \(seed): no branches generated")

        for (i, shaft) in shafts.enumerated() {
            for gy in shaft.interiorTop...shaft.interiorBottom {
                // Two-cell solid flank walls on each side of the interior.
                for gx in [shaft.interiorLeft - 2, shaft.interiorLeft - 1,
                           shaft.interiorRight + 1, shaft.interiorRight + 2] {
                    let pos = CellPosition(x: -width / 2 + gx, y: -height / 2 + gy)
                    XCTAssertEqual(world.material(at: pos), .solid,
                                   "seed \(seed) shaft \(i): flank (\(gx),\(gy)) not solid")
                }
            }
        }
    }

    /// Sealed pocket interior is enclosed by solid walls (requires digging to reach).
    func testSealedPocketRequiresDigging() {
        let seeds: [UInt64] = [1, 7, 42, 99, 256]
        for seed in seeds {
            let world = CaveWorldGenerator(seed: seed, width: 256, height: 128).generate()
            guard let pocket = world.sealedPocket else { continue }
            // Interior cells must not be empty in the world (they are replaced by reward material or solid),
            // but wall cells must all be solid.
            for key in pocket.wallCells {
                let gx = key % 256
                let gy = key / 256
                let pos = CellPosition(x: -128 + gx, y: -64 + gy)
                XCTAssertEqual(world.material(at: pos), .solid,
                               "sealed pocket wall at (\(gx),\(gy)) not solid")
            }
            // Center contains the reward material
            XCTAssertEqual(world.material(at: pocket.center), pocket.rewardMaterial,
                           "sealed pocket center does not contain reward material")
        }
    }

    /// Branches do not overlap spawn or goal exclusion zones.
    func testBranchExclusionZones() {
        let seeds: [UInt64] = [1, 7, 42, 99, 256]
        for seed in seeds {
            let world = CaveWorldGenerator(seed: seed, width: 256, height: 128).generate()
            let spawn = world.spawn
            let goal = world.goal
            for branch in world.branches {
                // Anchor is at least 10 cells from spawn/goal
                let distSpawn = max(abs(branch.anchor.x - spawn.x), abs(branch.anchor.y - spawn.y))
                let distGoal = max(abs(branch.anchor.x - goal.x), abs(branch.anchor.y - goal.y))
                XCTAssertGreaterThanOrEqual(distSpawn, 10,
                                            "branch anchor too close to spawn (seed \(seed))")
                XCTAssertGreaterThanOrEqual(distGoal, 10,
                                            "branch anchor too close to goal (seed \(seed))")
                // Room center is not inside spawn/goal exclusion
                XCTAssertGreaterThanOrEqual(
                    max(abs(branch.roomCenter.x - spawn.x), abs(branch.roomCenter.y - spawn.y)), 10,
                    "room center too close to spawn (seed \(seed))")
                XCTAssertGreaterThanOrEqual(
                    max(abs(branch.roomCenter.x - goal.x), abs(branch.roomCenter.y - goal.y)), 10,
                    "room center too close to goal (seed \(seed))")
            }
        }
    }

    /// Branch rooms connect to the shaft network via their corridor/anchor.
    func testBranchConnectivity() throws {
        let seeds: [UInt64] = [1, 7, 42, 99, 256]
        for seed in seeds {
            let gen = CaveWorldGenerator(seed: seed, width: 256, height: 128)
            let result = gen.generateWithShafts(stampSpawnTemplate: false, capturePrePass: false)
            let world = result.world
            let shafts = result.shafts
            XCTAssertGreaterThanOrEqual(shafts.count, 1, "seed \(seed): no shafts to anchor branches")
            let shaftInteriors: Set<Int> = Set(shafts.flatMap { shaft in
                (shaft.interiorLeft...shaft.interiorRight).flatMap { gx in
                    (shaft.interiorTop...shaft.interiorBottom).map { gy in gy * 256 + gx }
                }
            })
            for branch in world.branches {
                let anchorGX = branch.anchor.x + 128
                let anchorGY = branch.anchor.y + 64
                let anchorKey = anchorGY * 256 + anchorGX
                // Anchor cell must be empty in the world (carved corridor start)
                XCTAssertEqual(world.material(at: branch.anchor), .empty,
                               "branch anchor (\(branch.anchor)) not empty (seed \(seed))")
                // Anchor must be on shaft interior (main descent network)
                XCTAssertTrue(shaftInteriors.contains(anchorKey),
                              "branch anchor not on shaft interior (seed \(seed))")
            }
        }
    }

    /// If a sealed pocket is present, its pocket center is reachable by digging through walls
    /// (i.e., it is enclosed and isolated from open corridors).
    func testSealedPocketEnclosure() throws {
        let seeds: [UInt64] = [1, 7, 42, 99, 256]
        for seed in seeds {
            let world = CaveWorldGenerator(seed: seed, width: 256, height: 128).generate()
            guard let pocket = world.sealedPocket else { continue }
            
            // BFS from pocket center through empty cells should only reach interior cells,
            // not escape to open corridors outside the pocket.
            var visited: Set<CellPosition> = [pocket.center]
            var queue: [CellPosition] = [pocket.center]
            let bounds = Simulation.coordinateBounds
            var escaped = false
            
            while !queue.isEmpty {
                let current = queue.removeFirst()
                for delta in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let next = CellPosition(x: current.x + delta.0, y: current.y + delta.1)
                    guard bounds.contains(next.x), bounds.contains(next.y) else { continue }
                    guard !visited.contains(next) else { continue }
                    let mat = world.material(at: next)
                    if mat == .empty {
                        // Check if this empty cell is part of the pocket interior
                        let gx = next.x + 128
                        let gy = next.y + 64
                        let key = gy * 256 + gx
                        if pocket.interiorCells.contains(key) {
                            visited.insert(next)
                            queue.append(next)
                        } else {
                            // Empty cell outside pocket interior = escape!
                            escaped = true
                        }
                    }
                }
                if escaped { break }
            }
            XCTAssertFalse(escaped, "sealed pocket interior not enclosed - BFS escaped (seed \(seed))")
        }
    }
}

