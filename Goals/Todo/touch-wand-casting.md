---
id: touch-wand-casting
title: Touch controls for wand casting (iOS platform parity)
status: todo
priority: 35
complexity: 3
track: platform
depends: [input-snapshot-contract, replay-recorder]
blocked-by: [touch-sibling-goals-reconcile]
areas: [input-adapters-ios, app-host, ui]
group: touch-wand-casting
runner: claude
---

## Owner decision (2026-12-23)

Nora: firing on iPhone is a button. Touching the game world does not fire, and
holding a finger still does not fire.

Assumed until she says otherwise: the fire button is held to fire, the existing
movement buttons stay, a world touch sets the aim, and a paint switch turns
world touch back into placing material. No virtual stick.

This overrides conflicting text below until touch-sibling-goals-reconcile
rewrites it.

## Why

PLAN.md's open decisions explicitly note "iOS currently lacks wand casting in Cave Run" — platform parity is a stated architectural goal (macOS + iOS from the start). Touch adapter goals exist but none deliver casting with the left-half/right-half split scheme.

## Scope

Parent goal for three sub-goals that deliver iOS touch wand casting parity:

1. `touch-virtual-stick` — left-half virtual stick → move/jump
2. `touch-aim-drag` — right-half drag → castAim (continuous aim)
3. `touch-cast-button` — dedicated cast button (hold to cast) + paint mode toggle + left/right-handed layout mirror

Maps into `InputSnapshot` cast fields (`castHeld`, `castAim`) so the core simulation path is unchanged. Out of scope: full remapping UI (binding-store beyond layout toggle), gamepad.

## Acceptance

- All three sub-goals merged to `main`
- iOS Simulator: left-half stick moves/jumps, right-half drag aims, cast button hold-to-cast spawns projectile toward aim
- No change to deterministic core: CaveRunTests replay unchanged
- Layout mirror toggle works (right-handed default, left-handed mirror)
- A host test shows that HUD hit regions, the cast button included, receive touches before world input.
- Cast cooldown, mana cost and recharge behave on iOS as on macOS.

## Evidence Required

Unit tests on each adapter + recorded iOS-simulator run (or replay file via replay-recorder) referenced in each sub-goal's Result.
