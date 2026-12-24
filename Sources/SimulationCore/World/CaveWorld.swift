/// A generated cave world: seed, extents, spawn/goal, and non-empty material cells.
public struct CaveWorld: Equatable, Sendable {
    public let seed: UInt64
    public let size: CaveWorldSize
    public let extents: CaveWorldExtents
    public let spawn: CellPosition
    public let goal: CellPosition
    /// Non-empty cells only; empty space is implicit.
    public let cells: [CellPosition: Material]
    /// Sealed reward vaults buried in rock; reaching them requires digging.
    public let vaults: [SealedPocket]
    /// Themed biome structures stamped into the rock, in placement order.
    public let structures: [CaveStructure]
    /// The boss arena stamped into the rock; nil on levels without one.
    public let arena: BossArena?

    /// `structures` and `arena` default to none so worlds built outside the
    /// cave generator (sanctuary, restored runs, tests) need not name them.
    init(seed: UInt64, size: CaveWorldSize, extents: CaveWorldExtents, spawn: CellPosition,
         goal: CellPosition, cells: [CellPosition: Material], vaults: [SealedPocket],
         structures: [CaveStructure] = [], arena: BossArena? = nil) {
        self.seed = seed
        self.size = size
        self.extents = extents
        self.spawn = spawn
        self.goal = goal
        self.cells = cells
        self.vaults = vaults
        self.structures = structures
        self.arena = arena
    }

    public func material(at position: CellPosition) -> Material {
        cells[position] ?? .empty
    }

    public var materialCounts: [Material: Int] {
        var counts: [Material: Int] = [:]
        for material in cells.values {
            counts[material, default: 0] += 1
        }
        return counts
    }
}