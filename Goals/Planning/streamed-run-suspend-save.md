---
id: streamed-run-suspend-save
title: Keep a streamed run when the app is suspended or quit
status: planning
priority: 20
complexity: 5
track: noita
depends: [streamed-save-heavy-dig-cost]
blocked-by: []
areas: [app-host, persistence-io]
runner: claude
---

## Why

A streamed run survives only an explicit Save & Quit. Nothing saves when the
app goes to the background or is terminated. On iOS the system routinely ends
suspended apps, so a player who switches apps loses the run
(`AppleHost/HostView.swift` only resets the clock on a scenePhase change).
`PLAN.md` lists autosave as not yet queued. Serves PLAN.md pillar 4 (Descent
and run structure).

## Scope

Write the active streamed run through the existing NRSW codec and save slots
when the scene leaves the foreground, within the time iOS allows a backgrounded
app. Keep `run-save-permadeath`'s rule that death deletes the run's saves and
that a crash or quit keeps the run. Out of scope: a timed autosave and Cave Run
saving, unless the owner asks.

Owner decisions needed before this moves to Todo:

1. Which slot the suspend save writes: the run's own slot, or a dedicated
   resume slot.
2. Whether a timed autosave is wanted at all.
3. Whether a suspend save may overwrite a slot the player saved by hand.

## Acceptance

- A host test: background a streamed run, rebuild the model from disk, and the
  run continues with the same digest of its stored modified chunks.
- A measured save duration on the `streamed-save-heavy-dig-cost` heavy-dig
  fixture, under the background time limit.
- Physical-iPhone confirmation stays blocked until the owner asks for a device
  run.
- Showcase scenario: exempt (persistence).

## Result

Not started.
