---
id: player-hurt-cue
title: The screen shows when the witch is being hurt
status: planning
priority: 31
track: noita
depends: []
blocked-by: []
areas: [game-presentation, hud, app-host]
runner: claude
---

## Why

When the witch loses health, the only signs are the health bar and, in a Cave
Run, a sound. Creatures flash when hit; the witch does not. A player watching
the fight misses fire, acid or lava eating their health, and with the sound off,
or in a Streamed Run, which is silent in play, there is no cue near the action.

## Scope

- A tint along the screen edges, drawn in the HUD display list, when health
  drops. It works in a Cave Run and in a Streamed Run.
- Damage on many ticks in a row (fire, lava, acid) holds one steady cue. It must
  not strobe.
- Strength is capped so the centre of the screen and the health bar stay
  readable. Refinement states the cap and how long the cue lasts.
- Under reduced motion (`DisplayListState.reducedMotion`) the cue does not pulse
  or animate, and stays visible.
- Presentation only: derived from published health, nothing new in the
  simulation.
- Refinement first confirms that no such cue exists. `playerHurt` has no visual
  consumer in the sources today, but
  `Goals/Merged/0.286.0.remove-damage-protection-window.md` mentions a "damage
  flash".

Out of scope: a flash or flinch on the witch sprite, damage numbers or
direction, knockback (`player-knockback`), camera shake (`camera-shake-visible`),
creature flashes (`creature-hit-flash-fades`), status icons
(`streamed-run-player-statuses`), sounds (`streamed-run-sound-effects`), the
rest of reduced motion (`reduced-motion-takes-effect`).

## Acceptance

- [ ] One hit shows the cue on the next presented frame, and it is gone after
      the stated time. Tested for both run kinds.
- [ ] Damage on consecutive ticks gives one continuous cue within the cap, with
      no flicker between frames.
- [ ] Healing, starting a new run and loading a save with low health show no
      cue.
- [ ] With reduced motion on, the cue is visible and its strength does not
      pulse.
- [ ] UI catalog pictures with and without the cue show a readable centre and
      health bar on Mac and phone portrait.
- [ ] Simulation digests and scenario fingerprints are unchanged.
- [ ] A showcase scenario shows fire or lava hurting the witch with the cue, or
      the Result says why the capture path cannot draw it.
