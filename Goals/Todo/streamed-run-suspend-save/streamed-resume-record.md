---
id: streamed-resume-record
title: Save a streamed run to a resume record when the iOS app goes to the background
status: todo
priority: 20
complexity: 7
track: noita
depends: [streamed-save-heavy-dig-cost, pause-on-focus-loss]
blocked-by: []
areas: [app-host, simulation-worker, persistence-io, ui]
group: streamed-run-suspend-save
runner: claude
---

## Why

iOS routinely ends suspended apps, and the only lifecycle hook only resets the
clock (`AppleHost/HostView.swift`, the `scenePhase` change), so a player who
switches apps loses a streamed run. Serves PLAN.md pillar 4 (Descent and run
structure).

## Scope

- A resume record outside the three manual slots: its own `SaveStore` directory
  under the saves directory (so tests and headless runs stay isolated), the
  existing NRSW format and sidecar. An interrupted write must keep the previous
  valid record; `SaveStore` replaces the data file before the sidecar, so
  writing alternately to two of its slots is the suggested way.
- `AppleHost/SimulationWorker.swift`: a resume-save command with its own
  completion callback, separate from `RunRequestGate` so it neither triggers nor
  cancels a Save & Quit. A `.pendingWork` refusal steps up to 4 idle ticks and
  retries; no other error is retried.
- `AppleHost/GameModel.swift`, `HostView.swift`: on iOS `.background` with a
  streamed run on screen (playing, paused or settings opened from the run), take
  a background task, pause, save, and end the task on completion or expiry.
  `.inactive` pauses live play (`pause-on-focus-loss`) and writes nothing. The
  background task sits behind an injectable interface so macOS host tests can
  drive the path.
- `Sources/GamePresentation`: the record's permadeath rule. Death deletes a
  record with the run's identity, or, for a run without an identity, the record
  this session wrote or loaded (`RunSaveLedger`, `RunSaveDeletion`). Loading
  keeps the record. A successful slot save of the same run removes it. If a
  streamed run can be won (`streamed-run-won-ending`), a win deletes the record
  as a death does.
- Title screen: with a usable record, the Continue row becomes "Resume Run" and
  "Saved Runs" (greyed when no manual slot is occupied). `UICatalog.swift`
  entry, accessibility labels, and a `scripts/headless-states/` route with its
  line in `docs/game-states.md`; the route creates the record through the same
  save path as backgrounding.
- Docs: `docs/interfaces/save-format.md`, `host-and-input.md`, `PLAN.md`
  "Platform and lifecycle".
- Non-goals: macOS quit and window close (`streamed-mac-quit-save`), timed
  autosave, Cave Run saving, several records, a replace warning, changes to the
  NRSW format or to the manual slots' layout and write order, power-loss
  durability.

Assumed defaults (the project owner can overrule them): the record is separate
and a suspend save never writes a manual slot; suspending another run replaces
the record; a force-quit can rewind to the last suspend, never past a death.

## Acceptance

- Host test: background a dug streamed run from live play, from pause and from
  in-run settings, rebuild the model from disk and resume. `world.store`,
  character, tick and vitals equal the saved state, and `snapshot.digest`
  matches over the following lockstep ticks.
- After backgrounding live play the model is on the pause menu; `.inactive`
  alone pauses live play and writes nothing.
- Title, sandbox, scenario, dead run, Cave Run and a pending run start or load
  write nothing.
- Writing, replacing and deleting the record leaves all three manual slots
  byte-identical.
- Once streamed runs take run modifiers (`streamed-run-seed-and-modifiers`;
  whichever goal lands second adds this): backgrounding a `hardcore` run writes
  no record and leaves an existing record of another run unchanged.
- A test that stops a write between data file and sidecar loads the previous
  record. Brush work still over the limit after 4 idle ticks keeps the previous
  record; work that clears within 4 ticks is saved.
- Loading keeps the record. Death after resume deletes it and that run's slots,
  and another run's record and slots survive. Death selection is tested for a
  matching identity, another identity, and no identity with and without this
  session having written or loaded the record.
- A successful slot save of the same run removes the record; a failed one keeps
  it.
- Without a usable record the title screen is unchanged. With one, both buttons
  fit the title canvas at its smallest height (270 px) and are in the UI
  catalog.
- A record rejected at the title check is not offered. One rejected on load
  shows the existing damaged or other-game-version message, after which the
  title shows Continue. No older record is loaded in its place and no file is
  deleted.
- The background task ends exactly once on success, failure and expiry
  (injected stub).
- The Result reports encode plus write time on the
  `streamed-save-heavy-dig-cost` heavy-dig fixture (Release, median of 3, under
  1 s), labelled Mac only, not iPhone evidence.
- Release screenshot of the title screen with the record, recorded with
  `goalq.py visual`.
- The Result lists as unverified until a device run: the iOS lifecycle, the
  background time limit and the touch layout.
- Showcase scenario: exempt (persistence).

## Result

Not started.
