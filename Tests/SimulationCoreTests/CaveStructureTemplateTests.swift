/// Acceptance tests for the biome structure pass: placement rules, template
/// stamping, determinism, isolation from the earlier passes, and static cells.
@testable import SimulationCore
import WorldTestSupport
import XCTest

// MARK: - World cache

/// Generates each (level, seed) world once across the suite: the inspected
/// structure world and, on demand, the same world without basins, with its
/// structure kinds or with them stripped from the bands too.
private final class StructureWorldCache: @unchecked Sendable {
    struct Key: Hashable {
        let level: Int
        let seed: UInt64
    }

    struct Entry {
        let world: CaveWorld
        let preStructureGrid: [[Material]]
        let excludedCells: Set<Int>
    }

    private struct BasinlessKey: Hashable {
        let key: Key
        let keepingStructures: Bool
    }

    private var entries: [Key: Entry] = [:]
    private var basinless: [BasinlessKey: CaveWorld] = [:]
    private let lock = NSLock()

    func entry(level: Int, seed: UInt64) -> Entry {
        lock.lock()
        defer { lock.unlock() }
        return loadedEntry(Key(level: level, seed: seed))
    }

    func withoutBasins(level: Int, seed: UInt64, keepingStructures: Bool) -> CaveWorld {
        lock.lock()
        defer { lock.unlock() }
        let key = BasinlessKey(key: Key(level: level, seed: seed), keepingStructures: keepingStructures)
        if let cached = basinless[key] { return cached }
        let config = configWithoutBasins(CaveBiomeRoster.config(forLevel: level, height: structureWorldHeight),
                                         keepingStructures: keepingStructures)
        let world = CaveWorldGenerator(seed: seed, width: structureWorldWidth, height: structureWorldHeight,
                                       biomeConfig: config).generate()
        basinless[key] = world
        return world
    }

    /// Caller holds the lock.
    private func loadedEntry(_ key: Key) -> Entry {
        if let cached = entries[key] { return cached }
        let generator = CaveWorldGenerator(
            seed: key.seed, width: structureWorldWidth, height: structureWorldHeight,
            biomeConfig: CaveBiomeRoster.config(forLevel: key.level, height: structureWorldHeight))
        let result = generator.generateStructureInspected()
        let entry = Entry(world: result.world, preStructureGrid: result.preStructureGrid,
                          excludedCells: result.excludedCells)
        entries[key] = entry
        return entry
    }
}

private let structureWorldWidth = 256
private let structureWorldHeight = 128
private let structureWorldCache = StructureWorldCache()

/// The stored properties of `CaveBiomeBand` that `configWithoutBasins` copies
/// (every one, `structureKind` included); `testWithoutStructuresCopiesEveryBandField`
/// fails when the band gains one this helper does not copy yet.
private let copiedBandFieldCount = 12

/// The config with no basin budget and, unless kept, no structure kind in any
/// band; all other fields kept.
func configWithoutBasins(_ config: CaveBiomeConfig, keepingStructures: Bool) -> CaveBiomeConfig {
    let bands = config.bands.map { band in
        CaveBiomeBand(
            name: band.name,
            rowRange: band.rowRange,
            densities: band.densities,
            carveThreshold: band.carveThreshold,
            carveFrequency: band.carveFrequency,
            maxPools: 0,
            maxPockets: band.maxPockets,
            maxVeins: band.maxVeins,
            biomeName: band.biomeName,
            ambientColor: band.ambientColor,
            ambientLight: band.ambientLight,
            structureKind: keepingStructures ? band.structureKind : nil
        )
    }
    return CaveBiomeConfig(bands: bands, transitionRows: config.transitionRows,
                           creatureRoster: config.creatureRoster, basinLiquids: config.basinLiquids,
                           ambientCelsius: config.ambientCelsius)
}

// MARK: - Grid helpers

/// Footprint keys (`gy * width + gx`): the ring plus the interior.
private func footprintKeys(_ structure: CaveStructure) -> Set<Int> {
    structure.wallCells.union(structure.interiorMaterials.keys)
}

/// World position of a grid key, as the generator converts grid cells.
private func worldPosition(ofKey key: Int) -> CellPosition {
    CellPosition(x: key % structureWorldWidth - structureWorldWidth / 2,
                 y: key / structureWorldWidth - structureWorldHeight / 2)
}

private func describe(key: Int) -> String {
    let position = worldPosition(ofKey: key)
    return "key \(key) grid (\(key % structureWorldWidth), \(key / structureWorldWidth)) world (\(position.x), \(position.y))"
}

/// FNV-1a 64 over little-endian words: each cell sorted by (y, x) as x, y,
/// material raw value; then spawn x, spawn y, goal x, goal y.
private func worldFingerprint(_ world: CaveWorld) -> UInt64 {
    var hash: UInt64 = 0xcbf29ce484222325
    func mix(_ word: UInt64) {
        for byteIndex in 0..<8 {
            hash ^= (word >> (8 * UInt64(byteIndex))) & 0xff
            hash = hash &* 0x100000001b3
        }
    }
    func word(_ value: Int) -> UInt64 { UInt64(bitPattern: Int64(value)) }
    let sorted = world.cells.sorted { ($0.key.y, $0.key.x) < ($1.key.y, $1.key.x) }
    for (position, material) in sorted {
        mix(word(position.x))
        mix(word(position.y))
        mix(UInt64(material.rawValue))
    }
    mix(word(world.spawn.x))
    mix(word(world.spawn.y))
    mix(word(world.goal.x))
    mix(word(world.goal.y))
    return hash
}

/// 4-neighbour flood over empty cells from spawn; true when it reaches goal.
private func spawnReachesGoal(_ world: CaveWorld) -> Bool {
    guard world.material(at: world.spawn) == .empty, world.material(at: world.goal) == .empty else {
        return false
    }
    var visited: Set<CellPosition> = [world.spawn]
    var queue: [CellPosition] = [world.spawn]
    var head = 0
    while head < queue.count {
        let current = queue[head]
        head += 1
        if current == world.goal { return true }
        for delta in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            let next = CellPosition(x: current.x + delta.0, y: current.y + delta.1)
            guard Simulation.coordinateBounds.contains(next.x),
                  Simulation.coordinateBounds.contains(next.y) else { continue }
            guard !visited.contains(next), world.material(at: next) == .empty else { continue }
            visited.insert(next)
            queue.append(next)
        }
    }
    return false
}

private func hex(_ value: UInt64) -> String { "0x" + String(value, radix: 16) }

/// The documented placement rules, checked cell by cell: the reference for the
/// generator's search.
private struct NaivePlacement {
    static let clearance = 6
    /// Cells around a footprint that hold none of `hazards` after the pass.
    static let hazardMargin = 1
    static let hazards: Set<Material> = [.lava, .acid, .gunpowder, .magicLiquid, .fire]

    let grid: [[Material]]
    let anchors: [(Int, Int)]
    /// Excluded cells and the cells of footprints already placed.
    let excluded: Set<Int>

    private var width: Int { grid[0].count }
    private var height: Int { grid.count }

    /// Every center whose ring stays inside `rows` and off the border.
    func centers(of template: CaveStructureTemplate, rows: ClosedRange<Int>)
        -> (columns: ClosedRange<Int>, rows: ClosedRange<Int>)? {
        let firstRow = max(rows.lowerBound, 1) + template.halfHeight + 1
        let lastRow = min(rows.upperBound, height - 2) - template.halfHeight - 1
        let firstColumn = template.halfWidth + 2
        let lastColumn = width - 3 - template.halfWidth
        guard firstRow <= lastRow, firstColumn <= lastColumn else { return nil }
        return (firstColumn...lastColumn, firstRow...lastRow)
    }

    /// With `fillsHazards` a hazard outside the excluded cells counts as rock.
    func fits(_ template: CaveStructureTemplate, _ cx: Int, _ cy: Int, fillsHazards: Bool) -> Bool {
        let reachX = template.halfWidth + 1
        let reachY = template.halfHeight + 1
        func countsAsRock(_ gx: Int, _ gy: Int) -> Bool {
            fillsHazards && Self.hazards.contains(grid[gy][gx]) && !excluded.contains(gy * width + gx)
        }
        for gy in (cy - reachY)...(cy + reachY) {
            for gx in (cx - reachX)...(cx + reachX) {
                if grid[gy][gx] != .solid && !countsAsRock(gx, gy) { return false }
                if excluded.contains(gy * width + gx) { return false }
                for (ax, ay) in anchors where max(abs(ax - gx), abs(ay - gy)) < Self.clearance {
                    return false
                }
            }
        }
        let margin = Self.hazardMargin
        for gy in max(0, cy - reachY - margin)...min(height - 1, cy + reachY + margin) {
            for gx in max(0, cx - reachX - margin)...min(width - 1, cx + reachX + margin)
            where Self.hazards.contains(grid[gy][gx]) && !countsAsRock(gx, gy) {
                return false
            }
        }
        return true
    }
}

// MARK: - Tests

final class CaveStructureTemplateTests: XCTestCase {
    private static let levels = 1...8

    private func expectedKind(level: Int) -> CaveStructureKind? {
        CaveBiomeRoster.config(forLevel: level, height: structureWorldHeight).bands.first?.structureKind
    }

    func testEveryBiomePlacesItsKind() {
        var levelKinds: [CaveStructureKind] = []
        for level in Self.levels {
            let seed = DailyWorld.seed
            let world = structureWorldCache.entry(level: level, seed: seed).world
            let bands = CaveBiomeRoster.config(forLevel: level, height: structureWorldHeight).bands
            guard let kind = expectedKind(level: level) else {
                XCTFail("Level \(level) seed \(seed): biome has no structure kind"); continue
            }
            levelKinds.append(kind)
            XCTAssertGreaterThanOrEqual(world.structures.count, 1, "Level \(level) seed \(seed): no structure placed")
            for structure in world.structures {
                let row = structure.center.y + structureWorldHeight / 2
                let band = bands.first { $0.rowRange.contains(row) }
                XCTAssertEqual(structure.kind, kind,
                               "Level \(level) seed \(seed): structure at \(structure.center) is not the biome kind")
                XCTAssertEqual(band?.structureKind, structure.kind,
                               "Level \(level) seed \(seed): structure at \(structure.center) differs from its band's kind")
            }
        }
        XCTAssertEqual(Set(levelKinds).count, 8, "Biome structure kinds are not distinct: \(levelKinds)")
    }

    func testFootprintsReplaceRockOrHazardsAndAreDisjoint() throws {
        let layout = try XCTUnwrap(CaveSpawnTemplate.layout(width: structureWorldWidth, height: structureWorldHeight))
        for seed in DailyWorld.seeds {
            for level in Self.levels {
                let entry = structureWorldCache.entry(level: level, seed: seed)
                let vaultCells = entry.world.vaults.reduce(into: Set<Int>()) {
                    $0.formUnion($1.wallCells)
                    $0.formUnion($1.interiorCells)
                }
                var claimed = Set<Int>()
                for structure in entry.world.structures {
                    let keys = footprintKeys(structure)
                    for key in keys.sorted() {
                        let gx = key % structureWorldWidth
                        let gy = key / structureWorldWidth
                        let context = "Level \(level) seed \(seed) \(structure.kind) \(describe(key: key))"
                        let before = entry.preStructureGrid[gy][gx]
                        XCTAssertTrue(before == .solid || NaivePlacement.hazards.contains(before),
                                      "\(context): footprint replaced \(before)")
                        XCTAssertFalse(entry.excludedCells.contains(key), "\(context): footprint in an excluded cell")
                        XCTAssertFalse(vaultCells.contains(key), "\(context): footprint overlaps a vault")
                        XCTAssertFalse(layout.maximalFootprint.contains(key),
                                       "\(context): footprint overlaps the spawn template")
                        XCTAssertFalse(claimed.contains(key), "\(context): footprint overlaps an earlier structure")
                    }
                    claimed.formUnion(keys)
                }
            }
        }
    }

    func testClearanceFromSpawnAndGoal() {
        for seed in DailyWorld.seeds {
            for level in Self.levels {
                let world = structureWorldCache.entry(level: level, seed: seed).world
                for structure in world.structures {
                    for key in footprintKeys(structure).sorted() {
                        let position = worldPosition(ofKey: key)
                        for (name, anchor) in [("spawn", world.spawn), ("goal", world.goal)] {
                            let distance = max(abs(position.x - anchor.x), abs(position.y - anchor.y))
                            XCTAssertGreaterThanOrEqual(
                                distance, NaivePlacement.clearance,
                                "Level \(level) seed \(seed) \(structure.kind) \(describe(key: key)): "
                                    + "\(distance) cells from \(name) \(anchor)")
                        }
                    }
                }
            }
        }
    }

    func testSeedDeterminism() {
        for level in [1, 8] {
            let config = CaveBiomeRoster.config(forLevel: level, height: structureWorldHeight)
            func fresh(_ seed: UInt64) -> CaveWorld {
                CaveWorldGenerator(seed: seed, width: structureWorldWidth, height: structureWorldHeight,
                                   biomeConfig: config).generate()
            }
            let first = fresh(DailyWorld.seeds[0])
            let second = fresh(DailyWorld.seeds[0])
            let other = fresh(DailyWorld.seeds[1])
            XCTAssertEqual(first, second, "Level \(level): same-seed worlds differ")
            XCTAssertFalse(first.structures.isEmpty, "Level \(level): no structure placed")
            XCTAssertNotEqual(first.structures, other.structures,
                              "Level \(level): two seeds place the same structures")
        }
    }

    func testFinalGridHoldsTemplate() {
        for seed in DailyWorld.seeds {
            for level in Self.levels {
                let world = structureWorldCache.entry(level: level, seed: seed).world
                for structure in world.structures {
                    let template = structure.kind.template
                    let cx = structure.center.x + structureWorldWidth / 2
                    let cy = structure.center.y + structureWorldHeight / 2
                    let rows = template.rows.count
                    let columns = template.rows[0].count
                    let label = "Level \(level) seed \(seed) \(structure.kind) at \(structure.center)"
                    XCTAssertEqual(structure.interiorMaterials.count, rows * columns, "\(label): interior size")
                    XCTAssertEqual(structure.wallCells.count, (rows + 2) * (columns + 2) - rows * columns,
                                   "\(label): ring size")
                    for (key, material) in structure.interiorMaterials.sorted(by: { $0.key < $1.key }) {
                        let gx = key % structureWorldWidth
                        let gy = key / structureWorldWidth
                        let row = cy + template.halfHeight - gy
                        let column = gx - cx + template.halfWidth
                        let context = "\(label) \(describe(key: key))"
                        guard template.rows.indices.contains(row), template.rows[row].indices.contains(column) else {
                            XCTFail("\(context): interior cell outside the template"); continue
                        }
                        XCTAssertEqual(material, template.rows[row][column],
                                       "\(context): record differs from template row \(row) column \(column)")
                        XCTAssertEqual(world.material(at: worldPosition(ofKey: key)), material,
                                       "\(context): final grid differs from the record")
                    }
                    for key in structure.wallCells.sorted() {
                        let gx = key % structureWorldWidth
                        let gy = key / structureWorldWidth
                        let context = "\(label) \(describe(key: key))"
                        XCTAssertEqual(max(abs(gx - cx) - template.halfWidth, abs(gy - cy) - template.halfHeight), 1,
                                       "\(context): wall cell not on the one-cell ring")
                        XCTAssertEqual(world.material(at: worldPosition(ofKey: key)), .solid,
                                       "\(context): wall cell is not solid")
                    }
                }
            }
        }
    }

    func testSpawnReachesGoal() {
        for level in Self.levels {
            let seed = DailyWorld.seed
            let world = structureWorldCache.entry(level: level, seed: seed).world
            let stripped = structureWorldCache.withoutBasins(level: level, seed: seed, keepingStructures: false)
            let reaches = spawnReachesGoal(world)
            let strippedReaches = spawnReachesGoal(stripped)
            XCTAssertTrue(reaches, "Level \(level) seed \(seed): spawn \(world.spawn) does not reach goal \(world.goal)")
            XCTAssertTrue(strippedReaches,
                          "Level \(level) seed \(seed) stripped: spawn \(stripped.spawn) does not reach goal \(stripped.goal)")
            XCTAssertEqual(reaches, strippedReaches, "Level \(level) seed \(seed): structures change reachability")
        }
    }

    func testPinnedStructureWorldFingerprints() {
        let pinned: [Int: UInt64] = [
            1: 0xe410488770b69949,
            2: 0x7ba03144e3ee1e57,
            3: 0x15de64b91da32eda,
            4: 0xee9d85272db3cace,
            5: 0xa8c7b21ac0ea40df,
            6: 0x78fea18eeb6bc9fb,
            7: 0x630563055db9c6bd,
            8: 0x486f12ff5f2cdcb3,
        ]
        for level in Self.levels {
            let fingerprint = worldFingerprint(structureWorldCache.entry(level: level, seed: 42).world)
            XCTAssertEqual(hex(fingerprint), hex(pinned[level] ?? 0),
                           "Level \(level) seed 42: structure world fingerprint moved")
        }
    }

    func testPassOnlyChangesStructureCellsAndHazards() {
        // Worlds without the structure pass and without basins, after lava
        // containment, recorded with the same fingerprint encoding.
        let prechange: [UInt64: [Int: UInt64]] = [
            42: [
                1: 0x947dac8aa0abd799, 2: 0xa9159aad778a5b89, 3: 0x1ec356678e29585e, 4: 0x971939eaaf8a8f4b,
                5: 0xf167c333e54b1b2f, 6: 0xea9f1173b3866b4b, 7: 0xb61ac83054ec460d, 8: 0x4289519b368d8883,
            ],
            7: [
                1: 0xbb133a7b39af9867, 2: 0xb49fb071edc69a86, 3: 0x4d3450a04c022df5, 4: 0x64b65884afc7bfd7,
                5: 0x4ff83bf0075b97c2, 6: 0x7c964713839a4e13, 7: 0x2e24e2b19cc43aef, 8: 0x3ab6033c0305d13a,
            ],
        ]
        for seed: UInt64 in [42, 7] {
            for level in Self.levels {
                let world = structureWorldCache.withoutBasins(level: level, seed: seed, keepingStructures: true)
                let stripped = structureWorldCache.withoutBasins(level: level, seed: seed, keepingStructures: false)
                let label = "Level \(level) seed \(seed)"
                XCTAssertEqual(hex(worldFingerprint(stripped)), hex(prechange[seed]?[level] ?? 0),
                               "\(label): stripped world differs from the pre-change world")
                XCTAssertTrue(stripped.structures.isEmpty, "\(label): stripped world has structures")

                var expected = Set<CellPosition>()
                for structure in world.structures {
                    for (key, material) in structure.interiorMaterials where material != .solid {
                        expected.insert(worldPosition(ofKey: key))
                    }
                }
                let positions = Set(world.cells.keys).union(stripped.cells.keys)
                let changed = Set(positions.filter { world.cells[$0] != stripped.cells[$0] })
                let sort: (CellPosition, CellPosition) -> Bool = { ($0.y, $0.x) < ($1.y, $1.x) }
                // Hazards that touched a room or could reach one became rock.
                let filled = changed.filter {
                    NaivePlacement.hazards.contains(stripped.material(at: $0)) && world.material(at: $0) == .solid
                }
                let unexpected = changed.subtracting(expected).subtracting(filled).sorted(by: sort)
                let missing = expected.subtracting(changed).sorted(by: sort)
                XCTAssertTrue(unexpected.isEmpty, "\(label): cells changed outside the structures: \(unexpected.prefix(20))")
                XCTAssertTrue(missing.isEmpty, "\(label): non-solid structure cells unchanged: \(missing.prefix(20))")

                XCTAssertEqual(world.spawn, stripped.spawn, "\(label): spawn moved")
                XCTAssertEqual(world.goal, stripped.goal, "\(label): goal moved")
                XCTAssertEqual(world.extents, stripped.extents, "\(label): extents changed")
                XCTAssertEqual(world.vaults, stripped.vaults, "\(label): vaults changed")
            }
        }
    }

    /// Every daily world, 120 ticks.
    func testStructuresAreStatic() throws {
        for seed in DailyWorld.seeds {
            for level in Self.levels {
                try assertStructuresStatic(level: level, seed: seed, ticks: 120)
            }
        }
    }

    func testStructuresAreStaticForLongRuns() throws {
        for level in Self.levels {
            try assertStructuresStatic(level: level, seed: DailyWorld.seed, ticks: 600)
        }
    }

    private func assertStructuresStatic(level: Int, seed: UInt64, ticks: Int) throws {
        let world = structureWorldCache.entry(level: level, seed: seed).world
        var simulation = Simulation(seed: seed)
        _ = try enqueueCells(world: world, into: &simulation, tick: 1)
        for _ in 0..<ticks {
            try simulation.advance()
        }
        for structure in world.structures {
            for key in footprintKeys(structure).sorted() {
                let position = worldPosition(ofKey: key)
                XCTAssertEqual(simulation.material(at: position), world.material(at: position),
                               "Level \(level) seed \(seed) \(structure.kind) \(describe(key: key)): "
                                   + "cell changed after \(ticks) ticks")
            }
        }
    }

    func testMarginIsFreeOfHazards() {
        for seed in DailyWorld.seeds {
            for level in Self.levels {
                let entry = structureWorldCache.entry(level: level, seed: seed)
                for structure in entry.world.structures {
                    let template = structure.kind.template
                    let cx = structure.center.x + structureWorldWidth / 2
                    let cy = structure.center.y + structureWorldHeight / 2
                    let reachX = template.halfWidth + 1 + NaivePlacement.hazardMargin
                    let reachY = template.halfHeight + 1 + NaivePlacement.hazardMargin
                    for gy in max(0, cy - reachY)...min(structureWorldHeight - 1, cy + reachY) {
                        for gx in max(0, cx - reachX)...min(structureWorldWidth - 1, cx + reachX) {
                            let key = gy * structureWorldWidth + gx
                            let material = entry.world.material(at: worldPosition(ofKey: key))
                            XCTAssertFalse(NaivePlacement.hazards.contains(material),
                                           "Level \(level) seed \(seed) \(structure.kind) at \(structure.center) "
                                               + "\(describe(key: key)): \(material) "
                                               + "within \(NaivePlacement.hazardMargin) of the footprint")
                        }
                    }
                }
            }
        }
    }

    func testTemplateTableIsWellFormed() {
        let allowed: Set<Material> = [.solid, .crystal, .ice, .pitch]
        let kinds = CaveStructureKind.allCases
        for kind in kinds {
            let rows = kind.template.rows
            XCTAssertFalse(rows.isEmpty, "\(kind): template has no rows")
            guard let width = rows.first?.count else { continue }
            XCTAssertTrue(rows.allSatisfy { $0.count == width }, "\(kind): template is not rectangular")
            XCTAssertEqual(width % 2, 1, "\(kind): template width \(width) is even")
            XCTAssertEqual(rows.count % 2, 1, "\(kind): template height \(rows.count) is even")
            let materials = Set(rows.joined())
            XCTAssertTrue(materials.isSubset(of: allowed), "\(kind): template uses \(materials.subtracting(allowed))")
            XCTAssertTrue(materials.contains { $0 != .solid }, "\(kind): template is all solid")
        }
        for (index, kind) in kinds.enumerated() {
            for other in kinds[(index + 1)...] {
                XCTAssertNotEqual(kind.template, other.template, "\(kind) and \(other) share a template")
            }
        }
        let basalt = Set(CaveStructureKind.basaltColumn.template.rows.joined())
        XCTAssertFalse(basalt.contains(.pitch), "basaltColumn holds pitch")
        XCTAssertFalse(basalt.contains(.ice), "basaltColumn holds ice")
    }

    func testStructureKindMatchesMotifs() {
        for level in Self.levels {
            for band in CaveBiomeRoster.config(forLevel: level, height: structureWorldHeight).bands {
                guard let kind = band.structureKind else {
                    XCTFail("Level \(level) band \(band.name): no structure kind"); continue
                }
                guard let motifs = CaveBiomeRoster.registry.entry(for: band)?.motifs else {
                    XCTFail("Level \(level) band \(band.name): no registry entry for \(band.biomeName)"); continue
                }
                XCTAssertTrue(motifs.contains(kind.rawValue),
                              "Level \(level) band \(band.name): \(kind.rawValue) is not a motif of \(motifs)")
            }
        }
    }

    func testWithoutStructuresCopiesEveryBandField() {
        let band = CaveBiomeRoster.config(forLevel: 1, height: structureWorldHeight).bands[0]
        XCTAssertEqual(Mirror(reflecting: band).children.count, copiedBandFieldCount,
                       "CaveBiomeBand changed: extend configWithoutBasins to copy the new field, "
                           + "then update copiedBandFieldCount")
    }

    /// A band that carries a kind goes without its structure only when no
    /// center in it fits, in every daily world.
    func testBandWithoutAStructureHasNoRoomForOne() throws {
        for seed in DailyWorld.seeds {
            for level in Self.levels {
                let entry = structureWorldCache.entry(level: level, seed: seed)
                let anchors = [entry.world.spawn, entry.world.goal].map {
                    ($0.x + structureWorldWidth / 2, $0.y + structureWorldHeight / 2)
                }
                let placement = NaivePlacement(
                    grid: entry.preStructureGrid, anchors: anchors,
                    excluded: entry.world.structures.reduce(into: entry.excludedCells) { $0.formUnion(footprintKeys($1)) })
                for band in CaveBiomeRoster.config(forLevel: level, height: structureWorldHeight).bands {
                    guard let template = band.structureKind?.template else { continue }
                    let placed = entry.world.structures.filter {
                        band.rowRange.contains($0.center.y + structureWorldHeight / 2)
                    }
                    let label = "Level \(level) seed \(seed) band \(band.name)"
                    XCTAssertLessThanOrEqual(placed.count, 1, "\(label): more than one structure")
                    guard placed.isEmpty else { continue }
                    let centers = try XCTUnwrap(placement.centers(of: template, rows: band.rowRange), label)
                    for cy in centers.rows {
                        for cx in centers.columns where placement.fits(template, cx, cy, fillsHazards: true) {
                            XCTFail("\(label): no structure, but one fits at grid (\(cx), \(cy))")
                        }
                    }
                }
            }
        }
    }

    /// Structure rooms came with digest version 22 and debris that lives until
    /// it is deposited with 23, the temperature, latent heat and turn count of
    /// each cell with 24; digests and saves share the version.
    func testDigestVersionIs24() {
        XCTAssertEqual(SimulationSnapshot.digestVersion, 24)
        XCTAssertEqual(SaveCodec.digestVersion, 24)
    }

    /// The default config names no structure kind, so a world generated from
    /// it holds no structure.
    func testDefaultConfigPlacesNoStructures() {
        for seed in DailyWorld.seeds {
            let world = CaveWorldGenerator(seed: seed, width: 128, height: 64).generate()
            XCTAssertTrue(world.structures.isEmpty, "seed \(seed): default config placed a structure")
        }
    }

    /// A side under 24 cells places nothing even with kinds on, a grid of 24
    /// places, and a roster world of the narrow size still generates without
    /// structures.
    func testGridsBelowMinimumSideGetNoStructures() {
        let hash: (Int, Int) -> UInt64 = { salt, attempt in
            UInt64(truncatingIfNeeded: salt &+ attempt) &* 0x9E37_79B9_7F4A_7C15
        }
        for kind in CaveStructureKind.allCases {
            for (width, height) in [(23, 64), (64, 23), (23, 23)] {
                var grid = [[Material]](repeating: [Material](repeating: .solid, count: width), count: height)
                let band = CaveBiomeBand(name: "synthetic", rowRange: 0...(height - 1), structureKind: kind)
                let structures = StructureGenerator(width: width, height: height, hash: hash)
                    .place(grid: &grid, bands: [band], anchors: [], excluded: [[]])
                XCTAssertTrue(structures.isEmpty, "\(kind) \(width)x\(height): placed on a grid under 24 cells")
                XCTAssertTrue(grid.allSatisfy { $0.allSatisfy { $0 == .solid } },
                              "\(kind) \(width)x\(height): changed a grid it places nothing on")
            }
            var grid = [[Material]](repeating: [Material](repeating: .solid, count: 24), count: 24)
            let band = CaveBiomeBand(name: "synthetic", rowRange: 0...23, structureKind: kind)
            let structures = StructureGenerator(width: 24, height: 24, hash: hash)
                .place(grid: &grid, bands: [band], anchors: [], excluded: [[]])
            XCTAssertEqual(structures.count, 1, "\(kind): a 24 x 24 grid is at the minimum and places")
        }
        let narrow = CaveWorldGenerator(seed: DailyWorld.seed, width: 23, height: 64,
                                        biomeConfig: CaveBiomeRoster.config(forLevel: 1, height: 64)).generate()
        XCTAssertTrue(narrow.structures.isEmpty)
        XCTAssertFalse(narrow.cells.isEmpty, "the narrow world generated no terrain")
    }

    // MARK: - Search order

    /// The generator's search against `NaivePlacement` in the same order, on
    /// synthetic grids with scattered hazards, holes, excluded cells and
    /// anchors: first over untouched rock, then with hazards counting as rock,
    /// each time the hashed attempts before the raster scan. The skip-ahead
    /// never jumps over a fitting center, and finds none only where none exists.
    func testSearchMatchesNaiveFirstFit() {
        let width = 64
        let height = 48
        var inRock = 0
        var byFilling = 0
        var none = 0
        // Per mille of cells that are a hazard, and that are a hole.
        let mixes = [(hazards: 8, holes: 8), (hazards: 60, holes: 8), (hazards: 60, holes: 300)]
        for (kindIndex, kind) in CaveStructureKind.allCases.enumerated() {
            for scenario in 0..<6 {
                var state = UInt64(scenario + 1) &* 0x9E37_79B9_7F4A_7C15 &+ UInt64(kindIndex)
                func next(_ bound: Int) -> Int {
                    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                    return Int((state >> 33) % UInt64(bound))
                }
                let template = kind.template
                var grid = [[Material]](repeating: [Material](repeating: .solid, count: width), count: height)
                let hazardList = Array(NaivePlacement.hazards).sorted { $0.rawValue < $1.rawValue }
                let mix = mixes[scenario % mixes.count]
                for gy in 0..<height {
                    for gx in 0..<width {
                        switch next(1000) {
                        case 0..<mix.hazards: grid[gy][gx] = hazardList[next(hazardList.count)]
                        case mix.hazards..<(mix.hazards + mix.holes): grid[gy][gx] = .empty
                        default: break
                        }
                    }
                }
                let excluded = Set((0..<4).map { _ in next(width * height) })
                let anchors = [(next(width), next(height)), (next(width), next(height))]
                let label = "\(kind) scenario \(scenario)"
                guard let centers = NaivePlacement(grid: grid, anchors: anchors, excluded: excluded)
                    .centers(of: template, rows: 0...(height - 1)) else {
                    XCTFail("\(label): the grid has no center"); continue
                }
                let spanX = centers.columns.count
                let spanY = centers.rows.count

                // Every hashed attempt lands on one center; a hazard there fails
                // it until hazards count as rock.
                let attemptPosition = UInt64(next(1 << 20)) | UInt64(next(1 << 20)) << 24
                let attemptX = centers.columns.lowerBound + Int(attemptPosition % UInt64(spanX))
                let attemptY = centers.rows.lowerBound + Int((attemptPosition >> 24) % UInt64(spanY))
                grid[attemptY][attemptX] = .lava
                let offset = UInt64(next(1 << 20)) | UInt64(next(1 << 20)) << 24
                let startRow = Int(offset % UInt64(spanY))
                let startColumn = Int((offset >> 24) % UInt64(spanX))

                let placement = NaivePlacement(grid: grid, anchors: anchors, excluded: excluded)
                func firstFit(fillsHazards: Bool) -> (Int, Int)? {
                    if placement.fits(template, attemptX, attemptY, fillsHazards: fillsHazards) {
                        return (attemptX, attemptY)
                    }
                    for rowStep in 0..<spanY {
                        let cy = centers.rows.lowerBound + (startRow + rowStep) % spanY
                        for columnStep in 0..<spanX {
                            let cx = centers.columns.lowerBound + (startColumn + columnStep) % spanX
                            if placement.fits(template, cx, cy, fillsHazards: fillsHazards) { return (cx, cy) }
                        }
                    }
                    return nil
                }
                let rockFit = firstFit(fillsHazards: false)
                let expected = rockFit ?? firstFit(fillsHazards: true)

                let hash: (Int, Int) -> UInt64 = { _, attempt in
                    attempt == StructureGenerator.randomAttempts ? offset : attemptPosition
                }
                let band = CaveBiomeBand(name: "synthetic", rowRange: 0...(height - 1), structureKind: kind)
                let structures = StructureGenerator(width: width, height: height, hash: hash)
                    .place(grid: &grid, bands: [band], anchors: anchors, excluded: [excluded])
                guard let (cx, cy) = expected else {
                    XCTAssertTrue(structures.isEmpty, "\(label): placed where the naive search finds no center")
                    none += 1
                    continue
                }
                if rockFit == nil { byFilling += 1 } else { inRock += 1 }
                XCTAssertEqual(structures.first?.center, CellPosition(x: cx - width / 2, y: cy - height / 2),
                               "\(label): the search skipped the first fitting center (\(cx), \(cy))")
            }
        }
        XCTAssertGreaterThan(inRock, 0, "no scenario had a center in untouched rock")
        XCTAssertGreaterThan(byFilling, 0, "no scenario had a center only with hazards turned to rock")
        XCTAssertGreaterThan(none, 0, "no scenario was without a fitting center")
    }
}
