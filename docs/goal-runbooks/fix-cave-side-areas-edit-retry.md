# Goal runbook: fix-cave-side-areas-edit-retry

Pre-read-verified edit-anchor runbook for the `cave-side-areas` parent goal's `Sources/SimulationCore/World/CaveWorldGenerator.swift` pass. Consumed by the implementer so its edit `oldString` values match the current file content on main and avoid `pass-tool :: edit :: N: ...` failures.

Status: committed deliverable of goal `cave-side-areas-edit-retry` (infra/tests-infra fix only, no gameplay effect).

## Target file

`Sources/SimulationCore/World/CaveWorldGenerator.swift` — target path relative to the repo root.

Reference (current main): `/Users/nora/Noirpx-worktrees/integration-main/Sources/SimulationCore/World/CaveWorldGenerator.swift` — verified 3115 lines in this session, file ends with a newline.

## Self-check grep table (run against the current main file before any edit)

```sh
F=/Users/nora/Noirpx-worktrees/integration-main/Sources/SimulationCore/World/CaveWorldGenerator.swift
grep -c '' "$F"                                          # 3115 (file ends with newline)
grep -n '// MARK: - Chamber Types' "$F"                  # line 259 (single occurrence)
grep -n 'public struct CaveChamber' "$F"                 # line 286 (single occurrence)
grep -n 'public struct CaveShaft' "$F"                   # line 301 (single occurrence)
grep -n 'private func placeChambers(' "$F"                # line 493 (def), line 1206 (call)
grep -n 'private func placeShafts(' "$F"                  # line 661 (def), line 1313 (call)
grep -n 'private func revalidateChambers(' "$F"           # line 959 (def), line 1889 (call)
grep -n 'private func generateFull(' "$F"                # line 1020 (single occurrence)
grep -n 'func generateInspected(' "$F"                    # line 1997 (single occurrence)
grep -n 'public func generateWithChambers(' "$F"          # line 2005 (single occurrence)
grep -n 'public func generateWithShafts(' "$F"           # line 2013 (single occurrence)
grep -n '// MARK: - Connectivity' "$F"                   # line 2850 (single occurrence)
grep -n '// MARK: - Stamping' "$F"                       # line 3080 (single occurrence)
grep -n 'var protectedCells = shaftCells.union' "$F"     # line 1732 (single occurrence)
grep -n 'revalidateChambers(' "$F"                       # line 959 (def) + line 1889 (call)
grep -c '// DEBUG: check shaft bottom' "$F"              # 15 occurrences (repeated DEBUG blocks)
grep -n 'placeBlood(grid: &grid' "$F"                    # line 2783 (call in pipeline)
```

Line numbers above are guidance only; verbatim strings are the anchors.

## Mandatory pre-read mandate

Before every `edit`, re-`read` the file immediately before editing and copy `oldString` exactly from the fresh read (whitespace, indentation, line endings). Line numbers above are guidance only; verbatim strings are the anchors. After a failed edit, re-read before retrying. Never call `edit` with `oldString == newString` (AGENTS.md: a no-op is forbidden). No `oldString`/`newString` block in this runbook may contain an ellipsis — every block is complete text, character-for-character.

## Verbatim anchor strings (copied verbatim from current main)

### Anchor 1 — `CaveChamber` struct (line 286) — SINGLE occurrence (unique)

```
/// A placed chamber with its interior bounds and biome band index.
public struct CaveChamber: Equatable, Sendable {
    let interior: Rect   // empty interior (excludes 1-cell wall ring)
    let bandIndex: Int   // index into biomeConfig.bands (bottom-to-top)

    var wallRect: Rect {
        Rect(minX: interior.minX - 1, maxX: interior.maxX + 1,
             minY: interior.minY - 1, maxY: interior.maxY + 1)
    }

    var width: Int { interior.width }
    var height: Int { interior.height }
    var area: Int { interior.area }
}
```

### Anchor 2 — `CaveShaft` struct (line 301) — SINGLE occurrence (unique)

```
/// A placed vertical descent shaft with its interior bounds and wall ring.
public struct CaveShaft: Equatable, Sendable {
    /// Interior empty column: inclusive column range [left, right], inclusive row range [top, bottom].
    /// top < bottom (grid row 0 = top of world).
    let interiorLeft: Int
    let interiorRight: Int
    let interiorTop: Int
    let interiorBottom: Int

    /// Wall ring bounds (includes 2-cell flank walls on each side + 1 cell above top / below bottom).
    var wallRing: Rect {
        Rect(
            minX: interiorLeft - 2,
            maxX: interiorRight + 2,
            minY: interiorTop - 1,
            maxY: interiorBottom + 1
        )
    }

    var width: Int { interiorRight - interiorLeft + 1 }
    var depth: Int { interiorBottom - interiorTop + 1 }

    func contains(_ x: Int, _ y: Int) -> Bool {
        x >= interiorLeft && x <= interiorRight && y >= interiorTop && y <= interiorBottom
    }
}
```

### Anchor 3 — `placeChambers` call site in `generateFull` (lines 1206–1220) — includes `chamberCells: &chamberCells`

```
            placeChambers(
                grid: &grid,
                width: w,
                height: h,
                originX: originX,
                originY: originY,
                biomeConfig: biomeConfig,
                layout: templateLayout!,
                spawn: safetySpawn,
                goal: safetyGoal,
                seed: seed,
                chambers: &placedChambers,
                chamberCells: &chamberCells
            )
```

### Anchor 4 — `placeShafts` call site in `generateFull` (lines 1313–1330) — includes `chambers: placedChambers`

```
        placeShafts(
            grid: &grid,
            width: w,
            height: h,
            originX: originX,
            originY: originY,
            biomeConfig: biomeConfig,
            layout: shaftLayout,
            spawn: provisionalSpawn,
            goal: provisionalGoal,
            seed: seed,
            chambers: placedChambers,
            chamberCells: chamberCells,
            tunnelCells: tunnelCells,
            shafts: &placedShafts,
            shaftCells: &shaftCells,
            shaftWallCells: &shaftWallCells
        )
```

### Anchor 5 — `protectedCells` variable (line 1732) — SINGLE occurrence (unique)

```
        var protectedCells = shaftCells.union(shaftWallCells)
```

### Anchor 6 — `revalidateChambers` call site (lines 1889–1900) — SINGLE occurrence

```
        if !placedChambers.isEmpty && layout != nil {
            revalidateChambers(
                grid: &grid,
                width: w,
                height: h,
                originX: originX,
                originY: originY,
                spawn: finalSpawnCell2,
                goal: finalGoalCell2,
                chambers: &placedChambers,
                chamberCells: &chamberCells
            )
        }
```

### Anchor 7 — `generateInspected` / `generateWithChambers` / `generateWithShafts` signatures (lines 1997–2017) — three signatures, each unique

```
    func generateInspected(stampSpawnTemplate: Bool, capturePrePass: Bool) -> (world: CaveWorld, prePass: [[Material]]?) {
    public func generateWithChambers(stampSpawnTemplate: Bool, capturePrePass: Bool) -> (world: CaveWorld, prePass: [[Material]]?, chambers: [CaveChamber]) {
    public func generateWithShafts(stampSpawnTemplate: Bool, capturePrePass: Bool) -> (world: CaveWorld, prePass: [[Material]]?, chambers: [CaveChamber], shafts: [CaveShaft]) {
```

### Anchor 8 — `// MARK: - Connectivity` (line 2850) — SINGLE occurrence (unique insertion point)

```
    // MARK: - Connectivity

    /// True when open space connects two grid positions.
```

### Anchor 9 — `// MARK: - Stamping` (line 3080) — SINGLE occurrence (unique)

```
    // MARK: - Stamping

    public func stamp(into simulation: inout Simulation, tick: UInt64) throws {
```

## Verification script reference

Run the in-repo verification script after edits to confirm anchors still match:

```sh
./scripts/verify-cave-side-areas-anchors.sh
```

The script checks the anchors against the current `Sources/SimulationCore/World/CaveWorldGenerator.swift` and exits non-zero on any mismatch.

## What this goal does NOT do

- No change to `Sources/SimulationCore/World/CaveWorldGenerator.swift` on main or in this worktree (`git diff main...HEAD -- Sources/SimulationCore/World/CaveWorldGenerator.swift` empty at merge).
- No change to any game source or `Tests/` file (`git diff main...HEAD -- Sources/` empty at merge; `git diff main...HEAD -- Tests/` empty at merge).
- No gameplay or simulation change (only anchors are recorded; `CaveWorldGenerator.swift` behavior is untouched).
- No version bump (this goal is docs-only, no visual/gameplay effect; `MARKETING_VERSION` unchanged by this goal, matching the `fix-levitation-edit-failures` precedent).
- No loop-machinery or implementer-agent edits (`autoloop.sh`, `goalq.py`, `toolreview.py` untouched).
- No no-op `edit` calls.
- The parent `cave-side-areas` pass owns any actual `CaveWorldGenerator.swift` edits; this runbook only records the verbatim anchors from the current main baseline so those parent pass edits apply cleanly.

## What the parent `cave-side-areas` pass must still do

Re-run its edit operations on `CaveWorldGenerator.swift` using these verbatim anchors (not stale line numbers or text from prior commits). Re-read `/Users/nora/Noirpx-worktrees/integration-main/Sources/SimulationCore/World/CaveWorldGenerator.swift` fresh before every edit and copy `oldString` exactly. Before each edit, search the fresh read for `newString`; if `newString` is already present, skip the edit rather than re-applying it (AGENTS.md conventions rule #3). After a failed edit, re-read before retrying (rule #5). No `oldString == newString` no-op edits.
