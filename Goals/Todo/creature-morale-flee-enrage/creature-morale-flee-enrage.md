---
id: creature-morale-flee-enrage
title: Confirm fleeing and enraged creatures work together
status: todo
priority: 40
complexity: 3
epic: creatures
depends: [creature-factions-and-packs, creature-flee-when-hurt, creature-pack-enrage]
blocked-by: []
areas: [entities, creature-ai]
group: creature-morale-flee-enrage
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

Creatures fight the same way at full health, near death and after a pack mate
dies. The two sub-goals make weak creatures run and pack mates turn furious.
PLAN.md pillar 3 (Hostile caves).

## Scope

- `creature-flee-when-hurt` and `creature-pack-enrage` deliver and test their
  own rule. This goal covers what only exists with both: the order between
  them in one run, and one place in the docs that states it.
- The order: enraged beats hurt. A hurt creature that becomes enraged stops
  fleeing and fights; when the rage ends and it is still hurt, it flees.
- Fix what these checks show to be broken. No new rule, constant or saved field.
- Non-goals: other causes of morale changes, sounds, new species.

## Acceptance

- [ ] A test runs one pack through both rules: a hurt scuttler flees, its mate
      dies within 32 cells, it turns and chases with a doubled bite, and it
      flees again on the first tick its state updates after the rage ends.
- [ ] A Cave Run save taken while one creature flees and another is enraged
      resumes to the same per-tick `sessionDigest` as the uninterrupted run for
      600 ticks.
- [ ] Two runs with the same seed and inputs give the same per-tick digests with
      one worker and with several.
- [ ] `docs/interfaces/creatures.md` states the order of the two rules, and the
      relations decision in PLAN.md no longer calls morale deferred.
- [ ] `## Result` says no showcase scenario was added because each sub-goal
      ships its own, unless a fix changed behaviour.
