# Goal runbook: fix-steam-liquid-edit-failures

Pre-read-verified edit-anchor runbook for the `steam-liquid-bugfix` parent goal's `Sources/SimulationCore/Materials/IceBehavior.swift` pass. Consumed by the implementer so its edit `oldString` values match the current file content on main and avoid `pass-tool :: edit :: N: ...` failures.

Status: committed deliverable of goal `fix-steam-liquid-edit-failures` (infra/tests-infra fix only, no gameplay effect).

## Target file

`Sources/SimulationCore/Materials/IceBehavior.swift` — target path relative to the repo root.

Reference (current main): `/Users/nora/Noirpx-worktrees/integration-main/Sources/SimulationCore/Materials/IceBehavior.swift` — verified 61 lines in this session, byte-identical to the `steam-liquid-bugfix` worktree copy.

## Self-check grep table (run against the current main file before any edit)

```sh
F=/Users/nora/Noirpx-worktrees/integration-main/Sources/SimulationCore/Materials/IceBehavior.swift
grep -c '' "$F"                                          # 61 (file ends with newline)
grep -n 'thermal: (CellPosition) -> ThermalCellState) -> MaterialAction {' "$F"   # line 17 only
grep -c '^ \{27\}thermal:' "$F"                          # 0 hits — no 27-space variant (this was the historical mismatch)
grep -n 'canDisplace' "$F"                               # line 3 only
grep -n 'material == .water || material == .oil' "$F"    # line 4 only
grep -n 'hasHeatSource' "$F"                             # lines 19, 27
grep -n 'canFreeze' "$F"                                 # lines 34, 35
grep -n 'super.resolve' "$F"                             # line 47 only
grep -n 'movement.moved.isEmpty' "$F"                    # line 51 only
```

Line numbers above are guidance only; verbatim strings are the anchors.

## Mandatory pre-read mandate

Before every `edit`, re-`read` the file immediately before editing and copy `oldString` exactly from the fresh read (whitespace, indentation, line endings). Line numbers above are guidance only; verbatim strings are the anchors. After a failed edit, re-read before retrying. Never call `edit` with `oldString == newString` (AGENTS.md: a no-op is forbidden). No `oldString`/`newString` block in this runbook may contain an ellipsis — every block is complete text, character-for-character.

## Verbatim anchor strings (copied verbatim from current main)

### Anchor 1 — canDisplace signature+body (lines 3-4) — SINGLE occurrence (unique)

```
    override func canDisplace(_ material: Material, dy: Int) -> Bool {
        material == .water || material == .oil
    }
```

### Anchor 2 — resolve parameter block (lines 12-17) — SINGLE occurrence (unique block)

Line 17's `thermal:` parameter carries exactly **26 leading spaces**; a stale `oldString` using 27 leading spaces will not match.

```
    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: Set<CellPosition>,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState) -> MaterialAction {
```

### Anchor 3 — heat-threshold line (line 24) — unique within the hasHeatSource block

```
            return thermal(t).heat > 50
```

### Anchor 4 — melt write line (line 28) — SINGLE occurrence (unique)

```
            action.writes.append((source, .water))
```

### Anchor 5 — freeze condition (lines 33-35) — NOT unique alone (`canFreeze` occurs at lines 34, 35); use this extended unique block

```
        let state = thermal(source)
        let canFreeze = state.heat == 0 && direction == 1 && ((source.x & 7) == 0)
        if canFreeze {
```

### Anchor 6 — super.resolve call (lines 47-50) — SINGLE occurrence (unique)

```
        let movement = super.resolve(source: source, current: .ice, destinations: destinations,
                                     direction: direction, maximumY: maximumY, canVisit: canVisit,
                                     material: material, moved: moved.union(action.moved),
                                     secondary: secondary, thermal: thermal)
```

## What this goal does NOT do

- No change to `Sources/SimulationCore/Materials/IceBehavior.swift` on main or in this worktree (`git diff main...HEAD -- Sources/` empty at merge).
- No change to any game source or `Tests/` file (`git diff main...HEAD -- Tests/` empty at merge).
- No gameplay or simulation change (only anchors are recorded; `IceBehavior.swift` behavior is untouched).
- No version bump (this goal is docs-only, no visual/gameplay effect; `MARKETING_VERSION` unchanged by this goal, matching the `fix-levitation-edit-failures` precedent).
- No loop-machinery or implementer-agent edits (`autoloop.sh`, `goalq.py`, `toolreview.py` untouched).
- No no-op `edit` calls.
- The parent `steam-liquid-bugfix` pass owns any actual IceBehavior.swift edits; this runbook only records the six verbatim anchors from the current main baseline so that parent pass edits apply cleanly.

## What the parent `steam-liquid-bugfix` pass must still do

Re-run its edit operations on IceBehavior.swift using these verbatim anchors (not stale line numbers or text from prior commits). Re-read `/Users/nora/Noirpx-worktrees/integration-main/Sources/SimulationCore/Materials/IceBehavior.swift` fresh before every edit and copy `oldString` exactly. The historical failure was the 26-space `thermal:` line on line 17 matched against a stale 27-space `oldString` — this runbook's Anchor 2 records the correct 26-space indent so the parent pass can apply cleanly.
