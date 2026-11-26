---
id: firebolt-cast-not-spawning
title: "Firebolt cast starts but projectile never spawns"
status: inprogress
priority: 10
areas: ["simulation", "spells", "input"]
created: 2026-11-27
updated: 2026-11-27
---

## Problem
Right-click cast is detected (audio plays, `tryStartCast` returns `.started`), but no projectile spawns. Logs show `castState=idle` and `pending casts=0` continuously — the cast sequence never advances to firing.

## Evidence from logs
```
wandState: activeSlot=0 capacity=3 spellCooldown=0 spellManaReserved=0 castState=idle
castHeld=false isCasting=false shouldAttempt=false
tick returned 0 pending casts, castAim=Optional(...)
```

## Root cause hypotheses
1. **`castHeld` not reaching worker**: `heldInput.setCastHeld(true)` called from main thread, but payload may not carry it correctly to worker tick
2. **`shouldAttemptCast` logic bug**: Returns false even when `castHeld=true` and `isCasting=false`
3. **Cast sequence immediately cancelled**: `shouldStopCast` triggers on same tick
4. **WandController.tick() not called** or state not persisted between ticks
5. **Payload timing**: `castAim` available but `castHeld` cleared by `consumeTransient()` before wand tick

## Acceptance criteria
- Right-click + hold → firebolt projectile spawns at character center, travels toward `castAim`
- Fireball sound plays (already works)
- Cooldown applies (30 ticks for firebolt)
- Multiple casts work (hold → sequence fires all slots)

## Files to investigate
- `Sources/SimulationCore/Spells/WandController.swift` — `tryStartCast`, `tick`, state machine
- `AppleHost/SimulationWorker.swift` — `advanceRun`: heldInput flow, wandController tick, spawn logic
- `AppleHost/GameModel.swift` — `setCastHeld`, `startCasting`, `stopCasting`, payload construction
- `Sources/GamePresentation/HeldInput.swift` — `shouldAttemptCast`, `shouldStopCast`

## Verification
- Launch Release build, right-click hold → projectile visible, sound plays
- Check logs: `castState=casting`, `pending casts=1`, `castAim=...` → spawn log from `run.castSpell()`