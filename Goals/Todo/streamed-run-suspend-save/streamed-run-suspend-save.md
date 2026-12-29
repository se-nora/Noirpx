---
id: streamed-run-suspend-save
title: Keep a streamed run when the app is suspended or quit
status: todo
priority: 20
complexity: 2
track: noita
depends: [streamed-resume-record, streamed-mac-quit-save]
blocked-by: []
areas: [app-host, persistence-io]
group: streamed-run-suspend-save
runner: claude
refinement-costs: 6.63
refinement-costs-architect: 1.65
refinement-costs-manager: 4.02
refinement-costs-po: 0.96
---

## Why

A streamed run survives only an explicit Save & Quit. Nothing saves when the
app goes to the background, is terminated or has its window closed. On iOS the
system routinely ends suspended apps, so a player who switches apps loses the
run. Serves PLAN.md pillar 4 (Descent and run structure).

## Scope

Parent of two sub-goals; this file is the closing check, not an implementation
pass.

- `streamed-resume-record`: a resume record outside the three manual slots,
  written when the iOS app goes to the background, and a title control to
  resume it.
- `streamed-mac-quit-save`: the same record written on macOS quit and window
  close.

Assumed defaults, chosen at refinement so that no hand-made save can be lost.
The project owner can overrule each of them:

- The suspend save writes a dedicated resume record, never a manual slot.
- There is one record: suspending another run replaces it.
- There is no timed autosave. A crash in the foreground loses progress since
  the last save or suspend.

Non-goals: timed autosave, Cave Run saving, several resume records, saving
creatures or projectiles in flight.

## Acceptance

- Both sub-goals are merged.
- `PLAN.md` (the gap table's run persistence row and "Platform and lifecycle")
  and `docs/interfaces/` describe the resume record for both platforms, and no
  document says that a streamed run is kept only by Save & Quit.
- Showcase scenario: exempt (persistence).

## Result

Not started.
