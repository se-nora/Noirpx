---
id: audio-listener-own-event-lag
title: Mix the player's own sounds from the raw body center
status: todo
priority: 31
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [audio, host]
group: audio-engine
runner: claude
refinement-costs: 2.09
refinement-costs-architect: 0.88
refinement-costs-manager: 1.21
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): the witch's own sounds
should stay with her while she moves. The audio listener trails the body center
by about 8.2 cells per cell/tick of speed (6-tick half-life), so own sounds
pan about 0.33 toward the direction of travel walking, lose 13 % (walking)
to 40 % (falling) of their gain, play 1.7-5 % sharp, and can be muffled by
terrain between the trail and the body (PLAN.md, "Listener smoothing").

## Scope

`AudioEngine` keeps the raw listener target next to the smoothed listener (one
lock hold) and picks the listener per event kind. A box around the body does not
work: the target is set per frame on the main thread and events come from the
tick thread, so at falling speed an own event is outside the body by then.

- `.playerHurt`, `.playerDeath`, `.goldPickup` (always emitted at the body
  center): pan 0, gain 1, rate 1.0, no occlusion.
- Flask collect and pour (they carry the target cell within reach, not the body
  center): mixed against the raw target (pan, gain and occlusion from it, rate
  1.0).
- `.spellCast` has no owner and creatures and payload releases emit it too: mixed
  against the raw target only within about 12 cells of it (starting value, tune
  by ear), else as today.
- Every other event keeps the smoothed listener.
- `.deterministic` mode applies occlusion and the distance cutoff at drain time,
  so a pending event remembers which listener it uses; its position stays (the
  retrigger cooldown reads it). A hard set of `listenerPosition` clears the raw
  target.
- Tests that use an own kind as a distant source switch to another kind
  (`testPanSweepAtTwoCellsPerTickHasNoPerTickJump`,
  `testTwentyCellStepHasNoPerTickPanJump`,
  `AudioEngineMixerTests.renderGoldPickup`).
- Correct `docs/interfaces/host-and-input.md` and the PLAN.md note, including
  that flask sounds are not at the body center.

Non-goals: the half-life, the smoothing math, camera follow, an owner field on
sim events.

## Acceptance

1. Walking at 1 and falling at 3 cells per tick, with the raw target up to 3
   ticks old, `.playerHurt`, `.playerDeath` and `.goldPickup` mix at pan 0, gain
   1, rate 1.0.
2. A wall between the trailing listener and the body does not muffle them in
   `.skipped` or `.deterministic`.
3. A player cast and a flask pour mix against the raw target; a creature cast 30
   cells away and an explosion are unchanged from today.
4. `testOwnEventTrailsBodyCenterWhileWalking` is replaced by tests of the new
   behaviour; the interface doc and the PLAN.md note are rewritten to match.
5. An audible check with `--sound` is recorded in `## Result`, or listed there as
   not done.

## Result
