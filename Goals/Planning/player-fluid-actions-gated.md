---
id: player-fluid-actions-gated
title: Frozen player cannot collect or pour with the flask; wand cast gate has its own tests
status: planning
priority: 33
complexity: 4
track: noita
depends: [player-status-effects]
blocked-by: []
areas: [sim-rules, character]
runner: claude
---

## Why

`player-status-effects` gates the player's wand casts and flask throws
(`CaveRun.throwFlask(at:)`) through `StatusSlots.attackBlocked`, but the other
two fluid actions, `CaveRun.collectFluid(at:)` and `CaveRun.pourFluid(at:)`
(dispatched as `.fluidAction(.collect)` and `.fluidAction(.pour)` in
`AppleHost/SimulationWorker.swift`), still work on a frozen player. The parent
goal's non-goals did not cover them, and `PLAN.md` lists only "movement, wand
and flask" as stopped by frozen. Also, a wand cast on the first tick after a
freeze ends is only covered by inference there, not by a test of its own.

## Scope

- Make `collectFluid(at:)` and `pourFluid(at:)` return `false` while
  `playerAttackBlocked` is set, as `throwFlask(at:)` does. The rule is read from
  `StatusSlots`, not re-derived per status. Stunned players keep both actions
  (stunned blocks movement only).
- Check the same for the sandbox scenario runner path (`SandboxRunner`), which
  skips `.cast` and `.castWand` while attack is blocked.
- Update `docs/interfaces/cave-world-and-cave-run.md` and the PLAN.md "Survival
  kit" row where they list what frozen stops.
- Out of scope: new statuses, the streamed run (`streamed-run-player-statuses`),
  and the kick (`player-kick`).

## Acceptance

- A test: a frozen player's `collectFluid` and `pourFluid` return `false` and
  change neither the flask nor the grid; the tick after expiry both work.
- A test: a stunned player can collect and pour.
- A test: a frozen player's queued `.castWand` is skipped and a `.castWand` on
  the first tick after expiry fires.
- The `player-status-effects` tests pass unmodified.
- Replay determinism: a recorded run without statuses keeps its digest.
