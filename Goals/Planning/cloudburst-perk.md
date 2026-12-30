---
id: cloudburst-perk
title: A perk that drenches the witch in water when she is hurt
status: planning
priority: 55
complexity: 5
track: noita
depends: [player-harm-step, streamed-perks-core]
blocked-by: []
areas: [sim-rules, character, persistence-core, hud, sandbox-scenarios]
---

## Why

Most perks change a number or switch a harm off. Few make the world react to
her. A burst of water puts her out, and can also quench fire around her or
leave her wet on ice, so it has uses and risks. PLAN.md pillars 1 (living
world) and 5 (survival kit).

## Scope

- A new perk, Cloudburst, appended as the last `PerkType` case and offered like
  other perks in both runs.
- When a bite, creature shot, blast, fire or burning takes health from her and
  she survives, water appears in empty cells in a small fixed area above and
  around her, in a fixed order with no randomness.
- It then waits 600 ticks before it can happen again. The wait is saved state
  and in the digest.
- Water then follows the ordinary rules (puts burning out, makes her wet).
- Bump `rulesVersion`.
- Out of scope: other perks, other liquids, stacking, sounds, perk art.

## Acceptance

- [ ] A test: each listed harm places water around her and only into empty cells.
- [ ] A test: a burning witch with the perk stops burning; without it she does
      not from this cause.
- [ ] Tests: blocked harm (an immunity), poison, falls and the killing blow
      place nothing, and nothing happens again until the wait ends.
- [ ] A test: the perk is offered and takes effect in both runs.
- [ ] A save round trip during the wait continues with an equal digest.
- [ ] The perk offer picture in `UICatalog` covers its name and description.
- [ ] A showcase scenario `cloudburst-douses-fire` shows her hurt, drenched and
      no longer burning, with a test that it happens within the time box.

## Result
