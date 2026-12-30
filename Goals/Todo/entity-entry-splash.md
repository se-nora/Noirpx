---
id: entity-entry-splash
title: Splash when a creature's body falls into water
status: todo
priority: 45
complexity: 5
epic: materials
depends: [player-body-splash, creature-ragdoll-remains, creature-knockouts-and-freezing, beacon-run-removal]
blocked-by: []
areas: [entities, ragdoll, sim-rules, persistence-core]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

The player throws up water when they fall into a pool. A creature's body that
drops into the same pool should too (PLAN.md pillar 1, living material world).

## Scope

Who splashes:
- The falling bodies that the two creature goals in `depends` add: a dead
  creature's `CreatureRemainsBody` and a living creature's fallen body. Both hold
  a `RagdollBody`. Read their final names in the code first.
- Not walking or hopping creatures. They fall at most 1 cell per tick, which is
  the player's `safeLandingSpeed`, and the player does not splash at that speed.
- Not rigid bodies. Nothing in a run spawns one.

Rule, for one step of a body:
- It splashes when fewer than half of its joints were in water or oil before the
  step, at least half are after it, and its joints moved down by more than 1 cell
  on average. The liquids are `ThrownMatter.liquid`, as for the player.
- Speed is that average in quarter-cells per tick, capped at 12. Strength, margin
  and rise follow from it by the player's formulas in `BodySplash`.
- The box is the cells that the joints span. `BodySplash.sideThrows` takes any
  width: the left columns end at `min(minX + 1, middle)`, the right ones start at
  `max(maxX - 1, middle + 1)`, with `middle = minX + (maxX - minX) / 2`. For the
  player's 5 cells that is today's result.
- A body splashes once in its life. One saved flag on the body says so. Without
  it the hole left by the throw could make the same entry count twice.

Limits:
- Throws use the existing `MaterialThrow` queue, particle limit and
  `maxQueuedMaterialThrows` (4). There is no second primitive.
- In one tick the player's throws come first, then bodies by ascending id. A body
  whose two throws do not both fit throws nothing, and its flag is still set.
- The player's own double-splash check today looks at any liquid throw in the
  previous queue. It now looks only at those whose `cells` touch the player's box,
  so a creature's splash elsewhere does not silence the player's.

Versions: bump `SaveCodec.rulesVersion`, `SaveCodec.runFormatVersion` and
`StreamedRunCodec.formatVersion`. The flag joins the digest that already holds
the body's joints.

Showcase: a new scenario. A creature dies above a pool, and its body falls in and
splashes.

Out of scope: body landings on sand (a ragdoll has no landing event, and the
player's rule needs one), a wake while swimming, splash sound, severed parts,
buoyancy.

## Acceptance

- [ ] A dead and a knocked-out creature that fall into a pool each throw water
      above the surface once. Oil works the same. Lava and acid throw nothing.
- [ ] A body that enters at 1 cell per tick or slower, one that starts in the
      water and one that lands on dry ground throw nothing.
- [ ] A body that bobs, or is thrown out and falls back in, does not splash again.
- [ ] Bodies one, two and eight cells wide never list a cell in both side throws.
- [ ] With the player and three bodies entering in one tick, the queue holds the
      player's two throws and the first body's two. The order is the same in every
      replay.
- [ ] The player splashes on the tick after a creature's splash far away. The
      existing player splash tests pass unchanged.
- [ ] The count of water cells plus water in flight stays the same.
- [ ] Saved and loaded between entry and splash, and after the splash, Cave Run
      and a streamed run continue with identical digests at every worker count.
- [ ] The showcase test proves the splash inside the time box.
- [ ] Moved goldens and fingerprints are recorded again with the reason.
      `creatures.md`, `debris-particles.md` and `save-format.md` in
      `docs/interfaces/` state the rule.

## Result
