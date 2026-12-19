---
id: character-dig
title: Character dig action
status: inprogress
priority: 50
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [character]
runner: claude
group: character-controller
---

## Why

Player agency requires the ability to remove cells to carve paths, escape pits, and reach gold. The digging spell (`dig_bolt`) exists but requires a crafted wand; a baseline dig action gives immediate agency in every run. This unblocks `health-damage-system` (creature knockback uses same impulse path) and `spell-system` (spell recoil).

## Scope

Add a `dig` input to `CaveRun.advance` that removes the target cell at the cursor position:

- **Cursor**: Character center + aim direction (macOS: mouse; iOS: right stick / touch drag), clamped to `CaveRun.flaskReach` (Chebyshev distance ≤ 3)
- **Action**: Enqueues `SimulationCommand(tick: nextTick, position: target, material: .empty)` if target is not indestructible and not inside character body
- **Blocking**: Cannot dig `.sanctuaryWall` (indestructible), cannot dig inside character body, cannot dig out of bounds
- **Determinism**: Same seed + inputs = bit-identical trajectory; dig command goes through normal command queue with `isSpellCommand = false`

## Acceptance

- Dig removes target cell (cursor within flask reach, not in character body) via simulation command
- Digging sanctuary wall, out of bounds, or inside character body is silently rejected
- Deterministic replay test passes: identical seed + dig inputs = identical world state
- No presentation-layer mutation; all via `CaveRun` commands
- `health-damage-system` and `spell-system` can consume the same command path for recoil/knockback