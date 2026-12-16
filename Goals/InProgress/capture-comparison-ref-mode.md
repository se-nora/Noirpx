---
id: capture-comparison-ref-mode
title: Stop CaptureComparison --ref from checking out a git ref
status: inprogress
priority: 60
track: infra
depends: [showcase-legacy-scenario-merge]
blocked-by: []
areas: [capture-tools]
runner: claude
complexity: 4
---

## Why

`CaptureComparison`'s `--ref <git-ref> [--worktree <dir>]` path (in
`Sources/CaptureComparison/main.swift`) runs `git checkout -q <ref>` in the
given directory, by default the current one, and then renders with the code
compiled into the running binary. The ref therefore does not select what is
rendered. The checkout switches the branch of the worktree the tool is started
in, which breaks the one-branch-per-worktree rule.

The path has one caller outside this repository: the loop's merge report
(`noirpx-notify/scripts/notify-merged-goal.sh`, `capture()`) builds the tool at
each commit and calls
`--ref <sha> --worktree <capture-build> --seed --fps --width --height --world-type [--hud] --ticks [--info]`,
reading raw RGBA frames from stdout, to make the before/after world video the
project owner receives. It checks the commit out itself, so the tool's own
checkout is redundant. Removing the checkout ends the hazard and keeps the
video. Retiring the whole path is a separate decision, recorded in
`capture-comparison-ref-retire`.

## Scope

- `Sources/CaptureComparison/main.swift`:
  - Remove `runGit` and the checkout.
  - Remove the legacy `--out` output, which no caller uses: the PNG and MP4
    branches of `emitFrames`, `encodeMP4` and `runProcess`.
  - `--ref` stays accepted and still selects this path, but has no effect.
    `--worktree` only supplies the version label.
  - An unknown option on this path, including `--out`, prints usage and exits
    non-zero.
  - Update the header comment and usage text.
- Tests in `Tests/SandboxScenariosTests`: run the executable against a temporary
  git repository; pin that `--ref` leaves HEAD and branch unchanged and that
  `--out` is rejected.
- `README.md`: drop the checkout and scratch-worktree warning; state that
  `--ref` has no effect and is kept because the merge report passes it; drop the
  legacy MP4 output sentence. Correct any statement in PLAN.md or
  `docs/interfaces/hud.md` that this change makes false.

Non-goals: removing `--ref`, `--worktree`, `--world-type`, `--hud`, `--info`,
stdout streaming, `BeaconCapture` or `CaveCapture`; any edit outside the
repository; `--scenario`, `--list-scenarios` and `--record-fingerprints`
behaviour; the app; `HUDRender`.

Showcase: exempt (tooling only; scenario renders are unchanged).

## Acceptance

- With a scratch clone on a branch,
  `--ref <different commit> --worktree <clone> --ticks 1 --info` exits 0 and the
  clone's branch, HEAD and `git status` are unchanged.
- With the caller's argument set, `--info` output and the raw frame stream are
  byte-identical before and after (`cmp`), for both `cave --hud` and `beacon`.
  The baseline binary is run only against a throwaway clone, because it checks
  out.
- `--ref main --out x.mp4` exits non-zero with usage and writes no file.
- `grep -nE 'runGit|/usr/bin/git|encodeMP4|emitFrames|runProcess' Sources/CaptureComparison/main.swift`
  returns nothing.
- `main.swift` keeps its path and still contains `case cave` and `--hud` (the
  merge report greps the file for both).
- `--list-scenarios` output is identical before and after; one scenario render
  has the same frame count and resolution.
- README no longer says the tool runs `git checkout`, and states the `--ref`
  behaviour above.
- The new tests, `sh scripts/test-showcase-videos.sh` and
  `scripts/checks.sh <worktree> --quick` pass with no new warnings.

## Result

`CaptureComparison --ref` no longer runs `git checkout`, so it cannot switch the
branch of the worktree it starts in. The unused `--out` output of that path is
gone, and an unknown option or a missing value now prints usage and exits 1.
The merge report's before/after world video keeps working: with its arguments,
the `--info` output and raw frames are byte-identical before and after (`cave
--hud` and `beacon`). Scenario list and render are unchanged.

QA skipped: tooling only (area capture-tools, no app or rendering path), and
code review plus tests give command results for every acceptance criterion.
Showcase: exempt (tooling only).

Not verified: the merge report script was not run end to end (its argument set
and output bytes were compared); no app launch, as app sources are unchanged.

Removing the whole path waits on one question, recorded in
`capture-comparison-ref-retire`: should merge reports keep sending the
before/after world video?
