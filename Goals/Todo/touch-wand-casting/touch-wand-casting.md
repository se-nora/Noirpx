---
id: touch-wand-casting
title: Prove iOS wand casting end to end (platform parity)
status: todo
priority: 35
complexity: 2
track: platform
depends: [touch-sibling-goals-reconcile, touch-cast-button, touch-adapter-host-wiring, ios-simulator-touch-route, input-snapshot-contract, replay-recorder]
blocked-by: []
areas: [tooling, docs]
group: touch-wand-casting
runner: claude
---

## Owner decision (2026-12-23)

Nora: firing on iPhone is a button. Touching the game world does not fire, and
holding a finger still does not fire.

Assumed until she says otherwise: the fire button is held to fire, the existing
movement buttons stay, a world touch sets the aim, and a paint switch turns
world touch back into placing material. No virtual stick.

## Why

PLAN.md's open decisions note that iOS lacks wand casting in Cave Run, and
macOS plus iOS from the start is a stated goal. The three sub-goals build the
controls; this parent shows that they work together in the Simulator and
corrects the documents.

## Scope

- Drive the Simulator with the ios-simulator-touch-route command: aim by a world
  touch, lift, hold FIRE; a long world touch. If that goal ends with a finding
  that no route works here, record those rows as unverified with that reason.
- Correct the statements in README.md and PLAN.md that iOS lacks wand casting.
  (Crafting stays listed as missing until touch-remaining-actions.)

Non-goals: new controls, a virtual stick, a left-handed layout.

## Acceptance

- The three sub-goals are merged.
- Simulator screenshots show a touch aim, then, after the lift, a held FIRE and
  a projectile travelling toward that aim.
- A long world touch fires nothing.
- A test shows that the same held-cast input gives the same cooldown, mana and
  recharge on the touch path as on the macOS path.
- Anything not observed is listed in the Result, including two-finger play.

## Result

Written at delivery.
