---
id: capture-projectile-output-arg
title: CaptureProjectile takes its output directory as an argument
status: inprogress
priority: 40
complexity: 1
track: infra
depends: []
blocked-by: []
areas: [capture-tools]
---

## Why

`Sources/CaptureProjectile/main.swift` writes its frames to a hardcoded
absolute path under `~/.config/opencode/skills/noirpx-loop/state/goals/`. That
directory belongs to a retired loop skill and no longer exists, and a
user-specific absolute path does not belong in the repository. Running the
tool today silently creates that stale directory tree instead of writing where
the caller wants.

## Scope

**In scope:**
- `CaptureProjectile` reads its output directory from the first command-line
  argument and creates it if missing.
- With no argument it prints a usage line to stderr and exits non-zero
  (fail closed); it never falls back to a built-in path.

**Out of scope:**
- The capture content itself (scene, seed, frames), other capture tools, and
  loop machinery.

## Acceptance

- `git grep -n '/Users/' -- Sources` prints nothing.
- `swift run CaptureProjectile <tmpdir>` writes its frames into `<tmpdir>`.
- `swift run CaptureProjectile` with no argument exits non-zero and prints a
  usage line.
- `scripts/checks.sh <worktree> --quick` passes.

## Result

Merged: CaptureProjectile now accepts output directory as required CLI argument (Sources/CaptureProjectile/main.swift:52-58). Hardcoded user-specific path removed. Fail-closed on missing/empty argument with usage to stderr and exit 1. All 4 acceptance criteria verified: git grep clean, temp dir writes 7 PNGs, no-arg/empty-arg exit 1, checks.sh --quick passes. No unverified dimensions.
