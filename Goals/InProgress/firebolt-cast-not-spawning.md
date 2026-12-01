---
id: firebolt-cast-not-spawning
title: Firebolt cast starts but projectile never spawns
status: inprogress
priority: 15
track: noita
depends: []
blocked-by: []
areas: [spells, input, sim-rules]
---

## Why

Right-click hold should cast firebolt: audio plays, cooldown starts, and a visible projectile spawns at the character center traveling toward the aim point. Currently the cast sequence never advances past idle — `castState=idle`, `pending casts=0` every tick — so no projectile appears. This breaks the primary attack spell and blocks spell progression testing.

## Meta / Observed behavior

- **Only in the actual game build, not in headless comparison videos**: in the autoloop's before/after capture videos the spell spawns and the firebolt is visible. In the interactive macOS app the spell sound plays and the spell is selected (wand shows firebolt), but no firebolt projectile appears on screen.
- Symptom in-game: right-click hold → fireball sound plays, cooldown starts, spell selected, but `castState` stays `idle` / no projectile entity is created.
- This suggests the bug is in the host-layer input path (mouse → `heldInput` → worker) rather than in the pure simulation: the headless capture harness feeds input differently and works, while real mouse input in `AppleHost` does not reach `WandController` the same way.

## Scope

Investigate and fix the cast pipeline from right-click input through `WandController` to projectile spawn. The bug is in one of:
- `AppleHost/GameModel.swift` — `setCastHeld`, `startCasting`, payload construction, `heldInput` flow to worker
- `AppleHost/SimulationWorker.swift` — `advanceRun`: how `heldInput` reaches `WandController.tick()`
- `Sources/SimulationCore/Spells/WandController.swift` — `tryStartCast`, `tick`, state machine (`castHeld`, `isCasting`, `shouldAttemptCast`, `shouldStopCast`)
- `Sources/GamePresentation/HeldInput.swift` — `shouldAttemptCast`, `shouldStopCast` logic

Do not modify spell definitions, projectile physics, or rendering. Only the cast initiation/spawn path.

## Acceptance

- Right-click + hold → firebolt projectile spawns at character center, travels toward `castAim`
- Fireball sound plays (already works)
- Cooldown applies (30 ticks for firebolt per `RecipeRegistry`)
- Multiple casts work (hold → sequence fires all slots)
- Release build launches, right-click hold shows projectile visually and in logs: `castState=casting`, `pending casts=1`, `castAim=...` → spawn log from `run.castSpell()`
- `goalq validate` exits 0 (this goal file is well-formed)