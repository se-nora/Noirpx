---
id: streamed-guard-encounter
title: The guard fight that opens the streamed goal room
status: todo
priority: 24
complexity: 8
track: noita
depends: [streamed-guard-arena-room, boss-as-creature, streamed-killed-record-save, streamed-run-won-ending]
blocked-by: []
areas: [sim-rules, entities, persistence-core, streaming]
runner: claude
group: streamed-run-boss
---

## Why
The bottom of the streamed world can be reached without a fight. Cave Run ends
its eighth level with a guard whose defeat opens the way; the continuous world
should too. PLAN.md pillar 4.

## Scope
- Reuse from `boss-as-creature`: the `facetRegent` creature, its attacks and the
  rule "open when no guard is left alive". Share that rule with Cave Run's arena
  instead of copying it. `BossArena`'s template and placer are not reused.
- The floor opening is now generated sealed with `.sanctuaryWall`. Raise
  `terrainVersion` again.
- Untouched to fighting: the witch's whole body is inside the room. The ceiling
  opening is sealed and the guard appears at its home.
- Fighting to defeated: no guard is alive. Both openings become empty and the
  reward drops once: 150 gold through the streamed gold drops, never expiring.
  No wand part (streamed runs have none).
- Guards belong to the arena, not to the spawn plan: never evicted, repopulated
  or entered in the killed record. Only the arena state says whether the fight is
  over.
- A death in the fight ends the run as usual. If `streamed-run-kill-count` has
  landed, guards and their adds count as Cave Run counts them.
- Save: streamed creatures are not saved, so NRSW stores only the arena state and
  whether the reward was given, under the next free `formatVersion`, with older
  saves refused and the maximum size recomputed. Loading during a fight keeps the
  room sealed and restarts it with a full-health guard. A state that contradicts
  the saved opening cells is refused.
- The arena state enters `stateDigest` only once it is no longer untouched. No
  random numbers beyond the guard's existing seeded behaviour.
- Existing win tests, the `streamed-won` route and its scenario start below the
  seal or defeat the guard. The win rule itself does not change.
- Docs: `docs/interfaces/world-streaming.md`,
  `docs/interfaces/save-format.md`, `PLAN.md` (replacing "no boss gate yet").
- Non-goals: health bar and map (`streamed-guard-presentation`), new attacks,
  balance, boss music, any Cave Run change.

## Acceptance
- A test enters the arena, finds both ways sealed and one guard alive, defeats
  it, sees both ways open and the reward drop once, then walks into the goal room
  and wins.
- Until no guard is alive, the witch cannot leave the arena or enter the goal
  room, also after digging and blasts.
- A partly entered body does not start the fight.
- Once streamed runs take run modifiers (`streamed-run-seed-and-modifiers`;
  whichever goal lands second adds this): in a `pacifist` run no guard spawns,
  the arena never seals, its generated floor seal is open, there is no guard
  reward, and saving and loading such a run works.
- A run saved during the fight and loaded keeps the witch as saved and has the
  guard at full health; the ways seal again once the witch is fully inside.
- A run saved after the defeat loads with the arena open, no guard and no second
  reward. An older version and a contradictory state are refused.
- After the defeat, walking far away and returning brings back neither guard nor
  reward, also with more than 512 other kills recorded.
- The digest is equal on one and on several workers through a whole fight.
  Goldens of runs that never enter the arena hold. Cave Run's guard tests pass
  unchanged.
- A showcase scenario shows the guard's defeat and the floor opening within its
  time box; a test asserts it, the fingerprint is recorded, and frames before and
  after are opened and described.
