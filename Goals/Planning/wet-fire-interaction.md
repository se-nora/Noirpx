---
id: wet-fire-interaction
title: One rule for a wet creature or player touching fire
status: planning
priority: 34
complexity: 4
track: noita
depends: [player-status-effects]
blocked-by: [nora-decision-wet-fire-rule]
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

## Blocked

The project owner chooses what a wet body does when it touches fire:
1. Keep today's rule: burning starts and wet stays; the HUD may show both.
2. Wet resists catching fire: no burning starts while wet; wet stays until it
   runs out.
3. Fire removes wet: the body loses wet and does not start burning on that tick
   (the original expectation of `player-status-effects`); a second contact
   burns it.
4. Fire removes wet and the body starts burning on the same tick.

Nothing is lost by waiting: today's behaviour (option 1) is shipped,
deterministic and tested.
