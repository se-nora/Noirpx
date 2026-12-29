---
id: session-best-per-run-kind
title: Keep Cave Run and streamed session bests apart
status: todo
priority: 60
complexity: 4
track: noita
depends: [session-best-death-latch]
blocked-by: []
areas: [app-host, host]
runner: claude
refinement-costs: 1.93
refinement-costs-architect: 0.69
refinement-costs-manager: 0.98
refinement-costs-po: 0.26
---

## Why
Cave Run and the streamed run share `sessionBestLevel` and `sessionBestDepth`.
Streamed depths run to about 32,000, so one streamed run makes every later Cave
Run best meaningless. Serves PLAN.md pillar 4 (run structure, death summary).

## Scope
- In `AppleHost/GameModel.swift`, replace the single pair with one small value
  (level, depth) per run kind, Cave and Streamed. Daily Run counts as Cave Run.
- Take the kind from the ended run's bundle, using the signal the host already
  has, not from the title button that was pressed.
- The death summary shows the best of the kind that just ended, with the same
  text and layout.
- `bestDepthBefore` and `bestDepthAfter`, which decide the `sting/new_best`
  stinger, compare within that kind.
- The once-per-run latch (`capturedDeathRunGeneration`) stays.
- If `streamed-run-won-ending` has landed, a win updates the streamed best the
  same way.
- Add a headless route for a second death: die as in the `died` route, return to
  the title with `deathToTitle`, start a new Cave Run on a typed seed, die again,
  capture. Add its line to `docs/game-states.md`.
- Docs: the Death summary section of `docs/interfaces/hud.md`.
- Non-goals: bests kept across launches, a best per seed, panel changes, any
  simulation, save or digest change.

## Acceptance
- Host tests: a deep streamed death followed by a shallow Cave Run death shows
  the Cave Run's own best, and the reverse order works too; two deaths of the
  same kind keep the better values; later bundles of the same dead run change
  nothing.
- A Daily Run death counts toward the Cave Run best; the saved daily best is
  unchanged.
- The new-best stinger plays for a first Cave Run best even when an earlier
  streamed run went deeper, and does not play for a worse run of the same kind.
- Existing session-best tests pass, changed only where they assumed one shared
  best.
- Death panel catalog pictures are unchanged.
- The second-death route passes in `HeadlessStateRouteTests`, and its PNG,
  showing the session best, is opened and described.
- No showcase scenario: this is host bookkeeping that sandbox scenes never reach.
  `## Result` says so.
