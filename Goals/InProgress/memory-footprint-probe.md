---
id: memory-footprint-probe
title: Headless sessions report the app's own physical footprint
status: inprogress
priority: 2
complexity: 4
track: infra
depends: []
blocked-by: []
areas: [app-host, tooling]
runner: claude
---

## Why

`snapshot-allocation-churn` merged without its "footprint under 2 GB after 7
minutes" check, because `footprint`, `vmmap` and `heap` are denied in
unattended runs. The 84 GB footprint is the reported symptom. Until the app
reports its own footprint, no pass can show whether it is gone.

## Scope

- AppleHost (never SimulationCore) reads the process's physical footprint,
  current and lifetime peak, from the kernel's task VM info: the value the
  `footprint` tool reports.
- The headless session's state reply includes both values in bytes.
- A script drives `goto cave-run` and `goto streamed-run` for 7 minutes with a
  repeatable input sequence that keeps materials moving. It records both
  values at the start and at minute 7, plus `appScreen` throughout.
- Out of scope: changing memory behaviour, the windowed debug overlay, iOS.

## Acceptance

- A test allocates and touches 256 MB in-process. The reported current
  footprint rises by at least 200 MB, and the peak never falls below the
  current value. The test fails closed when the kernel call fails.
- The headless state reply carries the current and peak footprint. The
  script fails if either is missing or zero.
- Release build of current `main`, cave and streamed, 7 minutes each, with
  `screen=playing` at every sample: current and peak at start and minute 7
  are recorded in `## Result` and PLAN.md. Both values must be under 2 GB.
  If not, the Result says so and a perf goal is filed with the numbers.
- Baseline: the same script on `bbb49d84` (pre-churn-fix) with only the probe
  change applied in a scratch worktree, reported beside the numbers above.
  If the baseline stays under 2 GB, the Result says plainly that the headless
  proxy does not reproduce the 84 GB symptom.
- Only the sessions this pass started are stopped, and they are verified to
  have exited.

## Result

The headless `state` reply now carries `footprintBytes` and
`footprintPeakBytes` (kernel task VM info), and `scripts/footprint-run.py`
drives a 7-minute cave or streamed run and records both. All four Release runs
stayed under 2,000,000,000 bytes, so no performance goal is filed. The baseline
also stayed under 2 GB: **the headless proxy does not reproduce the 84 GB
symptom**, so these runs do not show whether that symptom is fixed.
`Goals/Todo/published-bundle-task-retention.md` on `main` records the likely
cause, measured with `footprint` on a release build (37 GB current, 135 GB
peak). Its acceptance also names these 7-minute runs staying under 2 GB: they
already do without that fix, so passing them alone would not show the fix
works; its hosted bounded-bundle test has to carry that proof.

Measured 2026-12-14, `--seconds 420 --interval 10`, 43 samples per run, every
sample `screen=playing` with an advancing tick. Bytes, current / lifetime peak.
"Current" is `main` with the probe; "baseline" is `bbb49d84` plus only the
probe change (its build reports v0.309.0).

| Run | Seed | Material | Start | Minute 7 | Max current / max peak | Load 1/5/15, start to end |
| --- | --- | --- | --- | --- | --- | --- |
| current cave | 42 | water | 354,812,912 / 354,812,912 | 254,772,184 / 381,895,664 | 381,862,896 / 381,895,664 | 10.52 14.76 17.61 to 14.21 14.06 15.92 |
| current streamed | 16625897663341210577 | sand | 248,529,808 / 248,529,808 | 221,135,736 / 259,785,616 | 259,785,616 / 259,785,616 | 13.05 13.81 15.80 to 32.23 44.80 31.62 |
| baseline cave | 42 | water | 401,654,792 / 401,671,176 | 289,981,424 / 417,367,048 | 417,317,896 / 417,367,048 | 27.96 43.47 31.30 to 22.46 26.73 26.93 |
| baseline streamed | 11660875089944957816 | sand | 261,456,784 / 261,456,784 | 226,689,912 / 265,175,952 | 265,044,880 / 265,175,952 | 23.06 26.69 26.91 to 32.68 22.02 23.46 |

Input, the same in each run (view 2686x1534): `key q`, `ui`,
`click-tag selectMaterial:3` (water, else `selectMaterial:2`, sand), `key q`
(a fresh streamed save lists neither until one stroke pair has painted sand and
a `wait 1000` has passed),
then every 10 s `drag 269 307 806 307 1500`, `wait 1000`,
`drag 1880 307 2417 307 1500`.

Limits: one run per row under varying load, so the current and baseline numbers
are not a comparison; the two streamed rows are different worlds (new seed per
start); the input is a thin brush line, not a stress test, and how much a timed
drag paints depends on load. Both strokes added visible material in the cave
runs and the baseline streamed run; in the current streamed run only the right
stroke did. The captures show material added, not that it kept moving for the
whole 7 minutes. Not verified: windowed play, iOS or devices, agreement with
the macOS `footprint` tool.

Showcase scenario: none, this is observability only.
