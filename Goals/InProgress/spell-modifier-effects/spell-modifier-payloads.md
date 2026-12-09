---
id: spell-modifier-payloads
title: Trigger, timer, and death payload modifiers
status: inprogress
priority: 10
complexity: 7
track: noita
depends: [spell-modifier-core-effects]
blocked-by: []
areas: [spell-system]
runner: claude
group: spell-modifier-effects
---

## Why

Trigger, timer, and death are the deepest Noita modifiers: the carrier fires a
payload spell on impact, after N ticks, or on death. They need a payload
contract on the blueprint/entity and spawn logic in the projectile lifecycle.
This goal adds that mechanism plus single-level wand wiring.

## Scope

Payload contract:
- Add `PayloadTrigger` enum (`onImpact`, `afterTicks(UInt16)`, `onDeath`) and
  `payloadTrigger: PayloadTrigger?` + `payloadBlueprintId: String?` to
  `ProjectileBlueprint` (default nil).
- Carry `payloadTrigger`, `payloadBlueprintId`, and a `payloadFired: Bool` guard
  on `ProjectileEntity` (session-only, not snapshotted), copied in
  `Simulation.spawnProjectile`.

Modifier effects in `WandController.applyModifier`:
- `trigger` sets `payloadTrigger = .onImpact`.
- `timer` sets `payloadTrigger = .afterTicks(60)` (fixed 1s first slice).
- `death` sets `payloadTrigger = .onDeath`.

Wand wiring (single-level lookahead):
- When a carrier fires with a payload trigger queued, scan forward from the next
  slot for the next non-modifier spell and attach its `blueprint.id` as
  `payloadBlueprintId`.
- Skip the consumed payload slot when advancing slots; clear the consumed-slot
  marker on sequence end and `cancelCast`.
- No payload found → carrier fires without a payload.

Simulation lifecycle:
- In `Simulation.advanceProjectiles`, fire the payload once (`payloadFired`
  guard) at the impact cell (`onImpact`), when `age >= n` (`afterTicks`), or on
  expiry (`onDeath`). Payload direction = carrier velocity direction.
- Collect payload spawns in a local array and append after the projectile loop
  to avoid mutating `projectiles` during iteration.

Add `trigger`, `timer`, `death` recipes to `RecipeRegistry.standard` with
`flags: [.isModifier]`.

Out of scope: recursive/nested payloads (belongs to
`spell-modifier-chaining`), multicast/divide_by, wand UI.

## Acceptance

- [ ] `trigger` fires the next spell on carrier impact; test asserts the
      payload entity spawns at the impact cell with the expected blueprint id.
- [ ] `timer` fires the payload after N ticks; test asserts spawn at the
      expected tick and position.
- [ ] `death` fires the payload when the carrier expires; test asserts spawn at
      the expiry cell.
- [ ] Payload slot is skipped (not double-cast) and cleared on
      `cancelCast`/sequence end.
- [ ] Payload fires exactly once per carrier (`payloadFired` guard).
- [ ] Same seed + wand + inputs = bit-identical (deterministic replay test).
- [ ] `trigger`/`timer`/`death` recipes resolve in `RecipeRegistry` and match
      after base recipes.
- [ ] `swift test --parallel -c release` passes.
- [ ] No presentation-layer mutation of simulation state.
