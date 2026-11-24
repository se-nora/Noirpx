/// Branch and sealed pocket generation for cave levels.
/// Produces 1–3 side branches from the main descent network ending in reward rooms,
/// plus rare sealed pockets requiring digging to access high-value rewards.

import Foundation

/// Type of reward room at the end of a branch.
public enum BranchType: Equatable, Sendable, CaseIterable, Hashable {
    case goldVault      // Dense gold veins
    case spellCache     // Magic liquid pool (placeholder for spell pedestal)
    case flaskStash     // Concentrated magic liquid
    case shortcutUp     // Vertical shaft connecting back toward spawn
}

/// Geometry of a placed branch.
public struct BranchPlacement: Equatable, Sendable, Hashable {
    /// Connection point on the main cave/shaft network.
    public let anchor: CellPosition
    /// Corridor cells (empty, 3 cells wide).
    public let corridorCells: Set<Int>
    /// Reward room interior cells (empty).
    public let roomCells: Set<Int>
    /// Reward room wall cells (solid).
    public let wallCells: Set<Int>
    /// Center of the reward room.
    public let roomCenter: CellPosition
    /// Type of reward room.
    public let type: BranchType
}

/// A sealed pocket: small enclosed cavity requiring digging.
/// Contains a high-value reward inside solid walls.
public struct SealedPocket: Equatable, Sendable {
    /// Pocket center.
    public let center: CellPosition
    /// Solid wall cells forming the enclosure.
    public let wallCells: Set<Int>
    /// Interior empty/reward cells (accessible only by digging).
    public let interiorCells: Set<Int>
    /// Reward material inside the pocket.
    public let rewardMaterial: Material
}

/// Generates side branches and sealed pockets for a cave level.
/// All placement is deterministic from the seed and world size.
public struct BranchGenerator: Sendable {
    public let seed: UInt64
    public let width: Int
    public let height: Int
    public let originX: Int
    public let originY: Int

    // RNG namespace for branch placement (0x51DE00+ to avoid collision with
    // chamber salts 0xC4A900+ and shaft salts 0x5FAF00+).
    private static let branchSaltBase: UInt64 = 0x51DE00
    private static let pocketSaltBase: UInt64 = 0x51DF00

    public init(seed: UInt64, width: Int, height: Int) {
        self.seed = seed
        self.width = width
        self.height = height
        self.originX = -width / 2
        self.originY = -height / 2
    }

    /// Deterministic hash for coordinate-based RNG.
    private func hash2(_ x: Int, _ y: Int) -> UInt64 {
        var z = seed &+ UInt64(bitPattern: Int64(x)) &* 0x9e3779b97f4a7c15
            &+ UInt64(bitPattern: Int64(y)) &* 0xc2b2ae3d27d4eb4f
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }

    /// Places branches and optionally a sealed pocket, carving into `grid`.
    /// - Parameters:
    ///   - grid: Material grid to modify in place.
    ///   - shaftCells: Interior cells of vertical shafts (to anchor branches).
    ///   - shaftWallCells: Wall cells of shafts (for exclusion).
    ///   - chamberCells: Chamber interior cells (for exclusion).
    ///   - tunnelCells: Connectivity tunnel cells (for exclusion).
    ///   - layout: Spawn template layout (for footprint exclusion).
    ///   - spawn: Spawn cell in grid coordinates.
    ///   - goal: Goal cell in grid coordinates.
    /// - Returns: (branches, pocket, protectedCells, pocketWallCells) where
    ///   protectedCells includes all branch corridor, room, and wall cells that
    ///   material passes must not overwrite. pocketWallCells are the sealed pocket
    ///   wall cells that must also be protected from repairConnectivity carving.
    mutating func place(
        grid: inout [[Material]],
        shaftCells: Set<Int>,
        shaftWallCells: Set<Int>,
        chamberCells: Set<Int>,
        tunnelCells: Set<Int>,
        spawn: (Int, Int),
        goal: (Int, Int)
    ) -> (branches: [BranchPlacement], pocket: SealedPocket?, protectedCells: Set<Int>, pocketWallCells: Set<Int>) {

        var branches: [BranchPlacement] = []
        var pocket: SealedPocket? = nil
        var protectedCells = Set<Int>()

        // ---- Build exclusion zones ----
        // Hard exclusion: shaft walls + spawn/goal margin — NEVER reduced.
        // These are absolute no-go zones for branch corridors/rooms.
        var hardExclusion = shaftWallCells
        for dy in -10...10 {
            for dx in -10...10 {
                let sx = spawn.0 + dx
                let sy = spawn.1 + dy
                let gx = goal.0 + dx
                let gy = goal.1 + dy
                if sx >= 0 && sx < width && sy >= 0 && sy < height {
                    hardExclusion.insert(sy * width + sx)
                }
                if gx >= 0 && gx < width && gy >= 0 && gy < height {
                    hardExclusion.insert(gy * width + gx)
                }
            }
        }

        // Full exclusion for sealed pocket validation (includes all structural cells)
        var exclusionCells = shaftCells.union(shaftWallCells)
        exclusionCells.formUnion(chamberCells)
        exclusionCells.formUnion(tunnelCells)
        exclusionCells.formUnion(hardExclusion)

        // Strict branch exclusion for corridor/room carving: hardExclusion ONLY.
        // We never subtract shaftCells, chamberCells, or tunnelCells.
        // Branches must not overwrite shaft walls or enter spawn/goal margins.
        // Accumulates across placed branches to prevent overlap.
        var branchExclusion = hardExclusion

        // ---- Step 1: Determine branch count (1–3) from seed ----
        let seedInt = Int(truncatingIfNeeded: seed)
        let branchCount = 1 + Int(hash2(Int(Self.branchSaltBase), seedInt) % 3) // 1, 2, or 3

        // ---- Step 2: Collect candidate anchor points on main network ----
        // Anchors are shaft interior cells (main descent) that are empty.
        var candidateAnchors: [(Int, Int)] = []
        var emptyShaftCount = 0
        var farFromSpawnGoalCount = 0
        for key in shaftCells {
            let gy = key / width
            let gx = key % width
            // Must be empty and not too close to spawn/goal
            if grid[gy][gx] == .empty {
                emptyShaftCount += 1
                let dxSpawn = gx - spawn.0
                let dySpawn = gy - spawn.1
                let dxGoal = gx - goal.0
                let dyGoal = gy - goal.1
                let distSpawn = max(abs(dxSpawn), abs(dySpawn))
                let distGoal = max(abs(dxGoal), abs(dyGoal))
                // Minimum distance from spawn/goal: 10 cells
                if distSpawn >= 10 && distGoal >= 10 {
                    farFromSpawnGoalCount += 1
                    candidateAnchors.append((gx, gy))
                }
            }
        }

        // If no shaft anchors (shouldn't happen), fall back to any empty cell
        // connected to the main component (tunnelCells).
        if candidateAnchors.isEmpty {
            for key in tunnelCells {
                let gy = key / width
                let gx = key % width
                if grid[gy][gx] == .empty {
                    candidateAnchors.append((gx, gy))
                }
            }
        }

        // Shuffle anchors deterministically (sort first so input order is stable).
        var shuffler = DeterministicShuffler(seed: seed &+ 0xDEAD)
        candidateAnchors.sort { ($0.1, $0.0) < ($1.1, $1.0) } // sort by (gy, gx)
        candidateAnchors.shuffle(using: &shuffler)

        // ---- Step 3: Place branches ----
        var usedAnchors = Set<Int>()
        var branchCorridorCells = Set<Int>()
        var branchRoomCells = Set<Int>()
        var branchWallCells = Set<Int>()

        for branchIdx in 0..<branchCount {
            // First try the original anchor at branchIdx (preserves behavior for seeds that worked).
            // If that fails, fall back to trying other unused anchors.
            var anchorIndices: [Int] = []
            if branchIdx < candidateAnchors.count {
                anchorIndices.append(branchIdx)
            }
            // Add remaining unused anchors in order
            for i in 0..<candidateAnchors.count where i != branchIdx {
                anchorIndices.append(i)
            }

            var branchPlaced = false
            for anchorIdx in anchorIndices {
                let anchor = candidateAnchors[anchorIdx]
                let anchorKey = anchor.1 * width + anchor.0

                // Skip if anchor already used
                if usedAnchors.contains(anchorKey) {
                    continue
                }

                // Branch type from seed
                let typeHash = hash2(Int(Self.branchSaltBase + UInt64(branchIdx) + 2), seedInt)
                let typeIndex = Int(typeHash % UInt64(BranchType.allCases.count))
                let branchType = BranchType.allCases[typeIndex]

                // Try multiple directions for this anchor; pick the first one that carves successfully.
                // Directions: right, left, down-right, down-left (bias toward descending).
                let directions: [(Int, Int)] = [(1, 0), (-1, 0), (1, 1), (-1, 1)]
                var placed = false
                for (dirX, dirY) in directions where !placed {
                    if let placement = carveBranch(
                        grid: &grid,
                        anchor: anchor,
                        dirX: dirX,
                        dirY: dirY,
                        branchType: branchType,
                        branchIdx: branchIdx,
                        seedInt: seedInt,
                        exclusionCells: branchExclusion,
                        branchCorridorCells: &branchCorridorCells,
                        branchRoomCells: &branchRoomCells,
                        branchWallCells: &branchWallCells
                    ) {
                        branches.append(placement)
                        usedAnchors.insert(anchorKey)
                        // Add new branch cells to exclusion for subsequent branches
                        exclusionCells.formUnion(placement.corridorCells.map { Int($0) })
                        exclusionCells.formUnion(placement.roomCells.map { Int($0) })
                        exclusionCells.formUnion(placement.wallCells.map { Int($0) })
                        branchExclusion.formUnion(placement.corridorCells.map { Int($0) })
                        branchExclusion.formUnion(placement.roomCells.map { Int($0) })
                        branchExclusion.formUnion(placement.wallCells.map { Int($0) })
                        placed = true
                        branchPlaced = true
                    }
                }
                if branchPlaced { break }
            }
            if !branchPlaced { break }
        }

        // ---- Step 4: Place sealed pocket (10–15% chance) ----
        let pocketHash = hash2(Int(Self.pocketSaltBase), seedInt)
        let pocketChance = pocketHash % 100
        if pocketChance < 12 { // ~12% chance
            if let placedPocket = placeSealedPocket(
                grid: &grid,
                exclusionCells: exclusionCells,
                seedInt: seedInt
            ) {
                pocket = placedPocket
            }
        }

        // ---- Step 5: Collect all protected cells ----
        protectedCells.formUnion(branchCorridorCells)
        protectedCells.formUnion(branchRoomCells)
        protectedCells.formUnion(branchWallCells)
        var pocketWallCells = Set<Int>()
        if let pocket = pocket {
            pocketWallCells.formUnion(pocket.wallCells.map { Int($0) })
            protectedCells.formUnion(pocketWallCells)
            protectedCells.formUnion(pocket.interiorCells.map { Int($0) })
        }

        return (branches, pocket, protectedCells, pocketWallCells)
    }

    /// Carves a single branch from anchor in the given direction.
    /// Corridor: 3 cells wide, 10–30 cells long, ends in a reward room.
    private func carveBranch(
        grid: inout [[Material]],
        anchor: (Int, Int),
        dirX: Int,
        dirY: Int,
        branchType: BranchType,
        branchIdx: Int,
        seedInt: Int,
        exclusionCells: Set<Int>,
        branchCorridorCells: inout Set<Int>,
        branchRoomCells: inout Set<Int>,
        branchWallCells: inout Set<Int>
    ) -> BranchPlacement? {

        let w = width
        let h = height
        let (ax, ay) = anchor

        // Corridor length: 10–30 cells
        let lenHash = hash2(Int(Self.branchSaltBase + UInt64(branchIdx) + 3), seedInt)
        let corridorLength = 10 + Int(lenHash % 21) // 10..30

        // Room size varies by type
        let (roomW, roomH): (Int, Int)
        switch branchType {
        case .goldVault: (roomW, roomH) = (9, 7)
        case .spellCache: (roomW, roomH) = (7, 7)
        case .flaskStash: (roomW, roomH) = (7, 5)
        case .shortcutUp: (roomW, roomH) = (7, 15) // Tall vertical shaft
        }

        // Corridor path: 3 cells wide
        // Start 12 cells away from anchor to clear shaft walls
        // (max shaft width 10 -> half-width 5, 2-cell flank walls at center±7,
        // offset 12 keeps the 3-wide corridor ≥1 cell clear of outer flank walls
        // even for edge anchors: anchor(center-4) + 12 - 1 > center+7).
        var corridorPath: [(Int, Int)] = []
        var cx = ax + dirX * 12
        var cy = ay + dirY * 12

        // Step 1: Validate entire corridor path before carving
        var failedAt: Int? = nil
        var failedKey: Int? = nil
        for step in 0..<corridorLength {
            // Check bounds
            if cx < 2 || cx >= w - 2 || cy < 2 || cy >= h - 2 { failedAt = step; break }

            // Corridor cells (3 wide)
            for dx in -1...1 {
                let nx = cx + dx
                let ny = cy
                if nx < 0 || nx >= w || ny < 0 || ny >= h { failedAt = step; break }
                let key = ny * w + nx
                if exclusionCells.contains(key) && !branchCorridorCells.contains(key) {
                    failedAt = step
                    failedKey = key
                    break
                }
                corridorPath.append((nx, ny))
            }
            if failedAt != nil { break }

            // Advance
            cx += dirX
            cy += dirY
        }
        if let failStep = failedAt {
            return nil
        }

        // Room center is at the end of corridor
        let roomCenterX = corridorPath.last!.0
        let roomCenterY = corridorPath.last!.1

        // Carve room with solid walls
        let roomMinX = roomCenterX - roomW / 2
        let roomMaxX = roomCenterX + roomW / 2
        let roomMinY = roomCenterY - roomH / 2
        let roomMaxY = roomCenterY + roomH / 2

        // Check room fits and doesn't hit exclusion
        for gy in (roomMinY - 1)...(roomMaxY + 1) {
            for gx in (roomMinX - 1)...(roomMaxX + 1) {
                if gx < 0 || gx >= w || gy < 0 || gy >= h { return nil }
                let key = gy * w + gx
                let isWall = (gx == roomMinX - 1 || gx == roomMaxX + 1 || gy == roomMinY - 1 || gy == roomMaxY + 1)
                let isInterior = !isWall
                if isInterior && exclusionCells.contains(key) && !branchCorridorCells.contains(key) && !branchRoomCells.contains(key) {
                    return nil
                }
                if isWall && grid[gy][gx] != .solid && grid[gy][gx] != .empty {
                    // Wall position has a material we shouldn't overwrite
                    // Allow if it's already solid (rock) or empty (we'll make it solid)
                }
            }
        }

        // Carve corridor (3 wide)
        var finalCorridorCells = Set<Int>()
        for (gx, gy) in corridorPath {
            grid[gy][gx] = .empty
            let key = gy * w + gx
            finalCorridorCells.insert(key)
            branchCorridorCells.insert(key)
        }

        // Carve room interior
        var finalRoomCells = Set<Int>()
        for gy in roomMinY...roomMaxY {
            for gx in roomMinX...roomMaxX {
                grid[gy][gx] = .empty
                let key = gy * w + gx
                finalRoomCells.insert(key)
                branchRoomCells.insert(key)
            }
        }

        // Build solid walls around room (1 cell thick), leaving entrance open for corridor
        // Determine entrance direction (opposite to corridor direction)
        var entranceCells = Set<Int>()
        if dirX == 1 {
            // Corridor came from left, entrance on left wall
            for dy in -1...1 {
                entranceCells.insert((roomCenterY + dy) * w + (roomMinX - 1))
            }
        } else if dirX == -1 {
            // Corridor came from right, entrance on right wall
            for dy in -1...1 {
                entranceCells.insert((roomCenterY + dy) * w + (roomMaxX + 1))
            }
        } else if dirY == 1 {
            // Corridor came from above, entrance on top wall
            for dx in -1...1 {
                entranceCells.insert((roomMinY - 1) * w + (roomCenterX + dx))
            }
        } else if dirY == -1 {
            // Corridor came from below, entrance on bottom wall
            for dx in -1...1 {
                entranceCells.insert((roomMaxY + 1) * w + (roomCenterX + dx))
            }
        }

        var finalWallCells = Set<Int>()
        for gy in (roomMinY - 1)...(roomMaxY + 1) {
            for gx in (roomMinX - 1)...(roomMaxX + 1) {
                let isInterior = (gx >= roomMinX && gx <= roomMaxX && gy >= roomMinY && gy <= roomMaxY)
                let key = gy * w + gx
                if !isInterior && !entranceCells.contains(key) {
                    // Only build walls on solid rock; do not overwrite empty space (main cave, tunnels, etc.)
                    if grid[gy][gx] == .solid {
                        grid[gy][gx] = .solid
                        finalWallCells.insert(key)
                        branchWallCells.insert(key)
                    }
                }
            }
        }

        // Place reward material in room based on type
        placeReward(grid: &grid, roomMinX: roomMinX, roomMaxX: roomMaxX,
                    roomMinY: roomMinY, roomMaxY: roomMaxY, type: branchType)

        let roomCenter = CellPosition(x: originX + roomCenterX, y: originY + roomCenterY)
        let anchorPos = CellPosition(x: originX + ax, y: originY + ay)

        return BranchPlacement(
            anchor: anchorPos,
            corridorCells: finalCorridorCells,
            roomCells: finalRoomCells,
            wallCells: finalWallCells,
            roomCenter: roomCenter,
            type: branchType
        )
    }

    /// Places reward material inside a room based on branch type.
    private func placeReward(
        grid: inout [[Material]],
        roomMinX: Int, roomMaxX: Int,
        roomMinY: Int, roomMaxY: Int,
        type: BranchType
    ) {
        let w = width
        let cx = (roomMinX + roomMaxX) / 2
        let cy = (roomMinY + roomMaxY) / 2

        switch type {
        case .goldVault:
            // Dense gold veins: fill ~60% of room with gold
            for gy in roomMinY...roomMaxY {
                for gx in roomMinX...roomMaxX {
                    let hsh = hash2(gx * 17, gy * 13)
                    if hsh % 5 < 3 { // 60%
                        grid[gy][gx] = .gold
                    }
                }
            }
        case .spellCache:
            // Magic liquid pool in center (2x2)
            if cy + 1 <= roomMaxY && cx + 1 <= roomMaxX {
                grid[cy][cx] = .magicLiquid
                grid[cy][cx + 1] = .magicLiquid
                grid[cy + 1][cx] = .magicLiquid
                grid[cy + 1][cx + 1] = .magicLiquid
            }
        case .flaskStash:
            // Concentrated magic liquid + some gold
            grid[cy][cx] = .magicLiquid
            if cx + 1 <= roomMaxX { grid[cy][cx + 1] = .gold }
            if cy + 1 <= roomMaxY { grid[cy + 1][cx] = .gold }
        case .shortcutUp:
            // Vertical shaft already carved by room shape (tall empty space with solid walls)
            // Place a small gold nugget at bottom as marker
            grid[roomMaxY][cx] = .gold
        }
    }

    /// Places a sealed pocket: small solid-walled cavity with high-value reward.
    /// Returns nil if no valid position found.
    private func placeSealedPocket(
        grid: inout [[Material]],
        exclusionCells: Set<Int>,
        seedInt: Int
    ) -> SealedPocket? {

        let w = width
        let h = height

        // Pocket size: 3x3 to 5x5 interior
        let sizeHash = hash2(Int(Self.pocketSaltBase + 1), seedInt)
        let interiorW = 3 + Int(sizeHash % 3) // 3, 4, or 5
        let interiorH = 3 + Int((sizeHash >> 8) % 3)

        // Search for a valid position (solid rock area away from everything)
        // Try up to 50 candidate positions
        for attempt in 0..<50 {
            let posHash = hash2(Int(Self.pocketSaltBase + 2 + UInt64(attempt)), seedInt)
            let gx = 2 + Int(posHash % UInt64(w - 4))
            let gy = 2 + Int((posHash >> 16) % UInt64(h - 4))

            let roomMinX = gx - interiorW / 2
            let roomMaxX = gx + interiorW / 2
            let roomMinY = gy - interiorH / 2
            let roomMaxY = gy + interiorH / 2

            // Check bounds
            if roomMinX - 1 < 0 || roomMaxX + 1 >= w || roomMinY - 1 < 0 || roomMaxY + 1 >= h {
                continue
            }

            // Check entire pocket area (interior + walls) is solid rock and not excluded
            var valid = true
            var wallCells = Set<Int>()
            var interiorCells = Set<Int>()

            for gy2 in (roomMinY - 1)...(roomMaxY + 1) {
                for gx2 in (roomMinX - 1)...(roomMaxX + 1) {
                    let key = gy2 * w + gx2
                    let isWall = (gx2 == roomMinX - 1 || gx2 == roomMaxX + 1 || gy2 == roomMinY - 1 || gy2 == roomMaxY + 1)
                    if isWall {
                        // Wall must be solid rock (or become solid)
                        if grid[gy2][gx2] != .solid && grid[gy2][gx2] != .empty {
                            valid = false
                            break
                        }
                        if exclusionCells.contains(key) {
                            valid = false
                            break
                        }
                        wallCells.insert(key)
                    } else {
                        // Interior must be empty/solid (will be carved)
                        if grid[gy2][gx2] != .empty && grid[gy2][gx2] != .solid {
                            valid = false
                            break
                        }
                        if exclusionCells.contains(key) {
                            valid = false
                            break
                        }
                        interiorCells.insert(key)
                    }
                }
                if !valid { break }
            }

            if !valid { continue }

            // Carve pocket interior (empty)
            for gy2 in roomMinY...roomMaxY {
                for gx2 in roomMinX...roomMaxX {
                    grid[gy2][gx2] = .empty
                }
            }

            // Ensure walls are solid
            for key in wallCells {
                let gy2 = key / w
                let gx2 = key % w
                grid[gy2][gx2] = .solid
            }

            // Place high-value reward inside
            let rewardHash = hash2(Int(Self.pocketSaltBase + 3), seedInt)
            let rewardMaterial: Material
            switch rewardHash % 4 {
            case 0: rewardMaterial = .gold
            case 1: rewardMaterial = .magicLiquid
            case 2: rewardMaterial = .gold // Extra gold
            default: rewardMaterial = .magicLiquid // Extra magic liquid
            }

            // Place reward at center
            grid[gy][gx] = rewardMaterial

            return SealedPocket(
                center: CellPosition(x: originX + gx, y: originY + gy),
                wallCells: wallCells,
                interiorCells: interiorCells,
                rewardMaterial: rewardMaterial
            )
        }

        return nil
    }
}

/// Deterministic shuffler using the same hash function.
struct DeterministicShuffler: RandomNumberGenerator {
    var seed: UInt64
    var counter: UInt64 = 0

    mutating func next() -> UInt64 {
        var z = seed &+ counter &* 0x9e3779b97f4a7c15
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        counter &+= 1
        return z ^ (z >> 31)
    }
}

extension Array {
    mutating func shuffle(using rng: inout DeterministicShuffler) {
        var n = count
        while n > 1 {
            let i = Int(rng.next() % UInt64(n))
            n -= 1
            swapAt(i, n)
        }
    }
}