---
id: spell-modifier-core-effects
title: Spell modifier foundation and stat modifiers
status: inprogress
priority: 10
track: noita
depends: []
blocked-by: []
areas: [spell-system]
group: spell-modifiers
---

## Why

`WandController.applyModifier` has stubs for every modifier, so wands with
modifiers behave like plain wands. The stat modifiers (`speed_up`,
`heavy_shot`, `damage_plus`) plus the already-working `double_cast` are the
first slice of modifier gameplay: pure blueprint mutations, no payloads and no
spread RNG, with immediate player-visible payoff (faster/slower projectiles,
damage scaling, flat damage).

This goal also lands the shared foundation the other modifier goals build on:
the `ProjectileBlueprint`/`ProjectileEntity` fields and the
`damageBonus` plumbing through spawn → entity → creature damage pass.

## Scope

Foundation (additive, all defaults preserve current behavior):
- Add `damageBonus: Int` (default 0) and `recoil: Int` (default 0) to
  `ProjectileBlueprint`.
- Add `damageBonus: Int` (default 0) to `ProjectileEntity`, copied in
  `Simulation.spawnProjectile`.
- `Simulation.advanceProjectiles` records `damageBonus` on each projectile path.
- `CaveRun` creature damage pass adds `damageBonus` to
  `species.projectileDamage` before applying hits (aggregate per creature +
  damage type).

Stat modifiers in `WandController.applyModifier`:
- `speed_up`: `speed = min(UInt16.max, speed * 2)`, `maxRange = max(1, maxRange - 2)`.
- `heavy_shot`: `damageBonus += 10`, `speed = max(1, speed * 3 / 4)`, `recoil += 8`.
- `damage_plus`: `damageBonus += 5`.
- Confirm `double_cast` still duplicates the carrier blueprint.
- Add recipes for `damage_plus` (and any missing stat modifier recipe) to
  `RecipeRegistry.standard` with `flags: [.isModifier]`, `cooldownTicks: 0`,
  `manaCost: 0`.

Out of scope: multicast/divide_by spread, trigger/timer/death payloads, wand UI,
character recoil application (field is carried only), recursive chaining.

## Acceptance

- [ ] `speed_up` doubles projectile speed and reduces lifetime observably in a
      simulation tick; test asserts the spawned entity's velocity/lifetime.
- [ ] `heavy_shot` raises damage and lowers speed observably; test asserts a
      creature takes `(projectileDamage + 10) * hits` and the entity is slower.
- [ ] `damage_plus` adds flat damage to the next projectile observably; test
      asserts creature damage `(projectileDamage + 5) * hits`.
- [ ] `double_cast` still spawns two carriers (regression test).
- [ ] Same seed + wand + inputs = bit-identical snapshots (deterministic replay
      test with stat modifiers).
- [ ] New modifier recipes resolve in `RecipeRegistry` and match after base
      recipes.
- [ ] `swift test --parallel -c release` passes.
- [ ] No presentation-layer mutation of simulation state.

## Result

Merged spell-modifier-core-effects into main. All goal scope implemented:
- `damageBonus: Int` (default 0) and `recoil: Int` (default 0) added to `ProjectileBlueprint`; `damageBonus: Int` added to `ProjectileEntity`, copied in `Simulation.spawnProjectile`.
- `Simulation.advanceProjectiles` records `entity.damageBonus` (not the base recipe's `damageBonus`) on each projectile path via `lastProjectilePaths`, in both the standard and digging branches.
- `CaveRun.advanceCreatures` computes damage as `(projectileDamage + damageBonus) * hits` per creature + damage type before applying hits, with damageBonus accumulated per projectile path.
- `WandController.applyModifier` implements `speed_up` (speed×2, maxRange−2 min 1), `heavy_shot` (+10 damageBonus, speed×3/4 min 1, +8 recoil), `damage_plus` (+5 damageBonus); `double_cast` still duplicates carrier blueprint.
- `RecipeRegistry.standard` adds modifier recipes `double_cast`, `speed_up`, `heavy_shot`, `damage_plus` with `flags: [.isModifier]`, `cooldownTicks: 0`, `manaCost: 0`.
- 20 ModifierSpellTests pass; full suite passes with only 2 pre-existing CrawlerTests failures (also fail on main, unrelated).

Unverified dimensions:
- Criterion 1: test asserts blueprint speed/maxRange plus spawned `ProjectileEntity` velocity/lifetime (new `testSpeedUpSpawnedEntityVelocityAndLifetime` now directly asserts velocity and lifetimeTicks).
- Criteria 2/3: formula verified end-to-end via `testHeavyShotEndToEndSpawnAdvanceDamage`, `testDamagePlusEndToEndSpawnAdvanceDamage`, `testUnmodifiedProjectileDamageEndToEndSpawnAdvance`; only single-hit + small bonus tested for exact damage.
- Criterion 5: determinism replay test is movement-only; no live wand casting with stat modifiers during replay.
- Criterion 8: no direct test asserts presentation-layer non-mutation; verified by code organization/convention.
