---
id: wet-fire-interaction
title: One rule for a wet creature or player touching fire
status: planning
priority: 34
complexity: 4
track: noita
depends: [player-status-effects]
blocked-by: []
areas: [sim-rules, entities]
runner: claude
---

## Why

Today a wet creature or player that touches fire starts burning and stays wet
(`Creature.applyDamage`; the player uses the same `StatusSlots` rule), so the HUD
can show Burning and Wet together. `player-status-effects` first expected
"a wet player touching fire loses wet and does not start burning on that tick",
but no creature rule does that, and changing it changes how every creature
behaves. The project owner has to choose the rule; it is then decided once in
`StatusSlots` and shared by creatures and the player.

## Scope

Written without a default: the Blocked section lists the options and the file is
refined for the chosen one. Whichever is chosen:
- The rule lives in `StatusSlots` (one function for creatures and player), not in
  `Creature.applyDamage` and `CaveRun` separately.
- Creature and player tests move together; goldens and scenario fingerprints
  that change are re-recorded and listed.
- Update PLAN.md and `docs/interfaces/cave-world-and-cave-run.md` where they
  describe wet and burning.
- Showcase: a scenario showing a wet body touching fire; the MP4 path is part of
  the QA evidence.

## Acceptance

Filled in once the owner chooses. It will contain at least: a creature test and a
player test with the same status sequence giving the same statuses every tick
(test named for intent), a replay determinism test, and the showcase test.

## Decision (project owner)

Wet resists fire, fire dries wet, wet extinguishes fire:
- While wet, touching fire starts no burning. Fire contact drains the wet
  duration faster than normal: about 5 seconds of continuous fire contact dries
  a fully wet body (slow drying; owner's choice). Pinned by a test in ticks.
- When wet has run out, the next fire contact starts burning.
- Gaining wet while burning extinguishes the burning immediately.
- Burning and Wet are therefore never active together; the HUD cannot show both.

Open for refinement (assumed, not asked): whether the extinguish also applies on
the tick wet is gained by entering water.
Acceptance still to be written from this rule.
