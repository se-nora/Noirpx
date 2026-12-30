---
id: creature-died-flag-one-tick
title: A creature reports that it died for one tick only
status: todo
priority: 40
complexity: 4
epic: creatures
depends: [creature-oneshot-animation-phase]
blocked-by: []
areas: [sim-engine, sim-rules]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why
A Cave Run corpse keeps `diedThisTick` true until the level changes, so the renderer emits its blood particle again on every frame and the corpse carries static blood specks for the rest of the level. After the change a death is reported on its own tick only. Serves PLAN.md pillar 3 (Hostile caves).

## Scope
- Start with a failing test: a creature killed in one step still has `diedThisTick == true` on the next step.
- `CreatureTick.advance` clears the flag on every listed creature, corpses included, before anything else. It is true only after the step in which the creature died, for every way of dying. The clear inside `Creature.advance`, which a corpse never reaches, goes away.
- `processDeath` stops reading `diedThisTick` to decide whether to process a death. Without this, a cleared corpse with no health is processed again: kill counted twice, split children twice, remains twice. The only deaths outside a step come from the test helpers `CaveRun.killCreature(id:)` and `StreamedCreatures.testKill(id:)`. They leave a transient mark that is not saved or digested, and each such death is still processed exactly once. A new saved field is ruled out.
- A run that stops stepping creatures (player dead) keeps the flag of its last step.
- Readers and what changes:
  - `RenderFrameBuilder` blood emitter: emits for the death tick's frame only instead of every frame. This is the visible change. `creature-death-droplets` removes this emitter; either order works.
  - `CreatureAnimationTracking`: still starts the death animation, because the app builds a frame per simulation step. Its comments about a flag that stays set are corrected. A corpse loaded from a save is still handled at run start.
  - Capture renderer, audio and death accounting: no change (captures draw living creatures only; death audio does not read the flag).
  - Tests that assert the flag on later ticks change: `CreatureAnimationPhaseTests`, `CreatureAnimationHostTests` (both places, including the saved corpse flag). `RenderFrameContractTests` filters on the flag and is checked.
- Digests, `sessionDigest`, `Tests/ScenarioFingerprints`, save layout, `SaveCodec.rulesVersion` and run format versions do not move: no digest hashes the flag and no outcome changes. A saved corpse byte goes from 1 to 0; an old save with 1 clears on its first step. If a pin moves, the change is wrong or the Result explains it.
- Non-goals: removing the field or the blood emitter, corpse pruning, death animation timing.

## Acceptance
- [ ] The first test fails before the change (output in the Result) and passes after.
- [ ] After a damage death, a bite death, a suicide blast, a fall or material death and a death of age, the flag is true after that step and false after the next.
- [ ] Over many steps after a split parent dies, the kill count rises by one, its children appear once and its remains are placed once.
- [ ] A creature killed by each test helper is processed exactly once.
- [ ] The render frame holds no blood emitter for a corpse from the step after its death.
- [ ] The death animation still plays its frames in a real run, including when one pump publishes several steps.
- [ ] Save on the death tick and restore: the restored run matches the uninterrupted run's digest and kill count over the following ticks.
- [ ] Existing digest pins, replays at several worker counts and `Tests/ScenarioFingerprints` pass unchanged.
- [ ] A showcase scenario shows a creature dying and its corpse staying without specks.

## Result
