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

## Result

Showcase renders now fail loudly and leave nothing behind.

- `--scenario` takes an ffmpeg override: `execute(ffmpegPath:)` for tests,
  `NOIRPX_FFMPEG` for the CLI and `showcase-videos.sh` (precedence over PATH,
  empty means unset, a set but missing or non-executable path is an error
  with no PATH fallback; documented in README.md). An ffmpeg that dies early
  now reports `Error: ffmpeg failed (status N): <stderr>` instead of a
  broken-pipe error; partial file and log are removed.
- `scripts/showcase-videos.sh` validates every argument before its first
  write (exit 2): worktree, git work tree, base ref, merge-base, out-dir that
  is a file. A rejected call no longer leaves `<out-dir>` behind.
- Tests: 5 new default-tier XCTests in `ScenarioCaptureTests` (16 in the
  suite, 0 failures) and `scripts/test-showcase-videos.sh` (9 cases), run by
  `scripts/checks.sh --quick`, which exited 0 (1912 XCTests passed, 36
  skipped; iOS Simulator build, replay gate and layout checks green).
- Red on main: main's `showcase-videos.sh <wt> no-such-ref <dir>` printed
  "unknown base ref", exited 2 and left `<dir>` behind; the branch's script
  creates nothing.
- No showcase scenario: tooling and tests only (exempt). No visual check
  required. QA skipped: area tooling, no AppleHost/GamePresentation/Metal
  paths, and reviewer APPROVE plus tester PASS cover every criterion.
  PO accepted.

Unverified:
- Frame counts: real ffmpeg renders gave 185/120/53/69 (lava-meets-water,
  firebolt-oil-pool, creatures-lava-trench, lava-through-fire). The goal's
  "300" was stale: lava-meets-water became 370 ticks on main (185 frames),
  and lava-through-fire was added later. Counts come only from the tool's
  own "wrote ... N frames" lines (`ffprobe` was denied); "unchanged" rests
  on the diff touching no frame, encoder or caption code, not on a render
  of main for comparison.
- The ffmpeg-failure tests use the new API and cannot run on main; their
  pre-fix failure (broken-pipe error instead of the ffmpeg status) was seen
  by the implementer in this worktree, not reproduced on main.
- Only ffmpeg exit status 1 is tested; a signal-killed ffmpeg or other
  statuses are not.
- `scripts/test-showcase-videos.sh` is not marked executable (chmod was
  denied); it is documented and run as `sh scripts/test-showcase-videos.sh`.
- macOS app launch not run: no app, host or rendering sources changed.
- `merge-goal.sh --checks full` failed only in its "MetalRendererTests macOS
  Release" step: the hosted test runner hung before connecting ("The test
  runner hung before establishing connection"), so no Metal test ran. Unit
  tests and the macOS Debug build in that run passed. This branch touches no
  renderer, host or Metal code, so it was delivered on `--checks quick`; the
  Metal test step was not run against this merge.
