# Goal runbook: fix-cave-side-areas-branchgenerator-edit-retry

Pre-read-verified edit-anchor runbook for the `cave-side-areas` parent goal's `Sources/SimulationCore/World/BranchGenerator.swift` pass. Consumed by the implementer so its edit `oldString` values match the current file content on main and avoid `pass-tool :: edit :: N: ...` failures.

Status: committed deliverable of goal `cave-side-areas-branchgenerator-edit-retry` (infra/tests-infra fix only, no gameplay effect).

## Target file

`Sources/SimulationCore/World/BranchGenerator.swift` — target path relative to the repo root.

Reference (current main): `/Users/nora/Noirpx-worktrees/integration-main/Sources/SimulationCore/World/BranchGenerator.swift` — verified 627 lines in this session, file ends with a newline.

## Self-check grep table (run against the current main file before any edit)

```sh
F=/Users/nora/Noirpx-worktrees/integration-main/Sources/SimulationCore/World/BranchGenerator.swift
grep -c '' "$F"                                          # 627 (file ends with newline)
grep -n 'public enum BranchType:' "$F"                    # line 8 (single occurrence)
grep -n 'public struct BranchPlacement:' "$F"             # line 16 (single occurrence)
grep -n 'public struct SealedPocket:' "$F"                # line 33 (single occurrence)
grep -n 'public struct BranchGenerator:' "$F"             # line 46 (single occurrence)
grep -n 'private static let branchSaltBase' "$F"          # line 55 (single occurrence)
grep -n 'private static let pocketSaltBase' "$F"          # line 56 (single occurrence)
grep -n 'public init(seed: UInt64, width: Int, height: Int)' "$F"  # line 58 (single occurrence)
grep -n 'private func hash2(' "$F"                         # line 67 (single occurrence)
grep -n 'mutating func place(' "$F"                        # line 89 (single occurrence)
grep -n 'private func carveBranch(' "$F"                   # line 278 (single occurrence)
grep -n 'private func placeReward(' "$F"                   # line 453 (single occurrence)
grep -n 'private func placeSealedPocket(' "$F"             # line 496 (single occurrence)
grep -n 'struct DeterministicShuffler:' "$F"               # line 605 (single occurrence)
grep -n 'mutating func shuffle(using rng:' "$F"            # line 619 (single occurrence)
grep -c 'grid\[gy\]\[gx\] = \.empty' "$F"                  # 2 occurrences (repeated pattern)
grep -c 'grid\[gy\]\[gx\] = \.solid' "$F"                  # 1 occurrence (repeated pattern)
grep -n 'extension Array {' "$F"                           # line 618 (single occurrence)
```

Line numbers above are guidance only; verbatim strings are the anchors.

## Mandatory pre-read mandate

Before every `edit`, re-`read` the file immediately before editing and copy `oldString` exactly from the fresh read (whitespace, indentation, line endings). Line numbers above are guidance only; verbatim strings are the anchors. After a failed edit, re-read before retrying. Never call `edit` with `oldString == newString` (AGENTS.md: a no-op is forbidden). No `oldString`/`newString` block in this runbook may contain an ellipsis — every block is complete text, character-for-character.

## Verbatim anchor strings (copied verbatim from current main)

### Anchor 1 — `BranchType` enum (line 8) — SINGLE occurrence (unique)

```
/// Type of reward room at the end of a branch.
public enum BranchType: Equatable, Sendable, CaseIterable, Hashable {
    case goldVault      // Dense gold veins
    case spellCache     // Magic liquid pool (placeholder for spell pedestal)
    case flaskStash     // Concentrated magic liquid
    case shortcutUp     // Vertical shaft connecting back toward spawn
}
```

### Anchor 2 — `BranchPlacement` struct (line 16) — SINGLE occurrence (unique)

```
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
```

### Anchor 3 — `SealedPocket` struct (line 33) — SINGLE occurrence (unique)

```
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
```

### Anchor 4 — `BranchGenerator` struct declaration (line 46) — SINGLE occurrence (unique)

```
/// Generates side branches and sealed pockets for a cave level.
/// All placement is deterministic from the seed and world size.
public struct BranchGenerator: Sendable {
    public let seed: UInt64
    public let width: Int
    public let height: Int
    public let originX: Int
    public let originY: Int
```

### Anchor 5 — RNG salt constants (lines 55–56) — SINGLE occurrence each (unique)

```
    // RNG namespace for branch placement (0x51DE00+ to avoid collision with
    // chamber salts 0xC4A900+ and shaft salts 0x5FAF00+).
    private static let branchSaltBase: UInt64 = 0x51DE00
    private static let pocketSaltBase: UInt64 = 0x51DF00
```

### Anchor 6 — `init` method (lines 58–64) — SINGLE occurrence (unique)

```
    public init(seed: UInt64, width: Int, height: Int) {
        self.seed = seed
        self.width = width
        self.height = height
        self.originX = -width / 2
        self.originY = -height / 2
    }
```

### Anchor 7 — `hash2` function (lines 67–73) — SINGLE occurrence (unique)

```
    /// Deterministic hash for coordinate-based RNG.
    private func hash2(_ x: Int, _ y: Int) -> UInt64 {
        var z = seed &+ UInt64(bitPattern: Int64(x)) &* 0x9e3779b97f4a7c15
            &+ UInt64(bitPattern: Int64(y)) &* 0xc2b2ae3d27d4eb4f
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }
```

### Anchor 8 — `place` method signature and opening (lines 89–102) — SINGLE occurrence (unique)

```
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
```

### Anchor 9 — `carveBranch` function signature and opening (lines 278–295) — SINGLE occurrence (unique)

```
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
```

### Anchor 10 — `placeReward` function signature and opening (lines 453–462) — SINGLE occurrence (unique)

```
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
```

### Anchor 11 — `placeSealedPocket` function signature and opening (lines 496–508) — SINGLE occurrence (unique)

```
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
```

### Anchor 12 — `DeterministicShuffler` struct (lines 605–616) — SINGLE occurrence (unique)

```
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
```

### Anchor 13 — `Array.shuffle` extension (lines 618–627) — SINGLE occurrence (unique)

```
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
```

## Repeated patterns — DO NOT USE AS IS (require extended unique context)

The following patterns occur multiple times and will cause `Found N matches` if used alone. If an edit targets one of these locations, use a surrounding unique block (e.g., include the function signature + the specific line) as the `oldString`.

- `grid[gy][gx] = .empty` — 2 occurrences across `carveBranch` and `placeSealedPocket`
- `grid[gy][gx] = .solid` — 1 occurrence in `placeSealedPocket`
- `exclusionCells.contains(key)` — 4 occurrences

## Verification script reference

Run the in-repo verification script after edits to confirm anchors still match:

```sh
./scripts/verify-cave-side-areas-branchgenerator-anchors.sh
```

The script checks the anchors against the current `Sources/SimulationCore/World/BranchGenerator.swift` and exits non-zero on any mismatch.

## What this goal does NOT do

- No change to `Sources/SimulationCore/World/BranchGenerator.swift` on main or in this worktree (`git diff main...HEAD -- Sources/SimulationCore/World/BranchGenerator.swift` empty at merge).
- No change to any game source or `Tests/` file (`git diff main...HEAD -- Sources/` empty at merge; `git diff main...HEAD -- Tests/` empty at merge).
- No gameplay or simulation change (only anchors are recorded; `BranchGenerator.swift` behavior is untouched).
- No version bump (this goal is docs-only, no visual/gameplay effect; `MARKETING_VERSION` unchanged by this goal, matching the `fix-levitation-edit-failures` precedent).
- No loop-machinery or implementer-agent edits (`autoloop.sh`, `goalq.py`, `toolreview.py` untouched).
- No no-op `edit` calls.
- The parent `cave-side-areas` pass owns any actual `BranchGenerator.swift` edits; this runbook only records the verbatim anchors from the current main baseline so those parent-pass edits apply cleanly.

## What the parent `cave-side-areas` pass must still do

Re-run its edit operations on `BranchGenerator.swift` using these verbatim anchors (not stale line numbers or text from prior commits). Re-read `/Users/nora/Noirpx-worktrees/integration-main/Sources/SimulationCore/World/BranchGenerator.swift` fresh before every edit and copy `oldString` exactly. Before each edit, search the fresh read for `newString`; if `newString` is already present, skip the edit rather than re-applying it (AGENTS.md conventions rule #3). After a failed edit, re-read before retrying (rule #5). No `oldString == newString` no-op edits.