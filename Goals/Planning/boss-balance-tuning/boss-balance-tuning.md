---
id: boss-balance-tuning
title: Tune the Facet Regent fight
status: planning
priority: 32
complexity: 5
epic: creatures
depends: [boss-as-creature, boss-reward-always-kept]
blocked-by: []
areas: [entities, sim-rules]
runner: claude
group: boss-balance-tuning
refinement-costs: 6.78
refinement-costs-architect: 2.30
refinement-costs-manager: 3.97
refinement-costs-po: 0.51
---

## Why

The Facet Regent is only shown to be killable; its numbers are untuned, so the
fight at the end of level 8 can be over before it shows what it does (PLAN.md
pillar 3).

- A basic hit does 8 against 240 health, 30 hits. Starting wands fire about 1.5
  to 6 shots a second, so a fight with good aim lasts about 5 to 20 seconds
  (calculated from the code, not measured).
- Two centred 140-power explosions kill it today. After `creature-burn-rate` a
  radius-4 bomb costs it 24 HP, so ten are needed.
- A phase change restarts the attack pattern with a recovery, so steady hits
  can mean helpers never appear.

## Scope

Tune the ordinary `facetRegent` creature that `boss-as-creature` makes (its
health, toughness, attack timing and health phases as data), not the
`BossEncounter` code that goal deletes. The owner's rule holds: a boss is a
sturdier creature under the same rules, so blasts are answered by the kind's
health or toughness, never by a boss-only blast rule, and helpers by the phase
data (for example summoning first in a phase).

The delivery pass measures, for several starting wands, assembled wands and
both explosion recipes: time to kill with real wand timing and mana at full and
partial accuracy; damage taken standing still and with scripted dodging;
helpers met; the longest time stuns, knockouts or freezing keep the boss from
acting. These are local Mac figures.

Keeping the reward from being lost is `boss-reward-always-kept`.

Owner decision needed before this moves to Todo: how long the fight should last
for a typical starting wand, and how forgiving it should be.

- A: about 20 seconds, forgiving.
- B: about 45 seconds; a starting wand can win, but most attacks must be dodged
  (recommended; roughly 600 health as a first value).
- C: 90 seconds or more; the player is expected to bring a wand they built.

## Acceptance

- Tests: no two explosion recipes kill it from full health, for the weakest and
  the sturdiest individual.
- Tests: steady fire still meets a summon.
- The measured fight length for a typical starting wand meets the owner's
  choice; the figures are in `## Result`.
- The `boss-facet-regent` showcase and its fingerprint are updated.

## Result

Not started.
