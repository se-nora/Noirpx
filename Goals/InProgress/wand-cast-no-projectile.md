---
id: wand-cast-no-projectile
title: Wand cast plays its sound but no projectile appears
status: inprogress
priority: 2
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [spells, sim-rules]
---

## Why

In the macOS app, casting with the wand plays the spell-cast sound but
nothing visible is cast: no projectile travels toward the aim point and no
impact happens. The cast sound is emitted from inside
`Simulation.spawnProjectile`, so a projectile entity is created; it is
either removed before it can move, never reaches the snapshot, or never
reaches the renderer. Casting is the primary attack, so the game is not
playable without it.

## Scope

- Reproduce headlessly with the worker's cast path (`WandController`
  start/tick, `CaveRun.castSpell(blueprint:origin:toward:)`, `CaveRun.advance`)
  on a seeded run with its seed-derived starting wand, and find where the
  projectile is lost: projectile advance/impact, snapshot publication, or
  `ProjectilePass` rendering.
- Fix it at that layer.
- Non-goals: new spells, wand balance, HUD display of the wand
  (`hud-active-wand-spell`).

## Acceptance

- [ ] A regression test casts from the starting wand of several seeds through
      the worker's cast path and asserts the projectile exists in the
      published snapshot for multiple ticks and moves toward the aim
- [ ] In the macOS Release app, casting shows a projectile and its impact
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds and the app launches
