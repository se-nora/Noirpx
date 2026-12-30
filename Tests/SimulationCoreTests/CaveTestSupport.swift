/// Test support for cave world generation: matrix cache, enqueue helper, ASCII dump.
@testable import SimulationCore
import XCTest

// MARK: - Matrix cache

/// Generates each (seed, width, height) world once and caches the result.
final class CaveWorldMatrixCache: @unchecked Sendable {
    private var cache: [Key: (world: CaveWorld, prePass: [[Material]]?)] = [:]
    private let lock = NSLock()

    struct Key: Hashable {
        let seed: UInt64
        let width: Int
        let height: Int
    }

    func world(for seed: UInt64, width: Int, height: Int) -> (CaveWorld, [[Material]]?) {
        let key = Key(seed: seed, width: width, height: height)
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[key] { return cached }
        let gen = CaveWorldGenerator(seed: seed, width: width, height: height)
        let result = gen.generateInspected(stampSpawnTemplate: true, capturePrePass: true)
        cache[key] = (result.world, result.prePass)
        return cache[key]!
    }

    func worldNoStamp(for seed: UInt64, width: Int, height: Int) -> CaveWorld {
        let key = Key(seed: seed, width: width, height: height)
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[key] { return cached.world }
        let gen = CaveWorldGenerator(seed: seed, width: width, height: height)
        let world = gen.generate()
        cache[key] = (world, nil)
        return world
    }
}

/// Global matrix cache for the test suite.
/// Protected by NSLock; safe for concurrent access.
let caveMatrixCache = CaveWorldMatrixCache()

// MARK: - Room for a body

/// Where a body of a given size fits among the open cells of a cave, and how it
/// gets about there: one cell at a time in four directions, without gravity, jump
/// or fall rules. It answers whether there is room, not whether a run gets there.
struct BodyRoom {
    let width: Int
    let height: Int
    /// Row-major from the bottom row, `row * width + column`.
    let open: [Bool]

    init(width: Int, height: Int, open: [Bool]) {
        precondition(open.count == width * height)
        self.width = width
        self.height = height
        self.open = open
    }

    /// A generated world. A cell is open when `isOpen` says so of its material.
    init(_ world: CaveWorld, isOpen: (Material) -> Bool) {
        let extents = world.extents
        let width = extents.maxX - extents.minX + 1
        let height = extents.maxY - extents.minY + 1
        var open = [Bool](repeating: isOpen(.empty), count: width * height)
        for (position, material) in world.cells {
            open[(position.y - extents.minY) * width + position.x - extents.minX] = isOpen(material)
        }
        self.init(width: width, height: height, open: open)
    }

    /// For every cell, whether a body with that bottom-left cell covers only open cells.
    func fits(bodyWidth: Int, bodyHeight: Int) -> [Bool] {
        let stride = width + 1
        var blocked = [Int32](repeating: 0, count: stride * (height + 1))
        for row in 0..<height {
            var inRow: Int32 = 0
            for column in 0..<width {
                if !open[row * width + column] { inRow += 1 }
                blocked[(row + 1) * stride + column + 1] = blocked[row * stride + column + 1] + inRow
            }
        }
        var result = [Bool](repeating: false, count: width * height)
        guard width >= bodyWidth, height >= bodyHeight else { return result }
        for row in 0...(height - bodyHeight) {
            for column in 0...(width - bodyWidth) {
                let bottom = row * stride + column
                let top = bottom + bodyHeight * stride
                result[row * width + column] = blocked[top + bodyWidth] - blocked[top]
                    == blocked[bottom + bodyWidth] - blocked[bottom]
            }
        }
        return result
    }

    /// The positions a body gets to from `start`, given where it `fits`.
    func reach(from start: Int, through fits: [Bool]) -> [Bool] {
        var visited = [Bool](repeating: false, count: fits.count)
        guard fits[start] else { return visited }
        visited[start] = true
        _ = flood(from: start, through: fits, seen: &visited)
        return visited
    }

    /// How many parts the positions of `fits` fall into.
    func componentCount(of fits: [Bool]) -> Int { components(of: fits).count }

    /// The largest part of the positions of `fits`, as a mask.
    func largestComponent(of fits: [Bool]) -> [Bool] {
        var mask = [Bool](repeating: false, count: fits.count)
        for position in components(of: fits).max(by: { $0.count < $1.count }) ?? [] { mask[position] = true }
        return mask
    }

    private func components(of fits: [Bool]) -> [[Int]] {
        var seen = [Bool](repeating: false, count: fits.count)
        var result: [[Int]] = []
        for start in fits.indices where fits[start] && !seen[start] {
            seen[start] = true
            result.append(flood(from: start, through: fits, seen: &seen))
        }
        return result
    }

    private func flood(from start: Int, through fits: [Bool], seen: inout [Bool]) -> [Int] {
        var order = [start]
        var head = 0
        while head < order.count {
            let current = order[head]
            head += 1
            let column = current % width
            for (next, inside) in [(current + 1, column < width - 1), (current - 1, column > 0),
                                   (current + width, current + width < fits.count), (current - width, current >= width)]
            where inside && fits[next] && !seen[next] {
                seen[next] = true
                order.append(next)
            }
        }
        return order
    }

    /// Open cells that no body position in `fits` covers.
    func uncoveredCount(fits: [Bool], bodyWidth: Int, bodyHeight: Int) -> Int {
        let stride = width + 1
        var positions = [Int32](repeating: 0, count: stride * (height + 1))
        for row in 0..<height {
            var inRow: Int32 = 0
            for column in 0..<width {
                if fits[row * width + column] { inRow += 1 }
                positions[(row + 1) * stride + column + 1] = positions[row * stride + column + 1] + inRow
            }
        }
        var count = 0
        for row in 0..<height {
            for column in 0..<width where open[row * width + column] {
                // The corners of every body that would cover this cell.
                let left = max(0, column - bodyWidth + 1), bottom = max(0, row - bodyHeight + 1)
                let covering = positions[(row + 1) * stride + column + 1] - positions[bottom * stride + column + 1]
                    - positions[(row + 1) * stride + left] + positions[bottom * stride + left]
                if covering == 0 { count += 1 }
            }
        }
        return count
    }

    /// Whether a body gets from `start` to a position whose bottom row is at most `row`.
    func reachesRow(_ row: Int, from start: Int, bodyWidth: Int, bodyHeight: Int) -> Bool {
        let reached = reach(from: start, through: fits(bodyWidth: bodyWidth, bodyHeight: bodyHeight))
        return reached[..<((row + 1) * width)].contains(true)
    }
}

/// Whether a body of this size gets from the spawn into the exit band through
/// cells that do not block a character.
func bodyReachesExitBand(_ world: CaveWorld, bodyWidth: Int, bodyHeight: Int) -> Bool {
    let room = BodyRoom(world) { !$0.blocksCharacter }
    let start = (world.spawn.y - world.extents.minY) * room.width + world.spawn.x - world.extents.minX
    return room.reachesRow(room.height / CaveRun.completionBandFraction, from: start,
                           bodyWidth: bodyWidth, bodyHeight: bodyHeight)
}

/// The generator of a level's biome bands for a bare seed.
func caveLevelGenerator(seed: UInt64, level: Int, width: Int, height: Int,
                        includesBossArena: Bool = false) -> CaveWorldGenerator {
    CaveWorldGenerator(seed: seed, width: width, height: height,
                       biomeConfig: CaveBiomeRoster.config(forLevel: level, height: height),
                       includesBossArena: includesBossArena)
}

// MARK: - Enqueue helper

/// Enqueues a world's cells into a simulation using the production stamping path.
/// Sorts by (y, x), uses one-argument enqueue, propagates throws.
/// - Returns: The digest after the stamp tick completes.
func enqueueCells(
    world: CaveWorld,
    into simulation: inout Simulation,
    tick: UInt64
) throws -> UInt64 {
    let sortedPositions = world.cells.keys.sorted {
        $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y
    }
    for position in sortedPositions {
        try simulation.enqueue(SimulationCommand(
            tick: tick,
            position: position,
            material: world.cells[position]!
        ))
    }
    try simulation.advance()
    return simulation.snapshot.digest
}

/// Compares the helper enqueue path to the production `stamp(into:tick:)` for a given seed and size.
/// Asserts that pendingCommands and digest after tick 1 match.
func assertEnqueueMatchesStamp(seed: UInt64, width: Int, height: Int, file: StaticString = #filePath, line: UInt = #line) throws {
    let gen = CaveWorldGenerator(seed: seed, width: width, height: height)
    let world = gen.generate()

    // Path 1: production stamp + advance
    var sim1 = Simulation(seed: seed)
    try gen.stamp(into: &sim1, tick: 1)
    try sim1.advance()
    let digest1 = sim1.snapshot.digest
    let pending1 = sim1.pendingCommands

    // Path 2: helper enqueue (already advances)
    var sim2 = Simulation(seed: seed)
    let digest2 = try enqueueCells(world: world, into: &sim2, tick: 1)
    let pending2 = sim2.pendingCommands

    XCTAssertEqual(pending1.count, pending2.count, "pendingCommands count differs", file: file, line: line)
    for (c1, c2) in zip(pending1, pending2) {
        XCTAssertEqual(c1.tick, c2.tick, "command tick differs", file: file, line: line)
        XCTAssertEqual(c1.position, c2.position, "command position differs", file: file, line: line)
        XCTAssertEqual(c1.material, c2.material, "command material differs", file: file, line: line)
    }
    XCTAssertEqual(digest1, digest2, "digest differs", file: file, line: line)
}

// MARK: - ASCII dump

/// Produces a multi-line ASCII representation of a grid for assertion messages.
/// Only the region covering non-empty cells plus a 1-cell border is shown.
func asciiDump(
    grid: [[Material]],
    width: Int,
    height: Int,
    originX: Int,
    originY: Int,
    highlight: Set<Int> = []
) -> String {
    var minGX = width, maxGX = 0, minGY = height, maxGY = 0
    var hasContent = false
    for gy in 0..<height {
        for gx in 0..<width {
            if grid[gy][gx] != .empty {
                hasContent = true
                minGX = min(minGX, gx)
                maxGX = max(maxGX, gx)
                minGY = min(minGY, gy)
                maxGY = max(maxGY, gy)
            }
        }
    }
    if !hasContent { return "(empty grid)" }
    minGX = max(0, minGX - 1)
    maxGX = min(width - 1, maxGX + 1)
    minGY = max(0, minGY - 1)
    maxGY = min(height - 1, maxGY + 1)

    func char(_ m: Material, _ gx: Int, _ gy: Int) -> Character {
        let key = gy * width + gx
        let prefix = highlight.contains(key) ? "*" : ""
        let c: Character
        switch m {
        case .empty: c = "."
        case .solid: c = "#"
        case .sand: c = "~"
        case .water: c = "="
        case .fire: c = "^"
        case .pitch: c = "P"
        case .oil: c = "O"
        case .steam: c = "S"
        case .lava: c = "L"
        case .acid: c = "A"
        case .blood: c = "B"
        case .slime: c = "s"
        case .ice: c = "I"
        case .gunpowder: c = "G"
        case .gold: c = "$"
        case .magicLiquid: c = "M"
        case .sanctuaryWall: c = "#"
        case .crystal: c = "C"
        case .corpse: c = "%"
        case .bone: c = "b"
        case .ash: c = ","
        case .topsoil: c = "t"
        case .sandstone: c = "S"
        case .denseRock: c = "D"
        case .volcanicRock: c = "V"
        case .permafrost: c = "F"
        case .coal: c = "c"
        case .wood: c = "W"
        case .metal: c = "E"
        case .glass: c = "g"
        }
        return prefix.isEmpty ? c : "*"
    }

    var lines: [String] = []
    // Print top to bottom (high gy to low gy) so world Y increases upward
    for gy in stride(from: maxGY, through: minGY, by: -1) {
        var line = ""
        for gx in minGX...maxGX {
            line.append(char(grid[gy][gx], gx, gy))
        }
        let worldY = originY + gy
        lines.append("gy=\(gy) (y=\(worldY)): \(line)")
    }
    return lines.joined(separator: "\n")
}

/// Produces an ASCII dump of a CaveWorld's cells dictionary.
func asciiDump(world: CaveWorld, highlight: Set<CellPosition> = []) -> String {
    let w = world.size.width
    let h = world.size.height
    let originX = -w / 2
    let originY = -h / 2
    var grid = [[Material]](repeating: [Material](repeating: .empty, count: w), count: h)
    for (pos, mat) in world.cells {
        let gx = pos.x - originX
        let gy = pos.y - originY
        guard gx >= 0, gx < w, gy >= 0, gy < h else { continue }
        grid[gy][gx] = mat
    }
    let highlightKeys = Set(highlight.map { ($0.y - originY) * w + ($0.x - originX) })
    return asciiDump(grid: grid, width: w, height: h, originX: originX, originY: originY, highlight: highlightKeys)
}

extension CaveRun {
    /// Clears pack, provocation and target state on every creature, so a save needs
    /// no creature-relations block whatever the level happened to spawn.
    mutating func clearCreatureRelations() {
        for index in creatures.indices {
            testMutateCreature(at: index) {
                $0.packId = nil
                $0.provoked = false
                $0.lockedTargetId = nil
            }
        }
    }
}
