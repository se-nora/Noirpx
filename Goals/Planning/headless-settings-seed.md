---
id: headless-settings-seed
title: Let noirpx-headless pre-seed settings
status: planning
priority: 30
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [tooling]
runner: claude
---

## Why

`scripts/noirpx-headless goto <state>` cannot set stored settings, so a screen that depends on
them (the title with a daily best above 0) can only be seen in the HUDRender catalog, never in the
running app. The goal `daily-best-depth-recorded` shipped with that gap.

## Scope

- Decide how a headless session starts with chosen settings (for example a key and value list or a
  settings file), without a launch setting that starts a run.
- Add a headless state or option that shows the title with a given daily best.
- Document it in `docs/game-states.md`.

## Acceptance

- `noirpx-headless goto title` with a seeded daily best writes a PNG that shows "Daily best: N"
  in the Daily Run button.
- Without the seed the title is unchanged.
- The route and its documentation are listed in `docs/game-states.md`.

## Result
