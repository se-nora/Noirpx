---
id: creature-status-cues
title: Show on a creature that it is burning, poisoned, wet, electrified or stunned
status: todo
priority: 36
complexity: 4
epic: creatures
depends: [creature-figures, captures-draw-composed-frame, projectile-origin-and-light-interpolation]
blocked-by: []
areas: [rendering, renderer, sandbox-scenarios]
runner: claude
refinement-costs: 4.85
refinement-costs-architect: 2.24
refinement-costs-manager: 2.29
refinement-costs-po: 0.32
---

## Why

Creatures hold statuses (`Sources/SimulationCore/Session/Creature.swift`), and
burning keeps damaging after the contact ends. None of it is drawn:
`RenderCreature` (`Sources/GamePresentation/RenderFrame.swift`) carries only the
hit flash, and `makeRenderCreature` (`RenderFrameBuilder.swift`) never reads the
statuses. A creature that leaves a fire keeps burning with nothing on screen to
show it, so the player cannot see that a status worked or when it ended. Serves
PLAN.md pillars 3 and 6.

## Scope

- `RenderCreature` carries which status to show. `creature-figures` adds
  `isFrozen` and picks one whole palette (hit flash, frozen, normal): extend that
  choice with the status palettes and fold `isFrozen` into the one value.
- Burning, poisoned, wet, electrified and stunned each get one distinct, static
  look on the figure, every worm segment included, in the Metal and the CPU
  path. No flicker, so reduced motion needs no variant.
- One look at a time, in this order: hit flash, frozen, stunned, burning,
  electrified, poisoned, wet. Burn damage sets no hit flash.
- A dead creature shows no status look and gives no light; its statuses stay set
  during the death pose, so check that it is alive.
- A burning creature gives one small light, whatever look wins, set up like the
  emberwing light with an id derived from the creature. Blending lights with
  creatures by id belongs to `projectile-origin-and-light-interpolation`.
- There is no cap on lights today (worst case about 162 small lights in a
  streamed run, worked out, not measured). If one exists at delivery, which
  lights stay is deterministic.
- Poisoned and electrified are drawn although nothing in the game deals poison
  or electric damage yet. Tests set them directly and `## Result` says they were
  never seen in play. Add no stand-in source.
- Owner rule (2026-12-29, `particle-purpose-cleanup`): particles are welcome,
  but each one must have a purpose and an effect in the world. This goal adds no
  particles.
- Both run types draw creatures through `RenderFrameBuilder.make`.
- Out of scope: the witch's look (`witch-hazard-marks-spike`), the frozen tint
  itself (`creature-figures`), the wind-up cue (`creature-windup-cue`), the hit
  flash fade (`creature-hit-flash-fades`), berserk (`creature-pack-enrage`),
  bosses, sound and any simulation change.

**Showcase.** A worm leaves a fire still burning, then goes out in water. Use a
worm: at today's burn rate the other kinds die before they get there
(`creature-burn-rate` holds that question and does not block this goal). Videos
draw plain boxes until `captures-draw-composed-frame` lands, hence the
dependency.

## Acceptance

- [ ] A headless render test loops over every species and each of the five
      statuses: the frame differs from the same idle creature only on the
      figure's own pixels (the burning light aside), and the five looks differ
      from each other, from the hit flash and from the frozen tint.
- [ ] A test covers every pair among the five statuses, frozen and the hit
      flash, and each pair shows the winner of the order above.
- [ ] Every segment of a worm shows the look.
- [ ] A living burning creature publishes exactly one light at its drawn
      position, in Cave Run and in the streamed run; none from the first frame
      after the status ends or the creature dies.
- [ ] A dead creature shows no status look.
- [ ] Metal and CPU agree within 2/255.
- [ ] Simulation digests and the `Tests/ScenarioFingerprints` of existing
      scenarios are unchanged.
- [ ] A scenario test pins, within the time box, the worm catching fire, leaving
      it still burning and going out in water. `--frames` stills of the burning
      and the extinguished worm are opened, and `## Result` names the MP4.
