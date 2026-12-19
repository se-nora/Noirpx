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

## Result

Added `CaveRun.dig(at:) -> Bool`, a player action beside `collectFluid`/`pourFluid`/`paintFromPalette`. It enqueues a plain (non-spell) `SimulationCommand` writing `.empty` at `currentTick + 1` when the run is playing and not complete, the target is inside the coordinate bounds and flask reach (Chebyshev <= 3 of the character's camera center), outside the character body, non-empty and not indestructible (sanctuary wall); otherwise it returns `false` and changes nothing. It touches no flask, palette, gold or audio and adds no state, so digests and saves are unchanged. Both `advance` overloads are unchanged: the goal's draft wording (a `dig` input on `advance`) became a separate method, because every other player action is one and `advance` has no aim parameter. Interface documented in `docs/interfaces/cave-world-and-cave-run.md`; `INTERFACES.md` is only an index, so it needed no line. `health-damage-system` and `spell-system` consume the same `SimulationCommand` path, not this method.

Evidence: 13 `CharacterDigTests` (reach boundary 3/4, body, sanctuary, out of bounds on both axes, extreme `Int` coordinates without trapping, empty cell, completion latch, no flask/palette/gold/audio change, deterministic replay against two negative controls); `NOIRPX_WARNING_GATE=1 scripts/checks.sh <wt> --quick` exit 0 (3719 xctest, 65 swift-testing passed). Code review APPROVE (opus), re-reviewed after a comment-only edit.

QA skipped: area `character`, no UI/host/Metal/AppleHost paths touched, and the reviewer's APPROVE plus the tester's PASS cover every acceptance criterion with commands.
No visual check: no host or rendering path changed. No showcase scenario: no `SandboxStep` can reach `dig` and adding one is out of scope; `character-dig-input` adds it with the host wiring (same precedent as `character-paint-inventory`).

Unverified: feel and ergonomics of aiming (no host calls `dig` yet), touch ergonomics, device performance, and the tick-overflow guard (not reachable in a test). A `true` return means enqueued, not removed: the per-tick command budget (148) can drop it.

Follow-up: `Goals/Planning/character-dig-input.md` (macOS and iOS aim wiring, `SandboxStep.dig` plus showcase scenario, decision whether dug gold credits gold).

Small hardening follow-up: `Goals/Planning/fluid-actions-reach-bounds-order.md` (check bounds before reach in `collectFluid`/`pourFluid`, as `dig` does).
