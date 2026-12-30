---
id: run-free-brush-gate
title: A real run cannot paint free gold, terrain or explosions
status: planning
priority: 24
track: noita
depends: []
blocked-by: []
areas: [app-host, simulation-worker, hud]
runner: claude
complexity: 5
---

## Why
In Cave Run and the Streamed Run, left mouse paints with no reach, cost or limit
(`GameModel.paint` and `paintStroke` in `AppleHost/GameModel.swift`, and the
`.paintStroke` and held-brush cases for both run kinds in
`AppleHost/SimulationWorker.swift`). The material picker also offers Erase and
Explosion (`Sources/GamePresentation/InGameComponents.swift`). So a player can erase
a path and set off blasts anywhere on screen.

`MaterialBrush.drawable` (`Sources/GamePresentation/MaterialBrush.swift`) includes
gold, and once gold is discovered it can be selected. `CaveRun.collectGold` and the
gold contact check in `StreamedRun` pay for any gold cell near the character, without
knowing where it came from. Painted gold therefore looks like unlimited shop money.
This was read from the code, not reproduced; planning reproduces it first.

## Owner question (ask before the second part is built)
Should a real run keep the free brush?
- A (recommended): no. It stays behind an explicit developer switch.
- B: yes. Only gold is removed from the brush in real runs.

## Scope
- Under either answer: in a real run, the brush cannot place gold. Gold from the world
  pays as before.
- Under A: in a real run with the switch off, paint, erase and explosion brush input
  does nothing and the picker is not shown.
- The gate is host policy. `SimulationCore` paint calls and their tests do not change.
- Sandbox playback is unchanged (`GameModel.paint` already does nothing there).
- Under A, every committed test, headless route or script that paints inside a run turns
  the switch on.
- Coordinate with the goals that assume the free brush works in runs:
  `character-paint-input-macos`, `character-paint-input-ios` and
  `headless-witch-blast-route`. Under A the flask is the only paint source in a run
  (`flask-only-liquid-inventory`), and those goals are updated to say so.
- `brush-held-tick-cost` is in progress on the brush path; start after it merges if
  possible.
- Non-goals: flask paint input, dig and spell balance, replays, removing the brush code.

## Acceptance
- A test in both run kinds selects gold, holds paint beside the character, and finds
  `runGold` and the cell unchanged.
- A test shows a gold cell placed by the world is still collected and counted.
- Under A: with the switch off, held paint with a material, Erase and Explosion changes
  no cell and costs no HP, in both run kinds.
- Under A: with the switch on, the existing brush tests pass.
- `docs/interfaces/host-and-input.md`, `docs/interfaces/hud.md` and PLAN.md describe
  where the brush works.
- No sandbox showcase scenario fits a host-only gate; `## Result` says so.

## Result
Written at delivery.
