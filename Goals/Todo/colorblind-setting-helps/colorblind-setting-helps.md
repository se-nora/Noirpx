---
id: colorblind-setting-helps
title: Make the colorblind setting tell materials apart
status: todo
priority: 40
complexity: 5
epic: interface
depends: [colorblind-treatment-spike, reduced-motion-takes-effect]
blocked-by: [nora-decision-colorblind-treatment]
areas: [renderer, game-presentation, app-host]
group: colorblind-setting-helps
runner: claude
refinement-costs: 2.86
refinement-costs-architect: 0.97
refinement-costs-manager: 1.64
refinement-costs-po: 0.25
---

## Why

Settings offers four colorblind modes and none changes the picture. A player with
red-green colour blindness cannot rely on colour to tell a harmful material or
effect from a harmless one.

## Scope

- Ship the treatment the project owner chose on the `colorblind-treatment-spike`
  page. Record the answer in `## Result`.
- It covers the world, the HUD and menus, in the app and in the captures. For a
  filter: one matrix applied last, at the end of the fragment shader
  (`AppleHost/MetalRenderer.swift`, also bound for `drawCanvasQuad`), after High
  Contrast if that has landed, and one CPU function after the HUD composite for
  the capture tools.
- The mode is a field of `PresentationSettings`
  (`reduced-motion-takes-effect`).
- If no treatment on the page passed the pair test, rewrite the acceptance below
  to the owner's answer before building.
- Achromatopsia is not removed without the owner's approval.
- If the owner chooses none, drop this goal.
- Out of scope: simulation changes, new settings, redrawing art, the other
  accessibility settings.

## Acceptance

- With the mode off, frames are identical to today's on both paths.
- For each of the three colour modes, every listed pair is farther apart than
  today under that mode's simulation and reaches the threshold.
- No material pair outside the list that was above the threshold falls below it.
- Achromatopsia passes the same test for its own list, or `## Result` records the
  question for the owner.
- App and CPU output agree within 1/255 per channel.
- Changing the mode in Settings in a headless session changes the next capture of
  the world, the pause menu and the title screen, without restarting; simulation
  digests do not change.
- Tests use static colours and existing scenarios, with no generated worlds.
- QA evidence holds one labelled PNG per mode of the same scene, and
  `## Result` says that no showcase scenario fits because scenarios carry no
  settings.

## Result
