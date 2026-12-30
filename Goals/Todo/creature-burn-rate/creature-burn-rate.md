---
id: creature-burn-rate
title: One damage rule for everything alive
status: todo
priority: 38
complexity: 7
epic: creatures
depends: [creature-health-thousandths, shared-status-and-contact-rules, creatures-fall-instead-of-dying, spell-hit-damage]
blocked-by: []
areas: [sim-rules, entities, streaming, persistence-core, sandbox-scenarios]
group: creature-burn-rate
runner: claude
refinement-costs: 13.84
refinement-costs-architect: 3.40
refinement-costs-manager: 9.55
refinement-costs-po: 0.89
---

## Why

Project owner (2026-12-30): "the damage system should be consistent for
everything alive, creatures may have immunities too or modifiers that give them
resistances, creatures may not have unfair disadvantages".

This answers how fast a burning creature loses health: as fast as the witch.
The sub-goals give creatures and the witch one health unit, one status and
contact rule and the same falling. What is left is blasts, creature shots and
falling ice:

- A creature takes a blast's whole `power` (20 to 280) anywhere within 4 cells;
  the witch takes `min(45, 6 x radius)` and only with a body cell inside the
  radius.
- A creature firebolt hits the witch as a physical hit and never sets her
  burning, while fire shots set creatures burning.
- Falling ice hurts the witch and passes through creatures.

It serves PLAN.md's reactive terrain and hostile caves pillars.

## Scope

- One blast function for every body: `min(45, 6 x radius)` health, reaching a
  body with a cell inside the radius, then its resistances and armor. A blast's
  `power` still drives terrain, heat and impulse. This replaces, for health
  damage and reach, what `explosion-power-tuning` and `explosion-damage-reach`
  delivered.
- A creature's shot deals its shooter's `shotHitPoints`, with its damage type
  and status, to whoever it hits, creature or witch. Creature bites deal one
  amount to every victim. The player's shots keep the values of
  `spell-hit-damage`. The streamed witch gets the status once
  `streamed-run-player-statuses` lands; this goal does not wait for it.
- Falling ice hurts any living body it lands on.
- Code: `CreatureTick.swift`, `CaveRun.swift` and the shared harm module.
- Update `docs/interfaces/cave-world-and-cave-run.md`,
  `docs/interfaces/creatures.md` and PLAN.md.
- Showcase in `Sources/SandboxScenarios/Scenarios/` with its
  `SandboxCatalog.all` line: a spitling sets the witch burning, and one blast
  hits the witch and a worm standing alike.
- Non-goals: tuning any value, new resistances, species health, boss tuning
  (`boss-balance-tuning`), the separate boss system (`boss-as-creature`).

## Acceptance

- [ ] A test runs every harm source (statuses, material contact, blast, creature
      shot, bite, fall, falling ice) on each species and the witch in the same
      place: the amounts differ only by resistance profile, armor and the
      witch's perks.
- [ ] One blast costs the witch and an unarmored creature the same health; a
      body with no cell inside the radius loses nothing.
- [ ] A spitling's firebolt costs a creature and the witch the same, and sets
      both burning.
- [ ] Falling ice costs a creature what it costs the witch.
- [ ] Same-seed runs give equal digests on one and on several workers, and a
      save and load continues identically.
- [ ] The showcase shows both events within its time box, a test asserts them
      and the MP4 path is in the QA evidence.
- [ ] Moved pins and fingerprints are listed with the reason.
- [ ] `## Result` states what became easier or harder, without retuning it:
      bombs (radius 4) deal 24 instead of 140, so a 20-health worm takes 1, a
      60-health worm 3 and the 240-health boss 10; creature firebolts now set
      the witch burning, for up to about 15 health on top of the shot.

## Result

Written at delivery.
