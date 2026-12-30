---
id: reduced-motion-takes-effect
title: Make Reduced Motion calm the screen
status: planning
priority: 36
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [game-presentation, renderer, app-host]
runner: claude
---

## Why

The Reduced Motion switch, and the system setting it follows, reach the settings
panel and nothing that draws the world. A player who turns it on because shake
or flicker makes them unwell sees no difference.

## Scope

- While reduced motion is in effect (the app preference or the system setting):
  no camera shake, and shimmering materials hold still.
- Both drawing paths behave the same: the app's Metal view and the headless
  capture path.
- For refinement to decide: whether the blast flash is dimmed. It tells the
  player where a blast was, so it should not simply vanish.
- `camera-shake-visible` and `camera-zoom-effects` add motion. Whichever lands
  after this goal honours the setting; if they land first, this goal covers them.
- Non-goals: simulation changes, creature animation, slowing the game, the other
  accessibility settings.

## Acceptance

- [ ] With the setting on, a test drives an explosion beside the character and
      the camera offset from its target stays zero.
- [ ] With the setting on, two frames of an unchanged pool of water and of lava,
      taken at ticks on opposite halves of the shimmer period, are identical.
- [ ] With the setting off, frames and camera positions are identical to today.
- [ ] The system setting alone has the same effect as the preference, and a
      change applies without restarting the run.
- [ ] Simulation digests are equal with the setting on and off.
- [ ] No showcase scenario fits, because scenarios carry no settings. The
      evidence is a labelled pair of PNG frames, and the Result says so.

## Result

Written at delivery.
