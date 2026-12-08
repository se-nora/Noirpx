---
id: zero-build-warnings
title: Fix every baselined build warning
status: inprogress
priority: 3
complexity: 6
track: infra
depends: []
blocked-by: []
areas: [tooling, tests-infra, sim-engine, rendering, ui, app-host]
---

## Why

The project owner wants build warnings at zero. `scripts/warning-gate.py` stops
new ones; `Tests/WarningBaseline.txt` lists the ones left, most of them in
tests.

## Scope

- Fix every entry and lower the baseline with
  `python3 scripts/warning-gate.py --update` until it is empty.
- Fix the dangling pointers in `Sources/SimulationCore/Session/Simulation.swift`
  (`UnsafeMutablePointer` built from a property) first: they are undefined
  behavior, not style. Keep replay fingerprints unchanged.
- In tests, an unused value or result may be a missing assertion. Check what the
  test meant before discarding it with `_ =`.
- Fix causes. Do not hide warnings with compiler flags, filters in the gate, or
  wrappers whose only purpose is to silence them. If a tool warning cannot be
  fixed in this repository, say so in `## Result` and keep its baseline entry.
- The work may land in several merges; the baseline only shrinks.

## Acceptance

- `Tests/WarningBaseline.txt` is empty, or holds only tool warnings explained in
  `## Result`.
- `scripts/checks.sh <worktree> --full` passes.
