/// Acceptance tests for the open liquid basins of generated worlds: bands as full
/// as their floors allow, every placement rule read back from the finished cave,
/// rest, creature starts, determinism and saves made without basins.
@testable import SimulationCore
import WorldTestSupport
import XCTest

private let worldWidth = 1024
private let worldHeight = 512
private let harmfulLiquids: Set<Material> = [.lava, .acid]
/// Liquids that nothing may come into and that lie in plain rock.
private let reactiveLiquids: Set<Material> = [.lava, .acid, .magicLiquid]
/// Liquids the generator lays in glass.
private let linedLiquids: Set<Material> = [.acid, .magicLiquid]

/// One daily world as a run builds it and as the generator inspects it.
private struct BasinWorld {
    let name: String
    let seed: UInt64
    let level: Int
    let run: CaveRun
    let generator: CaveWorldGenerator
    let world: CaveWorld
    let basins: [CaveBasin]
    /// The grid just before the basins went in, and the finished one.
    let before: [[Material]]
    let after: [[Material]]
    /// The grid with the puddles and without the pools.
    let filled: [[Material]]
    /// Keys the placer was told to leave alone.
    let excluded: Set<Int>
    /// The keys a basin must leave alone, derived here from the parts of the cave.
    let keepOut: Set<Int>
    /// Columns up to this one hold the spawn room's landing floor and keep-out.
    let spawnColumns: Int
    /// Where loose matter can get to once the puddles are filled.
    let matter: ExpectedMatterReach
    /// Cells with a flame of the cave's own lava, that magic liquid turns into
    /// falling matter, or that acid can enter or dissolve.
    let unsteady: Set<Int>

    var config: CaveBiomeConfig { CaveBiomeRoster.config(forLevel: level, height: worldHeight) }
    var bands: [CaveBiomeBand] { config.bands }

    init(index: Int, run: CaveRun) throws {
        seed = DailyWorld.seeds[index]
        level = index + 1
        name = "seed \(seed) level \(level)"
        self.run = run
        let generationSeed = level == 1 ? seed : seed &+ 0x9e3779b97f4a7c15 &* UInt64(level)
        generator = caveLevelGenerator(
            seed: generationSeed, level: level, width: worldWidth, height: worldHeight,
            includesBossArena: CaveRun.requiresBossArena(level: level, width: worldWidth, height: worldHeight,
                                                         modifiers: []))
        let inspected = generator.generateBasinInspected()
        world = inspected.world
        basins = inspected.basins
        before = inspected.before
        var filled = inspected.before
        for puddle in basins where puddle.kind == .puddle {
            for key in puddle.cells { filled[key / worldWidth][key % worldWidth] = puddle.liquid }
            for key in puddle.lining { filled[key / worldWidth][key % worldWidth] = .glass }
        }
        self.filled = filled
        matter = ExpectedMatterReach(in: filled, ambient: CaveBiomeRoster.ambientTemperature(forLevel: level))
        let acid = AcidContainment(width: worldWidth, height: worldHeight).reach(in: inspected.before)
        unsteady = matter.turned.union(flames(in: inspected.before)).union(acid.indices.filter { acid[$0] })
        excluded = inspected.placer.excluded

        var grid = [[Material]](repeating: [Material](repeating: .empty, count: worldWidth), count: worldHeight)
        for (position, material) in inspected.world.cells {
            grid[position.y + worldHeight / 2][position.x + worldWidth / 2] = material
        }
        after = grid

        let layout = try XCTUnwrap(CaveSpawnTemplate.layout(width: worldWidth, height: worldHeight))
        let caverns = generator.cavernLayout()
        var keys = caverns.connectorCells.subtracting(caverns.ledgeCells)
            .union(caverns.shaftCells)
            .union(layout.maximalFootprint)
            .union(inspected.exit.cells)
            .union(inspected.exit.route)
        for vault in world.vaults { keys.formUnion(vault.wallCells.union(vault.interiorCells)) }
        for position in [world.spawn, world.goal] { keys.insert(gridKey(position)) }
        if let rect = world.arena?.outerRect {
            for y in rect.minY...rect.maxY {
                for x in rect.minX...rect.maxX { keys.insert(gridKey(CellPosition(x: x, y: y))) }
            }
        }
        for structure in world.structures {
            let footprint = structure.wallCells.union(structure.interiorMaterials.keys)
            let columns = footprint.map { $0 % worldWidth }
            let rows = footprint.map { $0 / worldWidth }
            for gy in max(0, rows.min()! - 8)...min(worldHeight - 1, rows.max()! + 8) {
                for gx in max(0, columns.min()! - 8)...min(worldWidth - 1, columns.max()! + 8) {
                    keys.insert(gy * worldWidth + gx)
                }
            }
        }
        keepOut = keys
        spawnColumns = layout.roomRightCol + CaveSpawnTemplate.clearanceRadius
    }

    /// Pools a band holds at most, and puddles as well.
    func limit(of band: CaveBiomeBand) -> Int {
        min(band.maxPools, max(1, (worldWidth * band.rowRange.count) / 300))
    }

    /// Chebyshev distance from the liquid to the spawn or the goal.
    func distanceToStart(columns: ClosedRange<Int>, rows: ClosedRange<Int>) -> Int {
        [world.spawn, world.goal].map { position in
            max(gap(columns, position.x + worldWidth / 2...position.x + worldWidth / 2),
                gap(rows, position.y + worldHeight / 2...position.y + worldHeight / 2))
        }.min()!
    }

    func radius(of liquid: Material) -> Int { harmfulLiquids.contains(liquid) ? 32 : 12 }

    /// Whether 8 cells lie between a liquid and a basin, one more beside lava,
    /// whose flames burn in the cells around it.
    func isApart(_ liquid: Material, columns: ClosedRange<Int>, rows: ClosedRange<Int>, from other: CaveBasin) -> Bool {
        max(gap(columns, other.columns), gap(rows, other.rows)) > ([liquid, other.liquid].contains(.lava) ? 9 : 8)
    }
}

private func gridKey(_ position: CellPosition) -> Int {
    (position.y + worldHeight / 2) * worldWidth + position.x + worldWidth / 2
}

private func gridPosition(_ gx: Int, _ gy: Int) -> CellPosition {
    CellPosition(x: gx - worldWidth / 2, y: gy - worldHeight / 2)
}

/// Whether one of the cells is the cell or one of the eight around it.
private func touches(_ cells: Set<Int>, _ gx: Int, _ gy: Int) -> Bool {
    (gy - 1...gy + 1).contains { y in (gx - 1...gx + 1).contains { cells.contains(y * worldWidth + $0) } }
}

/// Steps from one range to the other; zero when they overlap.
private func gap(_ first: ClosedRange<Int>, _ second: ClosedRange<Int>) -> Int {
    max(first.lowerBound - second.upperBound, second.lowerBound - first.upperBound, 0)
}

/// The open cells beside lava.
private func flames(in grid: [[Material]]) -> Set<Int> {
    var found: Set<Int> = []
    for gy in grid.indices {
        for gx in grid[gy].indices where grid[gy][gx] == .lava {
            for y in max(0, gy - 1)...min(grid.count - 1, gy + 1) {
                for x in max(0, gx - 1)...min(grid[gy].count - 1, gx + 1) where grid[y][x] == .empty {
                    found.insert(y * worldWidth + x)
                }
            }
        }
    }
    return found
}

/// What may not lie within 8 cells of a basin: another liquid, a hazard, or a
/// powder with room to move.
private func isHazard(_ grid: [[Material]], _ gx: Int, _ gy: Int) -> Bool {
    let material = grid[gy][gx]
    if material.properties.phase == .powder, gy > 0 {
        let under = grid[gy - 1][max(0, gx - 1)...min(grid[gy].count - 1, gx + 1)]
        if under.contains(where: { $0.properties.phase != .static && $0.properties.phase != .powder }) { return true }
    }
    return material.properties.phase == .liquid || material.properties.isFlammable
        || [.gunpowder, .ice, .permafrost, .fire].contains(material)
}

final class CaveBasinWorldTests: XCTestCase {
    nonisolated(unsafe) private static let inspected = Result {
        try CaveBasinPresenceTests.runs.get().enumerated().map { try BasinWorld(index: $0.offset, run: $0.element) }
    }

    /// The five worlds, after the check that inspection and run agree on them.
    private func worlds() throws -> [BasinWorld] {
        let worlds = try Self.inspected.get()
        XCTAssertEqual(worlds.count, DailyWorld.seeds.count)
        for world in worlds {
            XCTAssertTrue(world.world.cells == world.run.world.cells, "\(world.name): inspected world differs")
        }
        return worlds
    }

    /// Why the smallest pool, 5 wide and 1 deep, fits nowhere at this place for
    /// any liquid the band may still take; true when it does fit.
    private func siteFits(left: Int, surface: Int, band: Int, in world: BasinWorld, forbidden: Set<Int>) -> Bool {
        let grid = world.after
        let right = left + 4
        for gx in left...right {
            for gy in (surface + 1)...(surface + 16) where grid[gy][gx] != .empty || forbidden.contains(gy * worldWidth + gx) {
                return false
            }
        }
        for gy in (surface - 2)...surface {
            for gx in (left - 2)...(right + 2) where grid[gy][gx] != .solid || forbidden.contains(gy * worldWidth + gx) {
                return false
            }
        }
        guard grid[surface + 1][left - 1].properties.phase != .powder,
              grid[surface + 1][right + 1].properties.phase != .powder,
              !(left - 1...right + 1).contains(where: { world.matter.reaches((surface + 1) * worldWidth + $0) }) else {
            return false
        }
        for gy in max(0, surface - 8)...min(worldHeight - 1, surface + 8) {
            for gx in max(0, left - 8)...min(worldWidth - 1, right + 8)
            where isHazard(grid, gx, gy) || world.unsteady.contains(gy * worldWidth + gx) {
                return false
            }
        }
        let columns = left...right
        let rows = surface...surface
        return CaveBasinPlacer.liquids.contains { liquid in
            world.config.basinChance(of: liquid) > 0
                && world.basins.allSatisfy { world.isApart(liquid, columns: columns, rows: rows, from: $0) }
                && !(liquid == .magicLiquid && (left - 1...right + 1).contains { forbidden.contains((surface + 1) * worldWidth + $0) })
                && world.distanceToStart(columns: columns, rows: rows) >= world.radius(of: liquid)
        }
    }

    func testBandsReachTheirLimitOrNoFurtherSiteFits() throws {
        var liquids: Set<Material> = []
        for world in try worlds() {
            liquids.formUnion(world.basins.map(\.liquid))
            XCTAssertTrue(world.keepOut.isSubset(of: world.excluded),
                          "\(world.name): the placer was not told to keep off \(world.keepOut.subtracting(world.excluded).count) cells")
            let elsewhere = world.excluded.subtracting(world.keepOut)
                .filter { !(1...world.spawnColumns).contains($0 % worldWidth) }
            XCTAssertTrue(elsewhere.isEmpty, "\(world.name): \(elsewhere.count) cells excluded without a reason")
            let forbidden = world.keepOut.union(world.excluded.filter { (1...world.spawnColumns).contains($0 % worldWidth) })

            for (index, band) in world.bands.enumerated() {
                let puddles = world.basins.filter { $0.band == index && $0.kind == .puddle }.count
                XCTAssertLessThanOrEqual(puddles, world.limit(of: band), "\(world.name) \(band.name) puddles")
                if puddles < world.limit(of: band), let further = furtherPuddle(in: index, of: world, forbidden: forbidden) {
                    XCTFail("\(world.name) \(band.name): \(puddles) of \(world.limit(of: band)) puddles, yet one of "
                                + "\(further.liquid) fits at columns \(further.columns), rows \(further.rows)")
                }
                let count = world.basins.filter { $0.band == index && $0.kind == .pool }.count
                XCTAssertLessThanOrEqual(count, world.limit(of: band), "\(world.name) \(band.name) pools")
                guard count < world.limit(of: band) else { continue }
                // The rows whose rock, 2 below a liquid 1 deep, stays in the band and the border.
                let lowest = max(band.rowRange.lowerBound, 1) + 2
                let highest = min(band.rowRange.upperBound, worldHeight - 17)
                guard lowest <= highest else { continue }
                search: for surface in lowest...highest {
                    for left in 3...(worldWidth - 8)
                    where siteFits(left: left, surface: surface, band: index, in: world, forbidden: forbidden) {
                        XCTFail("\(world.name) \(band.name): \(count) of \(world.limit(of: band)) pools, "
                                    + "yet one fits at column \(left), surface row \(surface)")
                        break search
                    }
                }
            }
        }
        // Which liquids depends on the draw; CaveBasinPresenceTests says why two are certain enough.
        XCTAssertGreaterThanOrEqual(liquids.count, 2, "liquids placed: \(liquids)")
    }

    func testEveryBasinMeetsTheRules() throws {
        for world in try worlds() {
            var written: Set<Int> = []
            for (index, basin) in world.basins.enumerated() {
                let label = "\(world.name) \(basin.liquid) \(basin.kind) at columns \(basin.columns) rows \(basin.rows)"
                XCTAssertEqual(basin.cells.map { $0 % worldWidth }.min(), basin.columns.lowerBound, label)
                XCTAssertEqual(basin.cells.map { $0 % worldWidth }.max(), basin.columns.upperBound, label)
                XCTAssertEqual(basin.cells.map { $0 / worldWidth }.min(), basin.rows.lowerBound, label)
                XCTAssertEqual(basin.cells.map { $0 / worldWidth }.max(), basin.rows.upperBound, label)
                switch basin.kind {
                case .pool: check(pool: basin, label: label, in: world)
                case .puddle:
                    let wrong = faults(of: basin, in: world, grid: world.after, matter: world.matter, keepOut: world.keepOut)
                    XCTAssertTrue(wrong.isEmpty, "\(label): \(wrong.count) faults, first \(wrong.prefix(5))")
                }
                for other in world.basins[(index + 1)...] {
                    XCTAssertTrue(world.isApart(basin.liquid, columns: basin.columns, rows: basin.rows, from: other),
                                  "\(label): too close to \(other)")
                }
                written.formUnion(basin.cells)
                written.formUnion(basin.lining)
            }
            let filled = world.basins.filter { $0.kind == .puddle }.reduce(into: Set<Int>()) { $0.formUnion($1.cells) }
            var changed: Set<Int> = []
            for gy in 0..<worldHeight where world.before[gy] != world.after[gy] {
                for gx in 0..<worldWidth where world.before[gy][gx] != world.after[gy][gx] {
                    changed.insert(gy * worldWidth + gx)
                    XCTAssertEqual(world.before[gy][gx], filled.contains(gy * worldWidth + gx) ? .empty : .solid,
                                   "\(world.name): before at \(gx), \(gy)")
                }
            }
            XCTAssertTrue(changed == written, "\(world.name): \(changed.count) cells changed, "
                            + "\(written.count) belong to basins")
        }
    }

    /// What is wrong with a puddle in a cave: what it may hold, what it must keep
    /// clear of, and the cells it may not touch.
    private func faults(of puddle: CaveBasin, in world: BasinWorld, grid: [[Material]],
                        matter: ExpectedMatterReach, keepOut: Set<Int>) -> [String] {
        let strong = reactiveLiquids.contains(puddle.liquid)
        let surface = puddle.rows.upperBound
        let band = world.bands[puddle.band].rowRange
        let open = puddle.cells.filter { $0 / worldWidth == surface && world.before[surface + 1][$0 % worldWidth] == .empty }
        var wrong = [
            (puddle.columns.count >= 5, "width"),
            ((1...24).contains(puddle.rows.count), "depth"),
            (world.config.basinChance(of: puddle.liquid) > 0, "no chance here"),
            (world.distanceToStart(columns: puddle.columns, rows: puddle.rows) >= world.radius(of: puddle.liquid),
             "near the spawn or goal"),
            (band.contains(puddle.rows.lowerBound - 1) && band.contains(surface), "leaves its band"),
            (puddle.cells.isDisjoint(with: keepOut), "in cells kept out"),
            (open.count >= 5, "surface"),
            (puddle.cells == poured(from: puddle.cells.min()!, to: surface, in: world.before), "not the hollow up to its surface")
        ].filter { !$0.0 }.map(\.1)
        guard wrong.isEmpty else { return wrong }

        wrong = intruders(into: puddle, by: matter)
        let unwanted = unwanted(by: puddle.liquid)
        for gy in max(0, puddle.rows.lowerBound - 8)...min(worldHeight - 1, surface + 8) {
            for gx in max(0, puddle.columns.lowerBound - 8)...min(worldWidth - 1, puddle.columns.upperBound + 8) {
                let key = gy * worldWidth + gx, material = grid[gy][gx]
                if world.unsteady.contains(key) { wrong.append("reaction within 8 at (\(gx), \(gy))") }
                guard !puddle.cells.contains(key) else { continue }
                if unwanted.contains(material) || strong && isHazard(grid, gx, gy) {
                    wrong.append("\(material) within 8 at (\(gx), \(gy))")
                }
                if puddle.liquid == .magicLiquid, touches(puddle.cells, gx, gy),
                   ExpectedMatterReach.turnable.contains(material) {
                    wrong.append("magic liquid turns \(material) at (\(gx), \(gy))")
                }
                guard gy <= surface, touches(puddle.cells, gx, gy) else { continue }
                // No liquid slips through a closed corner.
                let isCorner = ![key - 1, key + 1, key + worldWidth].contains { puddle.cells.contains($0) }
                let holds = strong
                    ? material == (linedLiquids.contains(puddle.liquid) ? .glass : .solid) && !keepOut.contains(key)
                    : material == .empty ? isCorner : material.properties.phase != .liquid && !matter.movers.contains(key)
                if !holds { wrong.append("\(material) as a bank at (\(gx), \(gy))") }
            }
        }
        return wrong
    }

    /// What a liquid reacts with.
    private func unwanted(by liquid: Material) -> Set<Material> {
        var unwanted: Set<Material> = [.lava, .acid, .fire, .magicLiquid]
        if liquid == .blood { unwanted.insert(.slime) }
        if liquid == .slime { unwanted.insert(.blood) }
        return unwanted
    }

    /// Moving matter that must not get into a puddle, yet can.
    private func intruders(into puddle: CaveBasin, by matter: ExpectedMatterReach) -> [String] {
        let strong = reactiveLiquids.contains(puddle.liquid), unwanted = unwanted(by: puddle.liquid)
        return puddle.cells.union(puddle.cells.map { $0 + worldWidth }).compactMap { key in
            let found = matter.materials(at: key)
            guard strong ? !found.isEmpty : !found.isDisjoint(with: unwanted) else { return nil }
            return "\(found) can get to (\(key % worldWidth), \(key / worldWidth))"
        }
    }

    /// All open cells that a liquid would run into from a cell, up to a surface;
    /// nil when it is deeper than a puddle may be or reaches a cell before that one,
    /// from which the same hollow is tried.
    private func poured(from start: Int, to surface: Int, in grid: [[Material]]) -> Set<Int>? {
        var poured: Set<Int> = [start]
        var next = [start]
        let lowest = start / worldWidth
        while let key = next.popLast() {
            guard key >= start, surface - lowest < 24, lowest > 1,
                  (2..<worldWidth - 2).contains(key % worldWidth) else { return nil }
            for other in [key - 1, key + 1, key - worldWidth, key + worldWidth]
            where other / worldWidth <= surface && grid[other / worldWidth][other % worldWidth] == .empty
                && poured.insert(other).inserted {
                next.append(other)
            }
        }
        return poured
    }

    /// A puddle that could still be added to a band of the finished cave, tried over
    /// every stretch of open cells with nothing open below, every surface and every
    /// liquid.
    private func furtherPuddle(in band: Int, of world: BasinWorld, forbidden: Set<Int>) -> CaveBasin? {
        let before = world.before
        for gy in world.bands[band].rowRange where (2..<worldHeight - 1).contains(gy) {
            for gx in 2..<worldWidth - 2 where before[gy][gx] == .empty && before[gy][gx - 1] != .empty {
                for surface in gy..<min(worldHeight - 1, gy + 24) {
                    guard let cells = poured(from: gy * worldWidth + gx, to: surface, in: before) else { break }
                    guard cells.count >= 5 else { continue }
                    let columns = cells.map { $0 % worldWidth }
                    for liquid in CaveBasinPlacer.liquids {
                        let puddle = CaveBasin(kind: .puddle, liquid: liquid, band: band, cells: cells,
                                               columns: columns.min()!...columns.max()!, rows: gy...surface, lining: [])
                        if fits(puddle, in: world, forbidden: forbidden) { return puddle }
                    }
                }
            }
        }
        return nil
    }

    /// Whether a puddle keeps every rule beside the basins that are there, and they
    /// keep theirs beside it.
    private func fits(_ puddle: CaveBasin, in world: BasinWorld, forbidden: Set<Int>) -> Bool {
        guard world.basins.allSatisfy({
            world.isApart(puddle.liquid, columns: puddle.columns, rows: puddle.rows, from: $0)
        }) else { return false }
        let surface = puddle.rows.upperBound
        func add(to grid: inout [[Material]]) {
            for key in puddle.cells { grid[key / worldWidth][key % worldWidth] = puddle.liquid }
            guard linedLiquids.contains(puddle.liquid) else { return }
            for gy in puddle.rows.lowerBound - 1...(puddle.liquid == .magicLiquid ? surface + 1 : surface) {
                for gx in puddle.columns.lowerBound - 1...puddle.columns.upperBound + 1
                where grid[gy][gx] == .solid && touches(puddle.cells, gx, gy) { grid[gy][gx] = .glass }
            }
        }
        var grid = world.after
        add(to: &grid)
        guard faults(of: puddle, in: world, grid: grid, matter: world.matter, keepOut: forbidden).isEmpty else { return false }
        // Loose matter that lands on it may push its liquid on into the others.
        var filled = world.filled
        add(to: &filled)
        let matter = ExpectedMatterReach(in: filled, ambient: CaveBiomeRoster.ambientTemperature(forLevel: world.level))
        return (world.basins + [puddle]).allSatisfy { basin in
            basin.kind == .puddle ? intruders(into: basin, by: matter).isEmpty
                : !(basin.columns.lowerBound - 1...basin.columns.upperBound + 1).contains {
                    matter.reaches((basin.rows.upperBound + 1) * worldWidth + $0)
                }
        }
    }

    /// One pool against the finished cave.
    private func check(pool basin: CaveBasin, label: String, in world: BasinWorld) {
        let grid = world.after
        let left = basin.columns.lowerBound, right = basin.columns.upperBound
        let bottom = basin.rows.lowerBound, surface = basin.rows.upperBound
        XCTAssertTrue(CaveBasinPlacer.liquids.contains(basin.liquid), label)
        XCTAssertTrue((5...28).contains(basin.columns.count), "\(label): width")
        XCTAssertTrue((1...24).contains(basin.rows.count), "\(label): depth")
        XCTAssertGreaterThan(world.config.basinChance(of: basin.liquid), 0, "\(label): no chance here")
        XCTAssertGreaterThanOrEqual(world.distanceToStart(columns: basin.columns, rows: basin.rows),
                                    world.radius(of: basin.liquid), "\(label): near the spawn or goal")
        guard left - 2 >= 1, right + 2 <= worldWidth - 2, bottom - 2 >= 1, surface + 16 <= worldHeight - 1 else {
            return XCTFail("\(label): reaches the border")
        }
        let band = world.bands[basin.band].rowRange
        XCTAssertTrue(band.contains(bottom - 2) && band.contains(surface), "\(label): leaves its band")

        var ring: Set<Int> = []
        var wrong: [String] = []
        for gy in (bottom - 2)...surface {
            for gx in (left - 2)...(right + 2) {
                let inside = basin.cells.contains(gy * worldWidth + gx)
                var expected = inside ? basin.liquid : .solid
                if !inside && linedLiquids.contains(basin.liquid) && touches(basin.cells, gx, gy) {
                    expected = .glass
                    ring.insert(gy * worldWidth + gx)
                }
                if grid[gy][gx] != expected { wrong.append("(\(gx), \(gy)) is \(grid[gy][gx]), not \(expected)") }
                if world.keepOut.contains(gy * worldWidth + gx) { wrong.append("(\(gx), \(gy)) is kept out") }
            }
        }
        for gy in (surface + 1)...(surface + 16) {
            for gx in basin.columns {
                if grid[gy][gx] != .empty { wrong.append("(\(gx), \(gy)) covers it with \(grid[gy][gx])") }
                if world.keepOut.contains(gy * worldWidth + gx) { wrong.append("(\(gx), \(gy)) is kept out") }
            }
        }
        XCTAssertTrue(basin.columns.allSatisfy { basin.cells.contains(surface * worldWidth + $0) }, "\(label): surface")
        for gx in [left - 1, right + 1] where basin.liquid == .magicLiquid && world.before[surface + 1][gx] == .solid {
            ring.insert((surface + 1) * worldWidth + gx)
            if grid[surface + 1][gx] != .glass { wrong.append("(\(gx), \(surface + 1)) over the rim is no glass") }
        }
        XCTAssertEqual(basin.lining, ring, "\(label): lining")
        XCTAssertNotEqual(grid[surface + 1][left - 1].properties.phase, .powder, "\(label): powder on the rim")
        XCTAssertNotEqual(grid[surface + 1][right + 1].properties.phase, .powder, "\(label): powder on the rim")
        for gx in (left - 1)...(right + 1) where world.matter.reaches((surface + 1) * worldWidth + gx) {
            wrong.append("moving matter can get to (\(gx), \(surface + 1))")
        }
        for gy in max(0, bottom - 8)...min(worldHeight - 1, surface + 8) {
            for gx in max(0, left - 8)...min(worldWidth - 1, right + 8)
            where !(basin.columns.contains(gx) && basin.rows.contains(gy))
                && (isHazard(grid, gx, gy) || world.unsteady.contains(gy * worldWidth + gx)) {
                wrong.append("\(grid[gy][gx]) within 8 at (\(gx), \(gy))")
            }
        }
        XCTAssertTrue(wrong.isEmpty, "\(label): \(wrong.count) wrong cells, first \(wrong.prefix(5))")
    }

    /// Every pool with 8 cells around it keeps its liquid, rock and lining while
    /// the whole cave runs for 300 ticks, with no steam there and no fire but the
    /// flames on its own lava. A puddle lies open to the cave, see `checkRest`.
    ///
    /// One thing is left out: steam is taken away in the tick it forms. It rises
    /// through the cave, condenses anywhere minutes of play later and rains into
    /// whatever lies below, which no rule about places can rule out. Steam that
    /// forms within the 8 cells still fails.
    func testBasinsRestFor300Ticks() throws {
        for world in try worlds() where !world.basins.isEmpty {
            var simulation = Simulation(seed: world.seed)
            simulation.ambientField = .uniform(CaveBiomeRoster.ambientTemperature(forLevel: world.level))
            for (position, material) in world.world.cells {
                try simulation.enqueue(SimulationCommand(tick: 1, position: position, material: material))
            }
            var wrong = [[String]](repeating: [], count: world.basins.count)
            // One tick places the cells; 300 more run without input.
            for _ in 0...300 {
                try simulation.advance()
                for (gx, gy) in try removeSteam(from: &simulation) {
                    for (index, basin) in world.basins.enumerated()
                    where max(gap(basin.columns, gx...gx), gap(basin.rows, gy...gy)) <= 8 {
                        wrong[index].append("steam at (\(gx), \(gy)) in tick \(simulation.snapshot.tick)")
                    }
                }
            }
            for puddle in world.basins where puddle.kind == .puddle {
                checkRest(of: puddle, in: world, after: simulation)
            }
            for (index, basin) in world.basins.enumerated() where basin.kind == .pool {
                let found = wrong[index] + changes(around: basin, in: world, after: simulation)
                XCTAssertTrue(found.isEmpty, "\(world.name) \(basin.liquid) at columns \(basin.columns) "
                                + "rows \(basin.rows): \(found.count) cells, first \(found.prefix(5))")
            }
        }
    }

    /// Powder (ores included), ice and permafrost may lie in a puddle and push some of
    /// its liquid over the rim. Nothing else may be in the hollow, which is still full,
    /// and no more liquid is gone than that debris took the place of.
    private func checkRest(of puddle: CaveBasin, in world: BasinWorld, after simulation: Simulation) {
        let label = "\(world.name) \(puddle.liquid) puddle at columns \(puddle.columns) rows \(puddle.rows)"
        var found: [Material: Int] = [:]
        for key in puddle.cells {
            found[simulation.material(at: gridPosition(key % worldWidth, key / worldWidth)), default: 0] += 1
        }
        let foreign = found.keys.filter { $0 != puddle.liquid && !$0.isPowder && $0 != .ice && $0 != .permafrost }
        XCTAssertTrue(foreign.isEmpty, "\(label): \(found)")
        let debris = puddle.cells.count - found[puddle.liquid, default: 0]
        var left = 0
        for gy in (puddle.rows.lowerBound - 3)...min(worldHeight - 1, puddle.rows.upperBound + 3) {
            for gx in max(0, puddle.columns.lowerBound - 12)...min(worldWidth - 1, puddle.columns.upperBound + 12)
            where simulation.material(at: gridPosition(gx, gy)) == puddle.liquid { left += 1 }
        }
        XCTAssertGreaterThanOrEqual(left + debris, puddle.cells.count, "\(label): \(left) of \(puddle.cells.count) left, \(found)")
    }

    /// Takes the steam away with the next tick, and returns its columns and rows.
    private func removeSteam(from simulation: inout Simulation) throws -> [(Int, Int)] {
        let snapshot = simulation.snapshot
        var found: [(Int, Int)] = []
        for chunk in snapshot.fullChunks where chunk.cells.contains(.steam) {
            for (index, material) in chunk.cells.enumerated() where material == .steam {
                let size = SimulationGrid.chunkSize
                let position = CellPosition(x: chunk.position.x * size + index % size,
                                            y: chunk.position.y * size + index / size)
                try simulation.enqueue(SimulationCommand(tick: snapshot.tick + 1, position: position, material: .empty))
                found.append((position.x + worldWidth / 2, position.y + worldHeight / 2))
            }
        }
        return found
    }

    /// The liquid, rock and lining cells that differ from the start, and fires.
    private func changes(around basin: CaveBasin, in world: BasinWorld, after simulation: Simulation) -> [String] {
        let columns = max(1, basin.columns.lowerBound - 8)...min(worldWidth - 2, basin.columns.upperBound + 8)
        let rows = max(1, basin.rows.lowerBound - 8)...min(worldHeight - 2, basin.rows.upperBound + 8)
        let flames = (basin.columns.lowerBound - 1)...(basin.columns.upperBound + 1)
        var wrong: [String] = []
        for gy in rows {
            for gx in columns {
                let material = simulation.material(at: gridPosition(gx, gy))
                let was = world.after[gy][gx]
                let held = was == .solid || basin.lining.contains(gy * worldWidth + gx)
                    || basin.cells.contains(gy * worldWidth + gx)
                if held && material != was { wrong.append("(\(gx), \(gy)) \(was) -> \(material)") }
                if material == .fire && !(basin.liquid == .lava && gy == basin.rows.upperBound + 1
                    && flames.contains(gx)) {
                    wrong.append("fire at (\(gx), \(gy))")
                }
            }
        }
        return wrong
    }

    func testNoCreatureStartsInALavaOrAcidBasin() throws {
        for world in try worlds() {
            XCTAssertFalse(world.run.creatures.isEmpty, world.name)
            let cells = world.run.creatures.flatMap(\.bodyCells)
            for basin in world.basins where harmfulLiquids.contains(basin.liquid) {
                let inside = cells.filter {
                    basin.cells.contains(gridKey($0))
                }
                XCTAssertTrue(inside.isEmpty, "\(world.name): a creature starts in \(basin.liquid) at \(inside.prefix(3))")
            }
        }
    }

    /// The run and the inspection generate each world on their own.
    func testSameSeedAndLevelGiveIdenticalCells() throws {
        for world in try Self.inspected.get() {
            XCTAssertTrue(world.world.cells == world.run.world.cells, world.name)
        }
    }

    /// A saved run restores the cells it was saved with. It is not given the basins
    /// that its seed and level would have: this one is made without them.
    func testSaveWithoutBasinsKeepsItsTerrain() throws {
        let world = try XCTUnwrap(try worlds().first { !$0.basins.isEmpty })
        var run = try CaveRun(seed: world.seed, width: worldWidth, height: worldHeight, level: world.level,
                              biomeConfig: configWithoutBasins(world.config, keepingStructures: true))
        try run.advance(horizontal: 0, jump: false)

        let codec = SaveCodec()
        let restored = try CaveRun.restore(from: codec.decodeRun(codec.encodeRun(run)))

        var differing = 0
        for gy in 0..<worldHeight {
            for gx in 0..<worldWidth
            where restored.simulation.material(at: gridPosition(gx, gy)) != run.simulation.material(at: gridPosition(gx, gy)) {
                differing += 1
            }
        }
        XCTAssertEqual(differing, 0, "\(world.name): restored cells differ")
        for basin in world.basins {
            let other = basin.cells.union(basin.lining).filter {
                restored.simulation.material(at: gridPosition($0 % worldWidth, $0 / worldWidth))
                    != world.before[$0 / worldWidth][$0 % worldWidth]
            }
            // Loose matter of the cave may have moved into an open hollow in the tick.
            let moved = basin.kind == .pool ? 0 : basin.cells.count / 2
            XCTAssertLessThanOrEqual(other.count, moved, "\(world.name) \(basin.liquid) \(basin.kind): cells differ")
        }
    }
}
