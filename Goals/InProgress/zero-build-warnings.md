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

## Result

The warning baseline is down from 346 entries to one. The dangling chunk-table
pointers in `Simulation.swift` are gone: `ChunkTable` owns the slots and copies
share them until one writes. `scripts/checks.sh <worktree> --full` passes, with
replay and scenario fingerprints unchanged.

Remaining baseline entry, a tool warning:
`Metadata extraction skipped, no AppIntents.framework dependency found`.
Xcode's `appintentsmetadataprocessor` runs for every target. Setting
`LM_SKIP_METADATA_EXTRACTION = YES` in the project removes it for the project's
own targets only; the package targets `SimulationCore` and `GamePersistence`
still emit it, and `Package.swift` has no way to pass the setting. Linking
AppIntents would add a framework the game does not use. The setting is not
committed.

Performance: `ChunkTable` first cost 10-28% of a single-threaded tick through
runtime exclusivity checks, now `@exclusivity(unchecked)` on its two stored
properties. `SimBenchmark` instructions retired against the old pointer code:
+1.8% scan, +0.7% phased. Tick time is unverified: the machine's load was too
high for the wall-clock figures to mean anything.

No showcase scenario: no rule, material, rendering or UI behavior changes.

Visual check: title, cave run, pause, inventory and keyboard movement pass in
headless mode. Unverified: the real window losing key status, which exercises
the changed observer in `InputMetalView_macOS.swift` (no crash, no stuck key).
