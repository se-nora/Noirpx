@testable import SimulationCore
import XCTest

/// The boss arena stamped into level 8: its template, its seal, and the open
/// route that leads to its door.
final class BossArenaGenerationTests: XCTestCase {
    /// Seeds whose spawn is walled in by the rock around its shaft, so the route
    /// to the door has to be carved out of it.
    private static let cappedSeeds: [UInt64] = [11, 271]
    private static let landingFloorSeeds: [UInt64] = [274, 282]
    private static let baseSeeds: [UInt64] = [1, 2, 3, 7, 42, 99, 1234, 0xDEAD_BEEF] + cappedSeeds + landingFloorSeeds
    private static let worldWidth = 1024
    private static let worldHeight = 512

    /// The level-8 worlds of `baseSeeds`, generated once for the whole suite.
    private static let worlds: [(base: UInt64, world: CaveWorld)] = baseSeeds.map {
        ($0, generator(base: $0, level: 8, includesBossArena: true).generate())
    }

    /// The generator a run uses for a level: the same seed mix and biome bands.
    private static func generator(base: UInt64, level: Int, width: Int = worldWidth, height: Int = worldHeight,
                                  includesBossArena: Bool) -> CaveWorldGenerator {
        let seed = level == 1 ? base : base &+ 0x9e37_79b9_7f4a_7c15 &* UInt64(level)
        return CaveWorldGenerator(seed: seed, width: width, height: height,
                                  biomeConfig: CaveBiomeRoster.config(forLevel: level, height: height),
                                  includesBossArena: includesBossArena)
    }

    /// The template written out by hand, as (rows, runs of wall `#` and open
    /// `.` cells from the door side), so a change of `BossArena` shows up here.
    private static let template: [(rows: Range<Int>, runs: [(Character, Int)])] = [
        (0..<3, [("#", 104)]),
        (3..<6, [("#", 89), (".", 12), ("#", 3)]),
        (6..<9, [("#", 83), (".", 18), ("#", 3)]),
        (9..<21, [(".", 101), ("#", 3)]),
        (21..<53, [("#", 3), (".", 98), ("#", 3)]),
        (53..<56, [("#", 104)])
    ]

    /// Checks every cell of the arena's rect against `template`.
    private func assertMatchesTemplate(_ arena: BossArena, _ label: String,
                                       material: (CellPosition) -> Material?) {
        XCTAssertEqual(Self.template.reduce(0) { $0 + $1.rows.count }, 56)
        for (rows, runs) in Self.template {
            let line = runs.flatMap { Array(repeating: $0.0, count: $0.1) }
            XCTAssertEqual(line.count, 104)
            for row in rows {
                let actual = (0..<104).map { column -> Character in
                    let x = arena.originX + (arena.mirrored ? 103 - column : column)
                    switch material(CellPosition(x: x, y: arena.originY + row)) {
                    case .sanctuaryWall: return "#"
                    case .empty: return "."
                    default: return "?"
                    }
                }
                XCTAssertEqual(String(actual), String(line), "\(label), template row \(row)")
            }
        }
    }

    // MARK: - Geometry

    func testTemplateGeometryInBothOrientations() {
        let plain = BossArena(originX: 100, originY: -227, mirrored: false)
        let mirrored = BossArena(originX: 100, originY: -227, mirrored: true)
        for arena in [plain, mirrored] {
            let label = "mirrored \(arena.mirrored)"
            XCTAssertEqual(arena.outerRect, CellRect(minX: 100, minY: -227, maxX: 203, maxY: -172), label)
            assertMatchesTemplate(arena, label) { arena.material(at: $0) }
            for outside in [(99, -200), (204, -200), (150, -228), (150, -171)] {
                XCTAssertNil(arena.material(at: CellPosition(x: outside.0, y: outside.1)), label)
            }
            XCTAssertEqual(arena.doorCells.count, 36, label)
            XCTAssertEqual(Set(arena.doorCells).count, 36, label)
            XCTAssertTrue(arena.doorCells.allSatisfy { arena.material(at: $0) == .empty }, label)
            XCTAssertEqual(Set(arena.doorCells.map(\.y)), Set((-218)...(-207)), label)
        }
        XCTAssertEqual(Set(plain.doorCells.map(\.x)), [100, 101, 102])
        XCTAssertEqual(Set(mirrored.doorCells.map(\.x)), [201, 202, 203])
        XCTAssertEqual(plain.doorCells.first, CellPosition(x: 100, y: -218))
        XCTAssertEqual(mirrored.doorCells.first, CellPosition(x: 201, y: -218))

        XCTAssertEqual(plain.bossHome, CellPosition(x: 143, y: -205))
        XCTAssertEqual(mirrored.bossHome, CellPosition(x: 144, y: -205))
        XCTAssertEqual(plain.addSpots.map(\.x), [120, 176, 136, 160])
        XCTAssertEqual(mirrored.addSpots.map(\.x), [181, 125, 165, 141])
        XCTAssertEqual(Set((plain.addSpots + mirrored.addSpots).map(\.y)), [-218])
        XCTAssertEqual(plain.rewardPosition, CellPosition(x: 152, y: -218))
        XCTAssertEqual(mirrored.rewardPosition, CellPosition(x: 151, y: -218))
    }

    func testBossAndAddBodiesStandInOpenCells() {
        for mirrored in [false, true] {
            let arena = BossArena(originX: -50, originY: -227, mirrored: mirrored)
            let bodies = [(arena.bossHome, 17, 13)] + arena.addSpots.map { ($0, 3, 3) } + [(arena.rewardPosition, 1, 1)]
            for (origin, width, height) in bodies {
                for x in origin.x..<(origin.x + width) {
                    for y in origin.y..<(origin.y + height) {
                        XCTAssertEqual(arena.material(at: CellPosition(x: x, y: y)), .empty,
                                       "body at \(origin), mirrored \(mirrored)")
                    }
                }
            }
        }
    }

    func testContainsBodyNeedsTheWholeBodyInside() {
        let plain = BossArena(originX: 0, originY: 0, mirrored: false)
        // Standing just inside the door, one column earlier, and under the roof.
        XCTAssertTrue(plain.containsBody(origin: CellPosition(x: 3, y: 9)))
        XCTAssertFalse(plain.containsBody(origin: CellPosition(x: 2, y: 9)))
        XCTAssertTrue(plain.containsBody(origin: CellPosition(x: 40, y: 44)))
        XCTAssertFalse(plain.containsBody(origin: CellPosition(x: 40, y: 45)))
        // The exit well and the far wall.
        XCTAssertTrue(plain.containsBody(origin: CellPosition(x: 96, y: 3)))
        XCTAssertFalse(plain.containsBody(origin: CellPosition(x: 97, y: 3)))
        XCTAssertFalse(plain.containsBody(origin: CellPosition(x: 88, y: 3)))
        XCTAssertFalse(plain.containsBody(origin: CellPosition(x: 40, y: 8)))

        let mirrored = BossArena(originX: 0, originY: 0, mirrored: true)
        XCTAssertTrue(mirrored.containsBody(origin: CellPosition(x: 96, y: 9)))
        XCTAssertFalse(mirrored.containsBody(origin: CellPosition(x: 97, y: 9)))
        XCTAssertTrue(mirrored.containsBody(origin: CellPosition(x: 3, y: 3)))
        XCTAssertFalse(mirrored.containsBody(origin: CellPosition(x: 2, y: 3)))
        XCTAssertFalse(mirrored.containsBody(origin: CellPosition(x: 11, y: 3)))
    }

    // MARK: - Generated worlds

    func testEverySeedHasOneArenaAndRepeats() throws {
        for (base, world) in Self.worlds {
            let arena = try XCTUnwrap(world.arena, "seed \(base) has no arena")
            // The well's feet row is the exit band row.
            XCTAssertEqual(arena.originY + 3,
                           world.extents.minY + Self.worldHeight / CaveRun.completionBandFraction, "seed \(base)")
            let again = Self.generator(base: base, level: 8, includesBossArena: true).generate()
            XCTAssertTrue(again == world, "seed \(base) generated two different worlds")
        }
    }

    func testArenaMatchesTheTemplateAndOverlapsNothing() throws {
        for (base, world) in Self.worlds {
            let arena = try XCTUnwrap(world.arena, "seed \(base)")
            assertMatchesTemplate(arena, "seed \(base)") { world.material(at: $0) }
            let placed = world.vaults.map { $0.wallCells.union($0.interiorCells) }
                + world.structures.map { $0.wallCells.union($0.interiorMaterials.keys) }
            for key in placed.reduce(into: Set<Int>(), { $0.formUnion($1) }) {
                let position = CellPosition(x: world.extents.minX + key % Self.worldWidth,
                                            y: world.extents.minY + key / Self.worldWidth)
                XCTAssertFalse(arena.outerRect.contains(position), "seed \(base): \(position) is in the arena")
            }
        }
    }

    func testClosedDoorSealsTheArena() throws {
        for (base, world) in Self.worlds {
            let arena = try XCTUnwrap(world.arena, "seed \(base)")
            let field = Field(world)
            for x in world.extents.minX...world.extents.maxX {
                XCTAssertEqual(world.material(at: CellPosition(x: x, y: world.extents.minY)), .sanctuaryWall,
                               "seed \(base): the floor of the world can be dug out at x \(x)")
            }
            // Everything that can be dug counts as open; only the door is closed.
            var diggable = field.materials.map { !$0.isIndestructible }
            for cell in arena.doorCells { diggable[field.key(cell)] = false }
            let inside = field.reach(from: field.key(arena.rewardPosition), through: diggable)
            let outside = field.reach(from: field.key(world.spawn), through: diggable)
            let rect = arena.outerRect
            for key in diggable.indices {
                let position = field.position(key)
                if inside[key] { XCTAssertTrue(rect.contains(position), "seed \(base): \(position) leaks out") }
                if outside[key] { XCTAssertFalse(rect.contains(position), "seed \(base): \(position) leaks in") }
            }
            // With the door open the two sides are one.
            for cell in arena.doorCells { diggable[field.key(cell)] = true }
            XCTAssertTrue(field.reach(from: field.key(world.spawn), through: diggable)[field.key(arena.rewardPosition)])
        }
    }

    func testOpenRouteFromSpawnToDoorAndGoal() throws {
        for (base, world) in Self.worlds {
            let arena = try XCTUnwrap(world.arena, "seed \(base)")
            let field = Field(world)
            let open = field.materials.map { $0 == .empty }
            let bodies = field.reach(from: field.key(world.spawn), through: field.bodyBoxes(in: open))
            XCTAssertTrue(bodies[field.key(insideDoor(arena))], "seed \(base): no open body route to the door")
            let cells = field.reach(from: field.key(world.spawn), through: open)
            XCTAssertTrue(cells[field.key(world.goal)], "seed \(base): the goal is cut off")
        }
    }

    /// A character that fell to the bottom of the level can still climb to the
    /// door on one levitation charge between footholds.
    func testDoorIsReachableFromTheBottomRow() throws {
        var seedsWithoutStart: [UInt64] = []
        for (base, world) in Self.worlds {
            let arena = try XCTUnwrap(world.arena, "seed \(base)")
            let field = Field(world)
            let boxes = field.bodyBoxes(in: field.materials.map { !$0.blocksCharacter })
            let reached = field.reach(from: field.key(world.spawn), through: boxes)
            let bandRow = Self.worldHeight / CaveRun.completionBandFraction
            let rect = arena.outerRect
            // The arena's own exit well is in the band too, and past the door.
            let footholds = (0..<((bandRow + 1) * Self.worldWidth)).filter { key in
                let position = field.position(key)
                return reached[key] && field.isSupported(key)
                    && (position.x > rect.maxX || position.x + FixtureCharacter.width <= rect.minX)
            }
            guard let lowest = footholds.first.map({ $0 / Self.worldWidth }) else {
                seedsWithoutStart.append(base)
                continue
            }
            // One start per unbroken stretch of footholds: the rest walk to it.
            let row = footholds.filter { $0 / Self.worldWidth == lowest }
            let starts = row.filter { !row.contains($0 - 1) }
            let door = field.key(insideDoor(arena))
            for start in starts {
                XCTAssertTrue(field.canClimb(from: start, to: door, through: boxes, charge: 180),
                              "seed \(base): stuck at \(field.position(start)), door at \(field.position(door))")
            }
        }
        print("BossArena: seeds without a foothold in the exit band: \(seedsWithoutStart)")
        XCTAssertLessThan(seedsWithoutStart.count, Self.baseSeeds.count, "no seed exercised the climb")
    }

    /// The climb search counts one cell per unit of charge; the real character
    /// does at least as well.
    func testFullChargeClimbsAtLeastTheSearchBudget() throws {
        XCTAssertEqual(FixtureCharacter.maxLevitationEnergy, 180)
        var simulation = Simulation(seed: 42)
        for x in -30...30 {
            try simulation.enqueue(.init(tick: 1, position: .init(x: x, y: -2), material: .solid))
        }
        try simulation.advance(activeChunks: ChunkRegion(x: 100...100, y: 100...100))
        var character = FixtureCharacter(position: CellPosition(x: 0, y: -1))
        // Levitation only engages in the air, so the climb starts with a jump.
        for tick in 1...FixtureCharacter.maxLevitationEnergy {
            try character.advance(snapshot: simulation.snapshot, horizontal: 0, jump: tick == 1, heldJump: true)
        }
        XCTAssertGreaterThanOrEqual(character.position.y - -1, 180)
    }

    func testNoLooseMaterialBesideTheDoor() throws {
        for (base, world) in Self.worlds {
            let arena = try XCTUnwrap(world.arena, "seed \(base)")
            for row in 9..<21 {
                let cell = CellPosition(x: arena.mirrored ? arena.originX + 104 : arena.originX - 1,
                                        y: arena.originY + row)
                let material = world.material(at: cell)
                XCTAssertTrue([.empty, .static].contains(material.properties.phase),
                              "seed \(base): \(material) beside the door at \(cell)")
            }
        }
    }

    // MARK: - Spawn shaft

    func testConnectorKeepOutGeometry() throws {
        let layout = try XCTUnwrap(CaveSpawnTemplate.layout(width: Self.worldWidth, height: Self.worldHeight))
        func contains(_ cells: Set<Int>, column: Int, row: Int) -> Bool {
            cells.contains(row * Self.worldWidth + column)
        }
        XCTAssertEqual(layout.capRow, 442)
        let capped = CaveSpawnTemplate.connectorKeepOut(
            layout: layout, termination: .init(kind: .cap, carveBottomRow: 442, wallBottomRow: 441, descent: 48))
        XCTAssertEqual(capped.count, 814)
        for column in 6...16 {
            XCTAssertTrue(contains(capped, column: column, row: 441), "cap floor, column \(column)")
            XCTAssertTrue(contains(capped, column: column, row: 451), "shaft, column \(column)")
        }
        for row in 442...450 {
            XCTAssertFalse(contains(capped, column: 6, row: row), "left flank, row \(row)")
            XCTAssertFalse(contains(capped, column: 16, row: row), "right flank, row \(row)")
        }

        let open = CaveSpawnTemplate.connectorKeepOut(
            layout: layout, termination: .init(kind: .openCave, carveBottomRow: 458, wallBottomRow: 459, descent: 32))
        XCTAssertEqual(open.count, 726)
        for column in 6...16 {
            XCTAssertFalse(contains(open, column: column, row: 457), "below the opening, column \(column)")
            XCTAssertTrue(contains(open, column: column, row: 458), "opening, column \(column)")
        }
    }

    func testArenaKeepsTheSpawnShaft() throws {
        for (base, world) in Self.worlds {
            let kind = try assertKeepsTheSpawnShaft(base: base, world: world)
            if Self.cappedSeeds.contains(base) { XCTAssertEqual(kind, .cap, "seed \(base)") }
            if Self.landingFloorSeeds.contains(base) { XCTAssertEqual(kind, .openCave, "seed \(base)") }
        }
    }

    /// Compares a level with the same level without an arena: the pad, the shaft
    /// and the end of the fall are untouched, and no fall became long. Returns
    /// how the shaft ends.
    @discardableResult
    private func assertKeepsTheSpawnShaft(base: UInt64, world: CaveWorld) throws -> CaveSpawnTemplate.Termination.Kind {
        let arena = try XCTUnwrap(world.arena, "seed \(base)")
        let plain = Self.generator(base: base, level: 8, includesBossArena: false).generateStructureInspected()
        let layout = try XCTUnwrap(CaveSpawnTemplate.layout(width: Self.worldWidth, height: Self.worldHeight))
        // Structures keep off the landing floor, a full row of rock that no
        // other pass reserves; the shaft opens ten rows above it.
        let landingRows = (432...448).filter { row in
            (1...30).allSatisfy {
                plain.excludedCells.contains(row * Self.worldWidth + $0) && plain.preStructureGrid[row][$0] == .solid
            }
        }
        XCTAssertLessThanOrEqual(landingRows.count, 1, "seed \(base): landing rows \(landingRows)")
        let termination: CaveSpawnTemplate.Termination
        var kept: Set<Int> = []
        if let landingRow = landingRows.first {
            let opening = landingRow + 10
            termination = .init(kind: .openCave, carveBottomRow: opening, wallBottomRow: opening + 1,
                                descent: layout.padFloorRow + 1 - opening)
            kept.formUnion((1...30).map { landingRow * Self.worldWidth + $0 })
        } else {
            termination = .init(kind: .cap, carveBottomRow: layout.capRow, wallBottomRow: layout.capRow - 1,
                                descent: layout.padFloorRow + 1 - layout.capRow)
        }
        kept.formUnion(CaveSpawnTemplate.connectorKeepOut(layout: layout, termination: termination))

        let field = Field(world)
        let plainField = Field(plain.world)
        for key in kept.sorted() where field.materials[key] != plainField.materials[key] {
            XCTFail("seed \(base): column \(key % Self.worldWidth), row \(key / Self.worldWidth) turned from "
                + "\(plainField.materials[key]) to \(field.materials[key])")
        }

        let bodies = field.bodyBoxes(in: field.materials.map { !$0.blocksCharacter })
        let plainBodies = plainField.bodyBoxes(in: plainField.materials.map { !$0.blocksCharacter })
        func drop(_ bodies: [Bool], column: Int) -> Int {
            var row = 490
            while row > 0, bodies[(row - 1) * Self.worldWidth + column] { row -= 1 }
            return 490 - row
        }
        for column in 8...10 {
            XCTAssertLessThanOrEqual(drop(bodies, column: column), max(drop(plainBodies, column: column), 57),
                                     "seed \(base): fall from the pad at column \(column)")
        }

        let rect = arena.outerRect
        for column in 0..<Self.worldWidth {
            var run = 0
            var longest = 0
            for row in 0..<Self.worldHeight {
                let key = row * Self.worldWidth + column
                run = bodies[key] && !plainBodies[key] && !rect.contains(field.position(key)) ? run + 1 : 0
                longest = max(longest, run)
            }
            XCTAssertLessThanOrEqual(longest, 200, "seed \(base): new shaft at column \(column)")
        }
        return termination.kind
    }

    // MARK: - Levels without an arena

    func testFlagOffLeavesEveryLevelWithoutAnArena() {
        for level in 1...8 {
            let world = Self.generator(base: 42, level: level, includesBossArena: false).generate()
            XCTAssertNil(world.arena, "level \(level)")
            XCTAssertNil(world.materialCounts[.sanctuaryWall], "level \(level)")
        }
    }

    func testArenaKeepsSpawnGoalVaultsAndStructures() throws {
        let (base, world) = try XCTUnwrap(Self.worlds.first)
        let plain = Self.generator(base: base, level: 8, includesBossArena: false).generate()
        XCTAssertEqual(world.extents, plain.extents)
        XCTAssertEqual(world.spawn, plain.spawn)
        XCTAssertEqual(world.goal, plain.goal)
        XCTAssertEqual(world.vaults, plain.vaults)
        XCTAssertEqual(world.structures, plain.structures)
    }

    func testTooSmallWorldHasNoArena() {
        for (width, height) in [(1023, 512), (1024, 511), (256, 128)] {
            let flagged = Self.generator(base: 42, level: 8, width: width, height: height, includesBossArena: true)
            let plain = Self.generator(base: 42, level: 8, width: width, height: height, includesBossArena: false)
            let world = flagged.generate()
            XCTAssertNil(world.arena, "\(width)x\(height)")
            XCTAssertTrue(world == plain.generate(), "\(width)x\(height) changed without an arena")
        }
    }

    func testNoFreePositionLeavesTheGridUnchanged() {
        let generator = Self.generator(base: 42, level: 8, includesBossArena: true)
        let original = [[Material]](repeating: [Material](repeating: .solid, count: Self.worldWidth),
                                    count: Self.worldHeight)
        var grid = original
        // One blocked column every 100 cells leaves no room for 104.
        let row = 40 * Self.worldWidth
        let blocked = Set(stride(from: 50, to: Self.worldWidth, by: 100).map { row + $0 })
        XCTAssertNil(BossArenaPlacer(generator: generator).place(grid: &grid, spawn: (512, 480), goal: (512, 300),
                                                                 excluded: [blocked]))
        XCTAssertTrue(grid == original)
    }

    // MARK: - Placement sweep

    func testPlacementSucceedsOnThreeHundredSeeds() throws {
        try skipUnlessSlowTier()
        var failures: [UInt64] = []
        var slowest: (base: UInt64, time: Duration) = (0, .zero)
        var total = Duration.zero
        let clock = ContinuousClock()
        for base in UInt64(1)...300 {
            let generator = Self.generator(base: base, level: 8, includesBossArena: true)
            var world: CaveWorld?
            let time = clock.measure { world = generator.generate() }
            total += time
            if world?.arena == nil { failures.append(base) }
            if time > slowest.time { slowest = (base, time) }
        }
        print("BossArena sweep: \(failures.count) failures of 300, failing seeds \(failures), "
            + "slowest seed \(slowest.base) in \(slowest.time), mean \(total / 300)")
        XCTAssertEqual(failures, [])
    }

    /// Every seed of the sweep whose spawn is walled in.
    func testArenaKeepsTheSpawnShaftOnEnclosedSeeds() throws {
        try skipUnlessSlowTier()
        let enclosed: [UInt64] = [
            11, 13, 19, 23, 24, 33, 39, 48, 62, 67, 78, 80, 89, 92, 114,
            117, 134, 135, 136, 141, 147, 154, 160, 184, 188, 190, 198, 204, 209, 214,
            215, 223, 226, 237, 242, 248, 261, 267, 270, 271, 274, 282, 284, 288, 299
        ]
        XCTAssertEqual(enclosed.count, 45)
        for base in enclosed {
            let world = Self.generator(base: base, level: 8, includesBossArena: true).generate()
            try assertKeepsTheSpawnShaft(base: base, world: world)
        }
    }

    /// The body position just past the door, feet on the main floor.
    private func insideDoor(_ arena: BossArena) -> CellPosition {
        CellPosition(x: arena.mirrored ? arena.originX + 96 : arena.originX + 3, y: arena.originY + 9)
    }
}

/// A world as a flat row-major array, with the searches the arena tests need.
private struct Field {
    let width: Int
    let height: Int
    let minX: Int
    let minY: Int
    let materials: [Material]

    init(_ world: CaveWorld) {
        width = world.extents.width
        height = world.extents.height
        minX = world.extents.minX
        minY = world.extents.minY
        var materials = [Material](repeating: .empty, count: width * height)
        for (position, material) in world.cells {
            materials[(position.y - minY) * width + position.x - minX] = material
        }
        self.materials = materials
    }

    func key(_ position: CellPosition) -> Int { (position.y - minY) * width + position.x - minX }

    func position(_ key: Int) -> CellPosition { CellPosition(x: minX + key % width, y: minY + key / width) }

    /// The cells one step away, inside the world.
    private func neighbours(_ key: Int) -> [Int] {
        var result: [Int] = []
        if key % width > 0 { result.append(key - 1) }
        if key % width < width - 1 { result.append(key + 1) }
        if key >= width { result.append(key - width) }
        if key + width < materials.count { result.append(key + width) }
        return result
    }

    func reach(from start: Int, through passable: [Bool]) -> [Bool] {
        var visited = [Bool](repeating: false, count: passable.count)
        guard passable[start] else { return visited }
        visited[start] = true
        var stack = [start]
        while let current = stack.popLast() {
            for next in neighbours(current) where passable[next] && !visited[next] {
                visited[next] = true
                stack.append(next)
            }
        }
        return visited
    }

    /// For every cell, whether a character body with that bottom-left cell
    /// covers only `open` cells of the world.
    func bodyBoxes(in open: [Bool]) -> [Bool] {
        let bodyWidth = FixtureCharacter.width
        let bodyHeight = FixtureCharacter.height
        // Open cells in an unbroken line to the right, then such lines upward.
        var run = [Int](repeating: 0, count: open.count)
        var fits = [Bool](repeating: false, count: open.count)
        var stacked = [Int](repeating: 0, count: width)
        for row in stride(from: height - 1, through: 0, by: -1) {
            for column in stride(from: width - 1, through: 0, by: -1) {
                let key = row * width + column
                run[key] = open[key] ? 1 + (column < width - 1 ? run[key + 1] : 0) : 0
                stacked[column] = run[key] >= bodyWidth ? stacked[column] + 1 : 0
                fits[key] = stacked[column] >= bodyHeight
            }
        }
        return fits
    }

    /// Whether something under the body's feet carries it.
    func isSupported(_ key: Int) -> Bool {
        key >= width && (0..<FixtureCharacter.width).contains { materials[key - width + $0].blocksCharacter }
    }

    /// Whether a body gets from `start` to `target` when a supported position
    /// restores `charge`, a step up or sideways in the air uses one unit, and
    /// a step down is free.
    func canClimb(from start: Int, to target: Int, through boxes: [Bool], charge: Int) -> Bool {
        var best = [Int](repeating: -1, count: boxes.count)
        best[start] = charge
        var queue = [start]
        var head = 0
        while head < queue.count {
            let current = queue[head]
            head += 1
            if current == target { return true }
            for next in neighbours(current) where boxes[next] {
                let remaining = isSupported(next) ? charge : best[current] - (next == current - width ? 0 : 1)
                guard remaining >= 0, remaining > best[next] else { continue }
                best[next] = remaining
                queue.append(next)
            }
        }
        return false
    }
}
