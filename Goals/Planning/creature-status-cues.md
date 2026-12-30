---
id: creature-status-cues
title: Show on a creature that it is burning, poisoned, wet, electrified or stunned
status: planning
priority: 36
track: noita
depends: [creature-figures]
blocked-by: []
areas: [rendering, renderer]
runner: claude
---

## Why

Creatures hold these statuses (`Sources/SimulationCore/Session/Creature.swift:1102-1131`),
and burning and poison keep damaging after the contact ends (`Creature.swift:1192-1198`).
None of it is drawn: `RenderCreature` (`Sources/GamePresentation/RenderFrame.swift:109-148`)
carries only the hit flash, and `makeRenderCreature`
(`RenderFrameBuilder.swift:195-215`) never reads `statuses`. A creature that
leaves a fire keeps burning with nothing on screen to show it, so the player
cannot see that a status worked or when it ended. Only the player's own statuses
are listed on the HUD. Serves PLAN.md pillars 3 and 6.

## Scope

- `RenderCreature` carries the creature's active statuses.
- Burning, poisoned, wet, electrified and stunned each get one distinct, static
  look on the creature's figure, in the Metal and the CPU path. No flicker, so
  reduced motion needs no variant.
- A burning creature also gives light, blended with its drawn position. Any
  drawn effect follows the owner's rule in `particle-purpose-cleanup`.
- Out of scope: the witch's look (`witch-hazard-marks-spike`), the frozen tint
  (`creature-figures`), berserk (`creature-pack-enrage`), bosses, sound,
  draw-only particles, and any simulation change.

Closest goals: `creature-figures` (ice tint for frozen only) and
`creature-windup-cue` (attack wind-up).

To check in refinement: that the streamed run draws its creatures through the
same builder; this was inferred, not verified.

## Acceptance

- A headless render test loops over every status. Each of the five changes the
  creature's pixels against the same idle creature, and the five looks differ
  from each other, from the hit flash and from the frozen tint.
- Two statuses at once follow one documented and tested precedence.
- A burning creature publishes exactly one light at its drawn position, gone on
  the first frame after the status ends.
- Metal and CPU agree within 2/255.
- Simulation digests and the `Tests/ScenarioFingerprints` of existing scenarios
  are unchanged.
- Showcase scenario: a creature keeps burning after it leaves the fire, then goes
  out in water. Frames opened, MP4 path in the QA evidence.
