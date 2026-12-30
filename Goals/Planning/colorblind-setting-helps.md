---
id: colorblind-setting-helps
title: Make the colorblind setting tell materials apart
status: planning
priority: 40
complexity: 6
track: noita
depends: []
blocked-by: []
areas: [renderer, game-presentation, app-host]
runner: claude
---

## Why

Settings offers four colorblind modes and none changes the picture. A player with
red-green colour blindness cannot rely on colour to tell a harmful material or
effect from a harmless one.

## Scope

- For protanopia, deuteranopia and tritanopia, the drawn game becomes easier to
  read for that player: a correction filter or a distinct palette, chosen by
  refinement from measured material pairs.
- The matrices in `Colorblind.swift` simulate colour blindness. Applying them to
  the screen would remove colour differences instead of restoring them. They can
  serve as the measuring tool.
- Achromatopsia: find out whether brightness changes can help. If they cannot,
  record it and ask the owner what that choice should do. Do not remove it
  without approval.
- Covers the world and the HUD, in the app and the headless capture path.
- Non-goals: simulation changes, new settings, redrawing art, the other
  accessibility settings.

## Acceptance

- [ ] With the mode off, frames are identical to today.
- [ ] A committed list names the material and effect colour pairs that are hard
      to tell apart under each of the three simulations.
- [ ] For each of the three modes, every listed pair is farther apart after the
      mode's treatment (measured under that simulation) than before, and no pair
      outside the list drops below the list's threshold.
- [ ] Changing the mode applies without restarting the run, and simulation
      digests do not change.
- [ ] Achromatopsia either meets the same test for its own list or has a recorded
      owner question.
- [ ] No showcase scenario fits, because scenarios carry no settings. The
      evidence is one labelled PNG per mode of the same scene, and the Result
      says so.

## Result

Written at delivery.
