---
id: payload-depth-progression
title: Can a wand or perk raise the payload chain depth?
status: planning
priority: 36
complexity: 4
epic: spells-and-wands
depends: [spell-modifier-nested-payloads]
blocked-by: []
areas: [spell-system]
runner: claude
refinement-costs: 2.83
refinement-costs-architect: 1.17
refinement-costs-manager: 1.66
---

## Why

`ProjectileBlueprint.maxPayloadDepth` is a named constant (2): a chain stops
after two hops, for every wand. Raising it per wand, per perk or per sanctuary
upgrade is a progression decision for the project owner.

## Owner decision needed

Close this goal and keep two hops (recommended), or unlock a third hop through a
wand part or a perk, which also needs bigger wands?

A chain of depth d takes at least 2d + 1 wand slots: trigger modifier and
carrier, one payload per hop, and a payload modifier between payloads. Depth 2
takes 5 slots, depth 3 takes 7. No wand the game hands out has more than 6 (the
starting wand has 3 to 6, the second Cave Run wand 5, shop wands 3 to 5,
assembled wands 3 to 5), and nothing raises a wand's capacity after it is built.
The hard limit is 8. An unlock alone would therefore do nothing in play today.

## Scope

Per option:
- Keep 2: close the goal, no work.
- Wand part flag: the best fit if wands with 7 or more slots ever exist. It
  touches the part flags, the hop loop in `WandController.resolvePayloadChain`
  and the start depth passed to `Simulation.spawnProjectile`.
  `Wand.flags` is not saved, so it needs `wand-part-flag-drops` first.
- Wand stat: as above, plus `WandStatDeltas`, the composer, the save format and
  the assembly panel.
- Perk or sanctuary upgrade: a new perk, its effect and text, Cave Run only, and
  a `SaveCodec.rulesVersion` bump. A dead pick without a 7-slot wand. It also
  overlaps `streamed-sanctuary-perks`.

No part of this is worth building before the choice. Whichever option is built,
`Simulation` keeps the guard `payloadDepth > 0`, the chain stays session-only,
and the carrier's mana and cooldown still pay for the whole chain at its fire.

## Acceptance

Filled in once the owner chooses.
