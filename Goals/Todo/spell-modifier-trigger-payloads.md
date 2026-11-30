---
id: spell-modifier-trigger-payloads
title: Trigger/Timer/Death payload spells
status: planning
priority: 25
track: noita
depends: [spell-modifier-multicast]
blocked-by: []
areas: [spells, sim-rules]
group: spell-modifiers
---

## Why

Trigger spells (cast payload on impact/expiry), Timer spells (cast payload after N ticks), and Death spells (cast payload on projectile death) are the heart of Noita wand editing: Damage Plus → Trigger → Spark Bolt. Without them, modifiers only mutate stats; with them, spells spawn spells, creating emergent combos.

## Scope

- Add `payloadBlueprintId: String?` to `ProjectileBlueprint` (default nil).
- Add flags `.isTrigger`, `.isTimer`, `.isDeath` to `ProjectileBlueprint.Flags`.
- Add `timerTicks: UInt16` to `ProjectileBlueprint` for Timer spells (default 0).
- `ProjectileEntity` carries `payloadBlueprintId: String?`, `payloadTimer: UInt16`, and `payloadSpawned: Bool`.
- `Simulation.spawnProjectile` copies payload fields from blueprint to entity.
- `Simulation.advanceProjectiles`:
  - Trigger: on impact (footprint placed / creature hit / wall), spawn payload projectile at impact cell toward impact direction.
  - Timer: each tick, decrement `payloadTimer`; at 0, spawn payload at current position.
  - Death: on projectile removal (wall/expiry/impact), spawn payload at last position.
- Payload spawn respects max recursion depth (e.g., 4) to prevent infinite loops; recursion depth tracked via entity field.
- Payload inherits aim direction from parent projectile (use velocity direction or aim offset).
- Add `trigger`, `timer`, `death` recipes to `RecipeRegistry.standard` with `flags: [.isModifier, .isTrigger]` (or appropriate trigger flags), `cooldownTicks: 0`, `manaCost: 0`.
- `WandController.applyModifier` for trigger/timer/death: sets `payloadBlueprintId` and `timerTicks` on carrier blueprints (read from modifier blueprint).
- Unit tests: trigger fires payload on impact, timer fires after N ticks, death fires on expiry, recursion depth cap, determinism (same seed = same payload behavior).

Out of scope: DrawMany/DivideBy (separate sub-goal), wand UI, true multicast beyond existing N=3.

## Acceptance

- [ ] `trigger` spell: spawns payload at impact cell on footprint placement / creature hit / wall; test asserts payload entity spawned.
- [ ] `timer` spell: spawns payload after `timerTicks`; test asserts payload appears at correct tick.
- [ ] `death` spell: spawns payload when projectile removed (wall/expiry); test asserts payload on death.
- [ ] Recursion depth capped (e.g., trigger carrying trigger stops at depth 4); test asserts no infinite loop.
- [ ] Same seed + wand + inputs = bit-identical payload resolution (deterministic replay test).
- [ ] New trigger/timer/death recipes resolve in `RecipeRegistry`.
- [ ] `swift test --parallel -c release` passes.
- [ ] No presentation-layer mutation of simulation state.