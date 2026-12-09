---
id: warnings-as-errors-gate
title: Replace the clean-build warning gate with warnings-as-errors
status: inprogress
priority: 2
complexity: 6
track: infra
depends: [zero-build-warnings]
blocked-by: []
areas: [tooling, tests-infra]
runner: claude
---

## Why

The project owner wants faster checks: with the warnings gone, only new ones
matter. `scripts/warning-gate.py` runs three clean builds (package with tests,
macOS app, iOS app) in every `scripts/checks.sh` mode, about 7 minutes on this
machine under heavy load. It builds clean because an incremental build does not
repeat the warnings of files it does not recompile. With warnings as errors, a
file with a warning never compiles successfully, so no cache can hide it.

## Scope

- Replace the three clean builds with warnings-as-errors on normal incremental
  builds.
- Likely shape, each setting verified against the toolchain's documentation
  before use: in `Package.swift`, raise the tools version from 6.0 as far as
  needed (local toolchain: Swift 6.4.2) and treat all warnings as errors in
  every target; in `Noirpx.xcodeproj`, set `SWIFT_TREAT_WARNINGS_AS_ERRORS`.
- Keep iOS compile coverage: the iOS simulator build stays in the checks.
- Warnings-as-errors does not catch warnings from the linker, Metal, the Xcode
  project or tools (`Tests/WarningBaseline.txt` holds one, from AppIntents).
  Keep them covered, or record each loss in `## Result` for the owner to
  decide.
- Any warning now stops a day-to-day development build too. State that effect
  in `## Result`.
- `AGENTS.md` "Build warnings", the header of `scripts/checks.sh`, the gate
  scripts and their tests describe the new design only.

## Acceptance

- A deliberately added warning fails the checks in both a cold and a warm build
  directory, for each of the package, the macOS app and the iOS app.
- Check time before and after is measured on the same machine, with the load
  stated, and recorded in `## Result`.
- `AGENTS.md` "Build warnings", the gate scripts and their tests match the new
  design.
- `scripts/checks.sh <worktree> --full` passes.

## Result

Written at delivery.
