---
id: ragdoll-death-collapse
title: A dead run releases the ragdoll and lets it settle
status: inprogress
priority: 9
complexity: 6
track: noita
depends: [ragdoll-render-layer]
blocked-by: []
areas: [character, ragdoll, rendering]
runner: claude
group: ragdoll-death-takeover
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): on death the witch falls under her own physics where she
was hit, using the rig `ragdoll-publish` owns and `ragdoll-render-layer` draws.

## Scope

- One method per run type that steps only the cosmetic body after death, plus a published "collapse finished"
  state. `CaveRun.advance` calls it inside its dead guard (CaveRun.swift:842-843), which also sits before the
  audio flush. `StreamedRun.advance` keeps advancing its world when dead, as now, and steps the body too; the
  method is public so the app can step the body without the world.
- Release once, on the first dead step (`ragdoll-core` `release(from:impulse)`). One call site covers every death
  return in `advance`, including falling ice before the character moves.
- No separate blend: release starts at the last driven pose and keeps its velocity.
- No hit impulse (no damage source carries a direction yet). A small fixed backward tip, opposite to facing, so an
  upright rig does not stay balanced.
- Finished means resting, buried, no pose to release, body below the world floor (Cave Run fall-limit death), or
  120 collapse steps.
- Collision is the closure `ragdoll-publish` builds: a non-resident chunk is blocked.
- The worn hat and held wand stay on the body. If `ragdoll-hat-detach` or `ragdoll-wand-detach` has merged, a
  free piece keeps stepping during the collapse, is not worn again, and freezes when the collapse finishes.
- Cosmetic but deterministic: integer state, fixed steps, no randomness, no writes to cells or commands. No
  version bump.
- Showcase scenario: death by hazard, the body coming to rest within the time box.
- Non-goals: the app's death screen and worker gating (`ragdoll-death-summary-delay`), world simulation after
  death, saving the collapse.

## Acceptance

- The same seed and inputs give identical joints on every collapse step, compared directly.
- Cave Run's world tick, `sessionDigest`, `stateDigest`, encoded save bytes and existing scenario fingerprints
  equal those of the same run without the collapse.
- Tests cover each death return in `CaveRun.advance` (falling ice, creature damage, material contact, statuses,
  fall damage, fall limit) and one streamed death; each releases exactly once.
- On the first released step no joint moves further than its carried velocity plus gravity and the tip.
- A standing death on flat ground ends lying down: the head ends within 3 cells of the height of the feet.
- Every collapse finishes within 120 steps; fall-limit, buried and no-pose cases finish on the first.
- No joint ever enters a blocking cell or a non-resident chunk.
- The collapse step allocates nothing after setup.
- The showcase scenario shows a hazard death coming to rest; a test confirms it within the time box, and the
  rendered MP4 path is part of the QA evidence.

## Result

A dead witch now falls under ragdoll physics and comes to rest. Cave Run and streamed runs release her once on the
first dead step and step only her body and a free hat (`advanceCollapse()`, `isCollapseFinished`, at most 120
steps). World state, digests and save bytes are unchanged. New showcase scenario `witch-death-collapse` (lava death
at tick 122, at rest at tick 208).

Limits:

- You will not see this in normal play yet: the death summary covers her at once. A dead streamed run is not
  advanced by the app worker. A Cave Run may take a few collapse steps before the pause, so the pose behind the
  summary can depend on timing (from reading the code, not observed). `ragdoll-death-summary-delay` is the goal that
  shows the collapse, and it should also remove that timing dependence.
- The collapse was seen in scenario renders only, not in the app (visual check: UNVERIFIED). The app captures show
  that both death routes still reach their summary. The sandbox screen should play the scenario; nobody tried it.
- The white hazard mark on her unmoved player box covers much of the lying body. Whether to hide it after death is
  still open.
- On slopes the collapse almost always ends at the 120-step cap, possibly while she is still moving. One trapped
  joint (a covered hat or hair tip) ends it on the first step and can leave her nearly upright.
- The first-step speed test allows the full 1 cell of solver slack and runs on Cave Run only. The lying-down test
  covers one idle phase per facing.
- No iOS device check: appearance and performance on an iPhone are not verified.
