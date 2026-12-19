---
id: payload-depth-progression
title: Can a wand or perk raise the payload chain depth?
status: planning
priority: 36
complexity: 4
track: noita
depends: [spell-modifier-nested-payloads]
blocked-by: []
areas: [spell-system]
runner: claude
---

## Why

`ProjectileBlueprint.maxPayloadDepth` is a named constant (2): a chain stops
after two hops, for every wand. Raising it per wand, per perk or per sanctuary
upgrade is a progression decision for the project owner. The constant makes it
cheap later, but nothing should be built before the owner chooses.

## Scope

Written without a default: the options are listed here and the file is refined
for the chosen one:
- Keep the cap at 2 for everything (no work).
- A wand stat (a wand part or a modifier raises the cap).
- A perk or sanctuary upgrade raises the cap.

Whichever is chosen, `Simulation` keeps the guard `payloadDepth > 0`, the chain
stays session-only, and the carrier's mana and cooldown still pay for the whole
chain at its fire.

## Acceptance

Filled in once the owner chooses.
