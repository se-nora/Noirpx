---
id: continuous-world-default-run
title: Make the continuous world the default New Run
status: planning
priority: 24
complexity: 8
runner: claude
track: noita
depends: [streamed-run-gold, streamed-run-flask, streamed-band-progression, streamed-sanctuary-shop, streamed-sanctuary-perks, streamed-save-wand-state, streamed-descent-survivable-route, streamed-world-bottom-goal, streamed-run-player-statuses, streamed-run-sound-effects, streamed-run-kill-count, streamed-run-suspend-save, streamed-run-music-and-beds, streamed-run-seed-and-modifiers]
blocked-by: []
areas: [app-host, sim-rules, persistence-core, ui]
refinement-costs: 1.93
refinement-costs-architect: 0.69
refinement-costs-manager: 0.98
refinement-costs-po: 0.26
---

## Why
world-continuous-descent asked for one world per run. New Run still starts Cave
Run, which swaps worlds between levels.

## Scope
Owner decision needed first:

> Today New Run starts Cave Run (separate levels). Once the continuous world
> (today the "Streamed Run" button) can do what Cave Run does, should New Run
> start it instead?
> 1) Yes, and Cave Run stays on its own button. Daily Run stays a Cave Run.
> (recommended: it is undone in menu code, and Daily Run and the sandbox keep
> the Cave Run they use)
> 2) Yes, and Cave Run is removed. Daily Run moves to the continuous world.
> 3) No, leave both as they are today.

Then make that change to the menu, saves and documents. What it touches:

- Option 1: `newRun`, `.titleNewRun`, `.titleStreamedRun`, Restart and
  `streamedRunStart` in `AppleHost/GameModel.swift`; title buttons (New Run
  starts the continuous world with seed entry, a Cave Run button replaces
  Streamed Run) in `HUDLayout`, `DisplayList`, `HUDAccessibility`, the UI catalog
  and save-slot wording; headless routes that use `titleNewRun` or
  `--streamed-run`; `PLAN.md`, `README.md`, `docs/game-states.md` and the `hud`,
  `world-streaming` and `host-and-input` files in `docs/interfaces/`. No save
  format change.
- Option 2: option 1 plus removing `CaveRun`, `CaveWorldGenerator`, the Cave Run
  arena, the level and sanctuary flow and `SaveCodec`; existing Cave Run saves
  become unreadable. Daily Run, modifiers and sandbox scenes (which play through
  `CaveRun`) must move. Too big for one goal: split it then, and add
  `streamed-run-boss` to `depends`.
- Option 3: record the decision in `PLAN.md` and close the goal.

Parity notes:

- `streamed-run-music-and-beds` waits on its own owner decision. If the answer is
  silence and it is dropped, remove it from `depends`.
- Not required for the switch: `streamed-run-boss` (except option 2),
  `session-best-per-run-kind`, `replay-streamed-run-playback`,
  `streamed-sandbox-playback`, `creature-spawner-nests-streamed`,
  `world-biome-structure-templates-streamed`, `streamed-creature-pathing`.
- No goal covers Daily Run in the continuous world or wand parts there; both
  matter only for option 2.

## Acceptance
- The owner's answer is recorded in `PLAN.md`, and New Run on macOS and iOS does
  what it says.
- Saves, menu and documents describe the same modes.
- If New Run starts the continuous world, it keeps seed entry and run
  modifiers.
