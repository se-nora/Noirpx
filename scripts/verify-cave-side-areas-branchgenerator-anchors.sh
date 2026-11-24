#!/usr/bin/env bash
# Verification script for fix-cave-side-areas-branchgenerator-edit-retry goal
# Checks thirteen verbatim anchor strings against the CURRENT BranchGenerator.swift (main branch)
# Exits non-zero on any mismatch.

set -euo pipefail

REF_FILE="/Users/nora/Noirpx-worktrees/integration-main/Sources/SimulationCore/World/BranchGenerator.swift"

if [[ ! -f "$REF_FILE" ]]; then
    echo "ERROR: Reference file not found: $REF_FILE" >&2
    exit 1
fi

echo "Verifying cave-side-areas-branchgenerator anchors against current main: $REF_FILE"
echo

# Use Python for reliable multiline matching
python3 << 'PYEOF'
import sys

with open("/Users/nora/Noirpx-worktrees/integration-main/Sources/SimulationCore/World/BranchGenerator.swift") as f:
    content = f.read()

# Anchor 1: BranchType enum
anchor1 = '''/// Type of reward room at the end of a branch.
public enum BranchType: Equatable, Sendable, CaseIterable, Hashable {
    case goldVault      // Dense gold veins
    case spellCache     // Magic liquid pool (placeholder for spell pedestal)
    case flaskStash     // Concentrated magic liquid
    case shortcutUp     // Vertical shaft connecting back toward spawn
}'''
if anchor1 in content:
    print("✓ Anchor 1 (BranchType enum) matches current main")
else:
    print("✗ Anchor 1 (BranchType enum) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 2: BranchPlacement struct
anchor2 = '''/// Geometry of a placed branch.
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
}'''
if anchor2 in content:
    print("✓ Anchor 2 (BranchPlacement struct) matches current main")
else:
    print("✗ Anchor 2 (BranchPlacement struct) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 3: SealedPocket struct
anchor3 = '''/// A sealed pocket: small enclosed cavity requiring digging.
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
}'''
if anchor3 in content:
    print("✓ Anchor 3 (SealedPocket struct) matches current main")
else:
    print("✗ Anchor 3 (SealedPocket struct) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 4: BranchGenerator struct declaration
anchor4 = '''/// Generates side branches and sealed pockets for a cave level.
/// All placement is deterministic from the seed and world size.
public struct BranchGenerator: Sendable {
    public let seed: UInt64
    public let width: Int
    public let height: Int
    public let originX: Int
    public let originY: Int'''
if anchor4 in content:
    print("✓ Anchor 4 (BranchGenerator struct declaration) matches current main")
else:
    print("✗ Anchor 4 (BranchGenerator struct declaration) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 5: RNG salt constants
anchor5 = '''    // RNG namespace for branch placement (0x51DE00+ to avoid collision with
    // chamber salts 0xC4A900+ and shaft salts 0x5FAF00+).
    private static let branchSaltBase: UInt64 = 0x51DE00
    private static let pocketSaltBase: UInt64 = 0x51DF00'''
if anchor5 in content:
    print("✓ Anchor 5 (RNG salt constants) matches current main")
else:
    print("✗ Anchor 5 (RNG salt constants) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 6: init method
anchor6 = '''    public init(seed: UInt64, width: Int, height: Int) {
        self.seed = seed
        self.width = width
        self.height = height
        self.originX = -width / 2
        self.originY = -height / 2
    }'''
if anchor6 in content:
    print("✓ Anchor 6 (init method) matches current main")
else:
    print("✗ Anchor 6 (init method) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 7: hash2 function
anchor7 = '''    /// Deterministic hash for coordinate-based RNG.
    private func hash2(_ x: Int, _ y: Int) -> UInt64 {
        var z = seed &+ UInt64(bitPattern: Int64(x)) &* 0x9e3779b97f4a7c15
            &+ UInt64(bitPattern: Int64(y)) &* 0xc2b2ae3d27d4eb4f
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }'''
if anchor7 in content:
    print("✓ Anchor 7 (hash2 function) matches current main")
else:
    print("✗ Anchor 7 (hash2 function) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 8: place method signature and opening
anchor8 = '''    mutating func place(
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
        var protectedCells = Set<Int>()'''
if anchor8 in content:
    print("✓ Anchor 8 (place method signature and opening) matches current main")
else:
    print("✗ Anchor 8 (place method signature and opening) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 9: carveBranch function signature and opening
anchor9 = '''    private func carveBranch(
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
        let (ax, ay) = anchor'''
if anchor9 in content:
    print("✓ Anchor 9 (carveBranch function signature and opening) matches current main")
else:
    print("✗ Anchor 9 (carveBranch function signature and opening) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 10: placeReward function signature and opening
anchor10 = '''    /// Places reward material inside a room based on branch type.
    private func placeReward(
        grid: inout [[Material]],
        roomMinX: Int, roomMaxX: Int,
        roomMinY: Int, roomMaxY: Int,
        type: BranchType
    ) {
        let w = width
        let cx = (roomMinX + roomMaxX) / 2
        let cy = (roomMinY + roomMaxY) / 2'''
if anchor10 in content:
    print("✓ Anchor 10 (placeReward function signature and opening) matches current main")
else:
    print("✗ Anchor 10 (placeReward function signature and opening) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 11: placeSealedPocket function signature and opening
anchor11 = '''    /// Places a sealed pocket: small solid-walled cavity with high-value reward.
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
        let interiorH = 3 + Int((sizeHash >> 8) % 3)'''
if anchor11 in content:
    print("✓ Anchor 11 (placeSealedPocket function signature and opening) matches current main")
else:
    print("✗ Anchor 11 (placeSealedPocket function signature and opening) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 12: DeterministicShuffler struct
anchor12 = '''/// Deterministic shuffler using the same hash function.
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
}'''
if anchor12 in content:
    print("✓ Anchor 12 (DeterministicShuffler struct) matches current main")
else:
    print("✗ Anchor 12 (DeterministicShuffler struct) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Anchor 13: Array.shuffle extension
anchor13 = '''extension Array {
    mutating func shuffle(using rng: inout DeterministicShuffler) {
        var n = count
        while n > 1 {
            let i = Int(rng.next() % UInt64(n))
            n -= 1
            swapAt(i, n)
        }
    }
}'''
if anchor13 in content:
    print("✓ Anchor 13 (Array.shuffle extension) matches current main")
else:
    print("✗ Anchor 13 (Array.shuffle extension) MISMATCH in current main", file=sys.stderr)
    sys.exit(1)

# Single-occurrence checks for repeated patterns
empty_count = content.count('grid[gy][gx] = .empty')
if empty_count != 2:
    print(f"✗ Expected 2 occurrences of 'grid[gy][gx] = .empty', found {empty_count}", file=sys.stderr)
    sys.exit(1)
else:
    print(f"✓ Repeated pattern check: 2 occurrences of grid[gy][gx] = .empty as expected")

solid_count = content.count('grid[gy][gx] = .solid')
if solid_count != 1:
    print(f"✗ Expected 1 occurrence of 'grid[gy][gx] = .solid', found {solid_count}", file=sys.stderr)
    sys.exit(1)
else:
    print(f"✓ Repeated pattern check: 1 occurrence of grid[gy][gx] = .solid as expected")

print()
print("All thirteen anchors verified successfully against current main!")
PYEOF
