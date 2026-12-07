---
id: showcase-render-failure-paths
title: Test showcase render failure paths and validate inputs before side effects
status: inprogress
priority: 25
track: infra
runner: claude
complexity: 3
depends: [sandbox-showcase-mode]
blocked-by: []
areas: [tooling]
---

## Why

The merge notification will rely on showcase renders failing loudly and
cleanly. No test covers an ffmpeg failure, and `scripts/showcase-videos.sh`
creates `<out-dir>` before it validates `<base-ref>`, so a rejected call still
leaves a directory behind.

## Scope

- Make the ffmpeg executable injectable for tests (an argument or an
  environment variable, documented in README.md), and test the failure path
  of `--scenario`.
- In `scripts/showcase-videos.sh`, validate every argument before creating
  anything.

Non-goals: changing the encoder settings, frame counts or caption; changes
under ~/.config/opencode.

## Acceptance

- A default-tier test runs `--scenario` with an ffmpeg stub that exits 1. It
  checks for a non-zero exit and a stderr message naming ffmpeg and its exit
  status, no file at `--out`, no `.partial-*` sibling, no temp log left
  behind, and no ffmpeg child still running.
- The same check passes with an ffmpeg path that does not exist.
- `scripts/showcase-videos.sh <wt> no-such-ref <new-dir>` exits non-zero
  with "unknown base ref" and does not create `<new-dir>`.
- With an ffmpeg stub that exits 1 first on PATH, showcase-videos.sh
  exits non-zero, names the failing scenario id and the reason on stderr,
  and prints no TSV lines.
- Successful renders of the three catalog scenarios are unchanged (frame
  counts 300, 120 and 53).
- `scripts/checks.sh <worktree> --quick` passes.
