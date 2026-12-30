---
id: creature-minion-expiry-cue
title: Fade a minion that is about to expire
status: todo
priority: 80
complexity: 3
epic: creatures
depends: [creature-figures]
blocked-by: []
areas: [rendering, renderer]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why
A minion dies of age with no warning, so a player cannot choose between fighting it and waiting it out. PLAN.md pillars 3 and 6.

## Scope
- One look: during a living minion's last 60 ticks its drawn opacity falls steadily from full to 40 percent, so the background shows through it. It never blinks or flickers, so it needs no reduced-motion variant; the repo has no flicker or photosensitivity rule, and its reduced motion setting does not change creature drawing. A tint is ruled out because hit flash and frozen already use colour.
- `RenderCreature` gains an optional remaining-lifetime value in ticks, set in `RenderFrameBuilder.makeRenderCreature` from the species' `lifetimeTicks` minus `Creature.phase`. It is absent for species without a lifetime. The window and floor are presentation constants. The fade is a function of this value, so it holds still when paused and is right after a restore.
- Every path that draws creatures shows it: `CreaturePass`, and both body-box entry points of `FixturePixels` (from `Creature`, used by showcase captures, and from `RenderFrame`). Build on the drawing that `creature-figures` leaves.
- Frozen or stunned minions keep ageing, so they fade too. Death frames draw as any death.
- The existing `summoner-calls-minions` scenario already covers the window (first minion dies at tick 780 of 810); update its summary and test.
- Non-goals: sound, a timer or HUD element, other species, any simulation, save or digest change.

## Acceptance
- [ ] A render test shows a minion with more than 60 ticks left drawn as today, visibly more see-through at 30 and more again at 1, with no step where opacity rises.
- [ ] Every draw path named above shows the fade; the raster paths agree within 2/255 where they are required to today.
- [ ] A species without a lifetime draws byte-identically to before.
- [ ] The same published frame draws identically when repeated (pause), and a restored run shows the same fade as the uninterrupted one.
- [ ] Digests and `Tests/ScenarioFingerprints` are unchanged.
- [ ] The `summoner-calls-minions` test asserts the first minion is in the fade window before tick 780; frames opened show the fade, MP4 path in the QA evidence.
- [ ] `docs/interfaces/creatures.md` describes the cue.

## Result
