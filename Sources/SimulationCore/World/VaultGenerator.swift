/// Places sealed reward vaults: dense reward clusters enclosed by solid rock.
/// Deterministic from the coordinate hash; vaults never touch open caverns.
struct VaultGenerator {
    /// Vaults stay this far (Chebyshev) from the spawn and the goal.
    private static let exclusionRadius = 16
    private static let salt = 0x51DF00

    let width: Int
    let height: Int
    let hash: (Int, Int) -> UInt64

    /// Places up to one vault per 12 288 cells (at least one, at most ten).
    func place(grid: inout [[Material]], spawn: (Int, Int), goal: (Int, Int),
               footprint: Set<Int>) -> [SealedPocket] {
        guard width >= 24, height >= 24 else { return [] }
        let count = max(1, min(10, width * height / 12_288))
        var vaults: [SealedPocket] = []
        for index in 0..<count {
            if let vault = placeVault(index, grid: &grid, spawn: spawn, goal: goal, footprint: footprint) {
                vaults.append(vault)
            }
        }
        return vaults
    }

    private func placeVault(_ index: Int, grid: inout [[Material]], spawn: (Int, Int),
                            goal: (Int, Int), footprint: Set<Int>) -> SealedPocket? {
        let base = Self.salt + index * 10_000
        let halfWidth = 1 + Int(hash(base, 1) % 2)
        let halfHeight = 1 + Int(hash(base, 2) % 2)
        let reward: Material = hash(base, 3) % 2 == 0 ? .gold : .magicLiquid
        for attempt in 0..<400 {
            let position = hash(base, 4 + attempt)
            let cx = 5 + Int(position % UInt64(width - 10))
            let cy = 5 + Int((position >> 24) % UInt64(height - 10))
            guard distance((cx, cy), spawn) > Self.exclusionRadius,
                  distance((cx, cy), goal) > Self.exclusionRadius else { continue }

            var walls = Set<Int>()
            var interior = Set<Int>()
            var fits = true
            for gy in (cy - halfHeight - 1)...(cy + halfHeight + 1) {
                for gx in (cx - halfWidth - 1)...(cx + halfWidth + 1) {
                    let key = gy * width + gx
                    if grid[gy][gx] != .solid || footprint.contains(key) { fits = false }
                    if abs(gx - cx) > halfWidth || abs(gy - cy) > halfHeight {
                        walls.insert(key)
                    } else {
                        interior.insert(key)
                    }
                }
            }
            guard fits else { continue }
            for key in interior { grid[key / width][key % width] = reward }
            return SealedPocket(
                center: CellPosition(x: cx - width / 2, y: cy - height / 2),
                wallCells: walls,
                interiorCells: interior,
                rewardMaterial: reward
            )
        }
        return nil
    }

    private func distance(_ a: (Int, Int), _ b: (Int, Int)) -> Int {
        max(abs(a.0 - b.0), abs(a.1 - b.1))
    }
}
