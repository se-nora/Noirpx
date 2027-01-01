import WorldTestSupport
import XCTest
@testable import SimulationCore

/// The last generation pass leaves no lava that can leak out of its pool.
final class CaveLavaContainmentTests: XCTestCase {
    /// The materials that may wall lava, written out so that the sweeps do not
    /// share the pass's own rule.
    private static let holding: Set<Material> = [.solid, .sanctuaryWall, .crystal, .sandstone,
                                                .denseRock, .volcanicRock, .metal, .glass]

    /// Lava cells with an open or loose cell beside or below them, or gunpowder
    /// anywhere around them, in row then column order.
    private func breaches(_ world: CaveWorld) -> [CellPosition] {
        let minX = -world.size.width / 2
        let minY = -world.size.height / 2
        let columns = minX..<(minX + world.size.width)
        let rows = minY..<(minY + world.size.height)
        return world.cells.filter { position, material in
            guard material == .lava else { return false }
            for dy in -1...1 {
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let x = position.x + dx
                    let y = position.y + dy
                    guard columns.contains(x), rows.contains(y) else { continue }
                    let neighbour = world.cells[CellPosition(x: x, y: y)] ?? .empty
                    if neighbour == .gunpowder { return true }
                    let besideOrBelow = dy == 0 || (dx == 0 && dy == -1)
                    if besideOrBelow && neighbour != .lava && !Self.holding.contains(neighbour) { return true }
                }
            }
            return false
        }.map(\.key).sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }

    private func assertContained(_ world: CaveWorld, _ name: String,
                                 file: StaticString = #filePath, line: UInt = #line) {
        let leaks = breaches(world)
        XCTAssertTrue(leaks.isEmpty, "\(name): \(leaks.count) leaking lava cells, first at \(leaks.prefix(3))",
                      file: file, line: line)
    }

    // MARK: - Generated worlds

    func testGeneratedWorldsKeepTheirLava() {
        for seed in DailyWorld.seeds {
            assertContained(caveMatrixCache.world(for: seed, width: 128, height: 64).0, "seed \(seed) 128x64")
            assertContained(caveMatrixCache.world(for: seed, width: 256, height: 128).0, "seed \(seed) 256x128")
        }
    }

    /// Worlds built as `CaveRun` builds its levels, with the boss arena where a
    /// level has one.
    func testLevelsKeepTheirLavaAndTheArena1024x512() throws {
        try skipUnlessSlowTier()
        var arenas = 0
        for seed in DailyWorld.seeds {
            for level in 1...8 {
                let name = "seed \(seed) level \(level) 1024x512"
                let generationSeed = level == 1 ? seed : seed &+ 0x9e3779b97f4a7c15 &* UInt64(level)
                let world = CaveWorldGenerator(
                    seed: generationSeed, width: 1024, height: 512,
                    biomeConfig: CaveBiomeRoster.config(forLevel: level, height: 512),
                    includesBossArena: CaveRun.requiresBossArena(level: level, width: 1024, height: 512,
                                                                 modifiers: [])
                ).generate()
                assertContained(world, name)
                guard let arena = world.arena else { continue }
                arenas += 1
                let rect = arena.outerRect
                for y in rect.minY...rect.maxY {
                    for x in rect.minX...rect.maxX {
                        let position = CellPosition(x: x, y: y)
                        XCTAssertEqual(world.cells[position] ?? .empty, arena.material(at: position),
                                       "\(name): arena cell \(position)")
                    }
                }
            }
        }
        XCTAssertGreaterThanOrEqual(arenas, 1)
    }

    // MARK: - No drain

    /// The first cell that holds lava within 30 ticks of stamping and did not
    /// hold it at generation.
    static func drainedCell(_ world: CaveWorld) throws -> (tick: Int, cell: CellPosition)? {
        var simulation = Simulation(seed: world.seed)
        _ = try enqueueCells(world: world, into: &simulation, tick: 1)
        let minX = -world.size.width / 2
        let minY = -world.size.height / 2
        for tick in 0...30 {
            if tick > 0 { try simulation.advance() }
            for y in minY..<(minY + world.size.height) {
                for x in minX..<(minX + world.size.width) {
                    let cell = CellPosition(x: x, y: y)
                    if simulation.material(at: cell) == .lava, world.cells[cell] != .lava { return (tick, cell) }
                }
            }
        }
        return nil
    }

    func testGeneratedPoolsDoNotDrain() throws {
        for seed in DailyWorld.seeds {
            let world = caveMatrixCache.world(for: seed, width: 128, height: 64).0
            let drained = try Self.drainedCell(world)
            XCTAssertNil(drained, "seed \(seed) 128x64: lava left its pool at \(String(describing: drained))")
        }
    }

    // MARK: - Hand-built grids

    private let generator = CaveWorldGenerator(seed: DailyWorld.seed, width: 16, height: 12)

    private func rock(width: Int, height: Int) -> [[Material]] {
        [[Material]](repeating: [Material](repeating: .solid, count: width), count: height)
    }

    /// Runs the pass with no kept cell on a rock grid holding lava at (3, 3)
    /// and `material` at `cell`, and returns what `cell` holds afterwards.
    private func contained(_ material: Material, at cell: (Int, Int)) -> Material {
        var grid = rock(width: 16, height: 12)
        grid[3][3] = .lava
        grid[cell.1][cell.0] = material
        generator.containLava(grid: &grid, width: 16, height: 12, keepEmpty: [])
        XCTAssertEqual(grid[3][3], .lava, "\(material) at \(cell)")
        return grid[cell.1][cell.0]
    }

    func testAnOpenOrLooseSideOrFloorBecomesRock() {
        let leaking: [Material] = [.empty, .sand, .gold, .coal, .wood, .ice, .water, .blood, .gunpowder]
        let holding: [Material] = [.metal, .sandstone]
        for cell in [(2, 3), (4, 3), (3, 2)] {
            for material in leaking {
                XCTAssertEqual(contained(material, at: cell), .solid, "\(material) at \(cell)")
            }
            for material in holding {
                XCTAssertEqual(contained(material, at: cell), material, "\(material) at \(cell)")
            }
        }
    }

    func testGunpowderAndPermafrostAroundAPoolBecomeRockAndSandAboveStays() {
        for cell in [(3, 4), (2, 4), (4, 4), (2, 2), (4, 2)] {
            for material in [Material.gunpowder, .permafrost] {
                XCTAssertEqual(contained(material, at: cell), .solid, "\(material) at \(cell)")
            }
        }
        XCTAssertEqual(contained(.sand, at: (3, 4)), .sand)
    }

    /// Lava lights a flame in the open cell above it, which touches the cells
    /// on the rims two columns away.
    func testGunpowderAndPermafrostBesideAPoolsFlamesBecomeRock() {
        for material in [Material.gunpowder, .permafrost] {
            var grid = rock(width: 16, height: 12)
            grid[3][3] = .lava
            for x in 2...4 { grid[4][x] = .empty }
            grid[3][5] = material
            grid[3][6] = material
            generator.containLava(grid: &grid, width: 16, height: 12, keepEmpty: [])
            XCTAssertEqual(grid[3][3], .lava, "\(material)")
            XCTAssertEqual(grid[4][4], .empty, "\(material)")
            XCTAssertEqual(grid[3][5], .solid, "\(material) beside the flame")
            XCTAssertEqual(grid[3][6], material, "\(material) out of the flame's reach")
        }
    }

    func testLavaBesideAKeptCellBecomesRockAndTheCellStaysOpen() {
        var grid = rock(width: 16, height: 12)
        grid[3][3] = .lava
        grid[3][2] = .empty
        grid[2][3] = .empty
        generator.containLava(grid: &grid, width: 16, height: 12, keepEmpty: [3 * 16 + 2])
        XCTAssertEqual(grid[3][3], .solid)
        XCTAssertEqual(grid[3][2], .empty)
        XCTAssertEqual(grid[2][3], .empty)
    }

    func testLavaBesideTheArenaDoorBecomesRockAndTheArenaIsUnchanged() {
        let width = 120
        let height = 70
        let arena = BossArena(originX: -52, originY: -28, mirrored: false)
        let rect = arena.outerRect
        var grid = rock(width: width, height: height)
        var keepEmpty: Set<Int> = []
        for y in rect.minY...rect.maxY {
            for x in rect.minX...rect.maxX {
                guard let material = arena.material(at: CellPosition(x: x, y: y)) else { continue }
                grid[y + height / 2][x + width / 2] = material
                keepEmpty.insert((y + height / 2) * width + x + width / 2)
            }
        }
        // Just outside the outermost cell of the door's sill row.
        let gx = rect.minX + width / 2 - 1
        let gy = rect.minY + height / 2 + BossArena.mainFloorRow
        XCTAssertEqual(grid[gy][gx + 1], .empty, "the door")
        grid[gy][gx] = .lava

        generator.containLava(grid: &grid, width: width, height: height, keepEmpty: keepEmpty)

        XCTAssertEqual(grid[gy][gx], .solid)
        for y in rect.minY...rect.maxY {
            for x in rect.minX...rect.maxX {
                let position = CellPosition(x: x, y: y)
                XCTAssertEqual(grid[y + height / 2][x + width / 2], arena.material(at: position), "\(position)")
            }
        }
    }

    /// Two chambers joined by a corridor `corridorHeight` cells high, with one
    /// lava cell in its ceiling, put through the pass with the real route check.
    private func containPinchedPassage(corridorHeight: Int)
        -> (usedFallback: Bool, grid: [[Material]], lava: (Int, Int)) {
        let width = 30
        let chamberTop = FixtureCharacter.height + 2
        let height = chamberTop + 3
        var grid = rock(width: width, height: height)
        for gy in 1...chamberTop {
            for gx in 1...28 where gx <= 8 || gx >= 21 || gy <= corridorHeight { grid[gy][gx] = .empty }
        }
        let lava = (14, corridorHeight + 1)
        grid[lava.1][lava.0] = .lava
        let placer = BossArenaPlacer(generator: CaveWorldGenerator(seed: DailyWorld.seed, width: width, height: height))
        let usedFallback = generator.containLava(grid: &grid, width: width, height: height, keepEmpty: []) {
            placer.keepsRoutes(before: $0, after: $1, spawn: (2, 1), goal: (29 - FixtureCharacter.width, 1),
                               arena: nil)
        }
        return (usedFallback, grid, lava)
    }

    func testAWallThatWouldCloseTheWayTurnsTheLavaToRockInstead() {
        let result = containPinchedPassage(corridorHeight: FixtureCharacter.height)
        XCTAssertTrue(result.usedFallback)
        XCTAssertEqual(result.grid[result.lava.1][result.lava.0], .solid)
        for gy in 1...FixtureCharacter.height {
            for gx in 9...20 { XCTAssertEqual(result.grid[gy][gx], .empty, "corridor (\(gx), \(gy))") }
        }
    }

    func testAWayAlreadyClosedDoesNotStopTheWall() {
        let result = containPinchedPassage(corridorHeight: FixtureCharacter.height - 1)
        XCTAssertFalse(result.usedFallback)
        XCTAssertEqual(result.grid[result.lava.1][result.lava.0], .lava)
        XCTAssertEqual(result.grid[result.lava.1 - 1][result.lava.0], .solid)
    }

    func testASecondPassChangesNothing() {
        var grid = rock(width: 16, height: 12)
        for gx in 2...9 { grid[3][gx] = gx < 6 ? .empty : .sand }
        for gx in 4...6 { grid[4][gx] = .lava }
        grid[4][3] = .gold
        grid[5][7] = .gunpowder
        generator.containLava(grid: &grid, width: 16, height: 12, keepEmpty: [])
        let once = grid
        XCTAssertFalse(generator.containLava(grid: &grid, width: 16, height: 12, keepEmpty: []) { _, _ in
            XCTFail("nothing left to wall")
            return true
        })
        XCTAssertEqual(grid, once)
    }

    /// A pool on a ledge whose side is the foot of a sand column, with a drop
    /// beyond the column.
    func testAPoolBehindSandStaysWhereItWas() throws {
        var grid = rock(width: 16, height: 12)
        for gy in 1...10 {
            for gx in 1...2 { grid[gy][gx] = .empty }
        }
        for gy in 4...10 {
            for gx in 3...14 { grid[gy][gx] = .empty }
        }
        for gy in 4...6 { grid[gy][3] = .sand }
        for gx in 4...6 { grid[4][gx] = .lava }
        grid[4][7] = .solid

        generator.containLava(grid: &grid, width: 16, height: 12, keepEmpty: [])

        var cells: [CellPosition: Material] = [:]
        for gy in 0..<12 {
            for gx in 0..<16 where grid[gy][gx] != .empty { cells[CellPosition(x: gx - 8, y: gy - 6)] = grid[gy][gx] }
        }
        let origin = CellPosition(x: 0, y: 0)
        let world = CaveWorld(seed: 1, size: CaveWorldSize(width: 16, height: 12),
                              extents: CaveWorldExtents(minX: -8, maxX: 7, minY: -6, maxY: 5),
                              spawn: origin, goal: origin, cells: cells, vaults: [])
        let drained = try Self.drainedCell(world)
        XCTAssertNil(drained, "lava left its pool at \(String(describing: drained))")
    }
}
