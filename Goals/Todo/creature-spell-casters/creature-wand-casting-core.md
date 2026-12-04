---
id: creature-wand-casting-core
title: Creature wand casting core (SimulationCore)
status: todo
priority: 33
complexity: 6
track: noita
depends: [creature-pathfinding-unblock, projectile-creature-interaction, health-damage-system]
blocked-by: []
areas: [entities, spells]
group: creature-spell-casters
---

## Why

Hostile casters need the same Wand/mana/cooldown pipeline the player uses. The WandController already exists; this goal attaches it to a new "caster" species in SimulationCore so casters can cast deterministically from the fixed tick loop.

## Scope

### In this slice

1. **CreatureSpecies catalog additions** — new `caster` kind with `attackMode = .caster` and wand config fields (capacity, castDelay, recharge, manaMax, manaRegen, spread, slot loadout).
2. **Creature struct additions** — per-instance `wandController: WandController?`, initialized from species wand config at spawn.
3. **Caster attack mode** — new `AttackMode.caster` in Creature.Kind extension; keeps distance from player, uses ray-cast LOS check; calls `wandController.tryStartCast()` when player in LOS and wand idle.
4. **WandController integration in Creature.advance()** — each tick, if `wandController != nil`, call `wandController.tick()`; convert returned `PendingCast[]` to `ProjectileSpawn[]` (origin = creature center, target = player center, ownerId = creature.id) and return in `TickResult.projectileSpawns`.
5. **Deterministic fixture** — new test fixture `CasterFixture` with one hexmage caster and player at fixed positions; asserts identical `sessionDigest` after 300 ticks across two runs.

### Out of scope

- CaveRun integration (spawning projectiles, damage routing) — `creature-wand-casting-integration`.
- Player damage from enemy projectiles — `projectile-creature-interaction` handles this.
- Creature death/split, pathfinding movement — depends on `creature-pathfinding-unblock` for navigation; caster uses simple LOS + keep-distance for this slice.

## Acceptance

- Caster species "hexmage" appears in `CreatureSpecies` catalog with 4-slot firebolt wand (manaMax=100, manaRegen=1, castDelay=0, recharge=0, spread=0).
- In `CasterFixture`, caster fires first projectile within 60 ticks of gaining LOS.
- `sessionDigest` is bit-identical across two runs of the same seed for 300 ticks.
- Over 300 ticks, total casts ≤ 40 (mana + cooldown bound).
- No new wall-clock or global RNG reads in the cast path; only WandController's per-wand `SplitMix64`.

## Evidence Required

- `swift test --filter CasterTests` passes (replay equality + cast count bound).
- `grep -r "wallTime\|Date\|\.randomState" Sources/SimulationCore/Session/Creature.swift` returns only allowed hits.
