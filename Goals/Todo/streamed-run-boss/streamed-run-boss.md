---
id: streamed-run-boss
title: A guard at the bottom of the streamed world
status: todo
priority: 24
complexity: 2
track: noita
depends: [streamed-guard-arena-room, streamed-guard-encounter, streamed-guard-presentation]
blocked-by: []
areas: [streaming]
runner: claude
group: streamed-run-boss
refinement-costs: 1.93
refinement-costs-architect: 0.69
refinement-costs-manager: 0.98
refinement-costs-po: 0.26
---

## Why
The boss exists only in Cave Run level 8, so a streamed descent through the same
biomes has no antagonist. PLAN.md pillar 4. The sub-goals deliver the room, the
fight and its display; this goal checks them together.

## Scope
No new feature. Check the sub-goals as one flow and fix small gaps; turn anything
larger into a new Planning goal.

Settled for all sub-goals:

- A guarded arena directly above the goal room at the bottom of band 7, on the
  guide corridor. Reaching the goal room is still what wins the run; the arena is
  the only way to it (`streamed-world-bottom-goal` left that gate to this goal).
- The guard is the ordinary `facetRegent` creature of `boss-as-creature`.
- A fight interrupted by save and load restarts with a full-health guard, because
  streamed creatures are not saved. This replaces the earlier wish that a
  mid-fight save resumes the same state.
- Non-goals: more guards, guards at other depths, balance, music, a second boss,
  new attacks.

## Acceptance
- Every sub-goal in `depends` is merged.
- From the `arena` start, one headless session enters, fights, and either wins
  through the goal room or dies with the correct summary; its captures are opened
  and described.
- Save, quit and load during the fight and after the defeat behave as
  `streamed-guard-encounter` states.
- `PLAN.md` and `docs/interfaces/` describe the delivered behaviour, with no
  remaining claim that the streamed run has no boss.
- No new showcase scenario: the sub-goals deliver them. `## Result` says so.
