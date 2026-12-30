---
id: ragdoll-rest-all-throws
title: Make thrown ragdolls always come to rest
status: todo
priority: 45
complexity: 5
epic: player
depends: [witch-rig]
blocked-by: []
areas: [ragdoll]
runner: claude
group: ""
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

A few thrown ragdolls never rest. They may keep twitching on screen, and they are
stepped until their caller's time limit (PLAN.md pillar 6, readable, atmospheric
presentation). The hat that is blown off and the witch's death collapse already
use this code, and `creature-ragdoll-remains` stops stepping a body only once it
rests.

## Scope

Measure first, with a committed test helper beside `RagdollTestSupport.swift`:
- Bodies: `RagdollFixture.hat`, `.wand` with ground radius 64 and 300,
  `.hanging`, and the game's `WitchRig.hatRig` and `WitchRig.rig`.
- Throws: `RagdollTestRandom` seeds 5 and 77, 300 rounds each. Per round draw
  cellX -25...25, impulse x then y -4000...4000, then facing 0...1 (0 is right).
  The pose is at cellY 30, then `launch`. The ground is
  `RagdollRoughThrow.isBlocked` or a flat floor at y < 0.
- For each body still awake after 600 and after 2000 ticks, record the round, the
  largest movement of a joint per tick, and which rule keeps it awake: a joint
  leaves `restWatchRadius` within `restTrialTicks`, a joint moves more than
  `restRadius` in the trial step, or a joint is still being raised.
- The full measurement is a slow-tier test (`skipUnlessSlowTier`).

Known awake rounds, to find again (seed 77 unless stated): rough figure 25, 102,
167, 258; rough wand 202; rough wand with radius 300 263; flat figure 55 and 227
(seed 5) and 288 (seed 77). They come from a probe that was never committed, so
other rounds are possible. The measured list then replaces this one.

Then decide by this rule:
- If every body rests within 600 ticks, or every joint of each awake body moves
  less than 16 Q8 per tick, nothing visible is wrong. Keep the measurement,
  update the document and stop.
- Otherwise fix the cause in the rest or solver rules of `RagdollBody`. Do not
  raise a threshold only to hide movement that can be seen, and do not force rest
  after a time limit.

Out of scope: the collision guarantees, drawing, the callers' limits
(`WitchBody.maximumCollapseSteps`, `DetachedPiece.maximumTicksFree`), and bodies
on moving ground.

## Acceptance

- [ ] `## Result` lists the awake counts after 600 and 2000 ticks per body and
      ground, and for each awake body its round, largest joint movement per tick
      and the rule that keeps it awake.
- [ ] Every measured throw rests within 600 ticks and stays unchanged for 60 more,
      or every body still awake moves each joint by less than 16 Q8 per tick.
- [ ] After a fix, the awake rounds measured before it are regression tests in the
      default tier. Without a fix, `## Result` says so and none are added.
- [ ] A resting body still wakes when its support goes, and no joint ends in a
      blocked cell. All existing ragdoll tests pass.
- [ ] A step still allocates nothing.
- [ ] Without a fix, no source under `Sources/` changes. With a fix, moved ragdoll
      fingerprints and the `witch-death-collapse` and `witch-hat-blown-off`
      scenarios are explained and recorded again, and `SaveCodec.rulesVersion` is
      bumped only if a saved or digested body state moves.
- [ ] `docs/interfaces/ragdoll.md`, "Accuracy and rest", states the measured
      counts for all six bodies, and the changed rest rule if there is one.
- [ ] No new showcase scenario is needed: the two above show these bodies.
      `## Result` says whether they changed.

## Result
