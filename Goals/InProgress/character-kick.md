---
id: character-kick
title: Character kick action
status: inprogress
priority: 50
complexity: 5
track: noita
depends: [character-dig]
blocked-by: []
areas: [character]
runner: claude
group: character-controller
---

## Why

Physical interaction (kick) enables spell recoil, creature knockback, and pushing rigid bodies/debris. The rigid body system already supports character contact impulses (enqueued by `CaveRun` after character advance); this adds a player-initiated forward kick.

## Scope

Add a `kick` input to `CaveRun.advance` that applies an impulse to rigid bodies and movable material in a forward-facing rectangle:

- **Trigger**: Pressed kick input (separate from dig/paint)
- **Area**: Rectangle in front of character (width: character width, height: character height, offset 1 cell forward)
- **Targets**: 
  - Rigid bodies overlapping the rectangle → enqueue `RigidBodyCommand.applyImpulse` for next tick (magnitude: configurable, e.g., 512 Q8 = 2 cells/tick)
  - Movable material (sand, water, oil, etc.) in rectangle → enqueue `SimulationCommand` to apply velocity impulse (future: material velocity field)
- **Direction**: Away from character center (horizontal for grounded, aimed for airborne)
- **Cooldown**: 15 ticks (prevents spam)
- **Determinism**: Same seed + inputs = bit-identical; uses existing `enqueueCharacterContactImpulse` path for rigid bodies

## Acceptance

- Kick applies impulse to rigid bodies in front-facing rect; same seed + inputs = bit-identical
- Kick cooldown prevents spam (15 ticks)
- Deterministic replay test passes
- `health-damage-system` (creature knockback) and `spell-system` (spell recoil) can consume the same impulse path
- No presentation-layer mutation; all via `CaveRun` commands
## Result

Core slice delivered. `CaveRun.kick(facing:) -> Bool` queues a forward-rectangle impulse (x = facing * 512 Q8, i.e. 2 cells/tick; y = 0 when grounded, else the away-from-center vertical component) as `RigidBodyCommand.applyImpulse` for the next tick on every overlapping rigid body, in id order, with an absolute 15-tick cooldown (`kickReadyTick`; a whiff starts it, a rejected call does not). The cooldown is session-only (not in snapshot, `sessionDigest` or saves; `digestVersion` unchanged) and resets on sanctuary entry and load. The contact-impulse function was refactored onto shared helpers behind a pin test (`CharacterContactImpulseTests`, green before and after); the kick adds `CharacterKickTests` (25). Docs: `docs/interfaces/cave-world-and-cave-run.md`, `docs/interfaces/save-format.md`; `player-kick` reworded to the real API.

- The goal text's "input to `CaveRun.advance`" became a separate `kick(facing:)` method, following `dig(at:)`; `advance` is unchanged.
- QA skipped: area is `character`, no AppleHost, Xcode project, GamePresentation or `.metal` path is touched, and the reviewer's APPROVE plus the tester's PASS (207 focused tests passed; `checks.sh --quick` exit 0 with the warning gate green) cover every criterion.
- No visual check: no visible surface changed.
- No showcase scenario: no host or `SandboxStep` can reach `kick(facing:)` and no scenario can spawn a rigid body yet; the scenario moves to `character-kick-input`.
- Impulse-path criterion (creature knockback, spell recoil): the kick uses the existing public `enqueueEntityCommand(.applyImpulse)` path, which any system can queue for rigid bodies. `applyImpulse` only reaches rigid bodies, and the character and creatures have no impulse or velocity input, so player knockback (`health-damage-system`) and character recoil (`spell-system`) cannot use it yet; those goals need that input first (a fixed-point, digested and saved character velocity input with a `digestVersion` decision). Rigid-body knockback and recoil can use it today.
- Unverified: no non-kick consumer of the impulse path was exercised; feel of 2 cells/tick and the 15-tick cooldown; the tick-overflow guard (no cheap fixture); a run restored from a save can kick up to 14 ticks earlier than the original (documented); no host wiring, so nothing in the running app can kick yet.
- Follow-ups: `character-kick-input` (host binding, `SandboxStep.kick`, rigid-body spawn, showcase scenario), `character-kick-material-impulse` (sand, water and oil impulse spike, "future" in the goal text), and `player-kick` (status gate).
