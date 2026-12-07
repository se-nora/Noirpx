# On-device phased-schedule benchmark procedure

Measures phased-schedule tick cost on a physical iPhone, covering the three dense
scenes plus `cave_run`, each under scan and phased on 1, 2 and 4 workers
(WORKERS=0|1|2|4), with P50/P95 tick time and thermal state captured before and
after every run.

This procedure is run on a physical iPhone. Local Mac numbers are not device
evidence. Do not commit the scratch test file; it is scratch-only and left
uncommitted so Nora can add it at device-run time.

## Prerequisites

- A physical iPhone connected to the host.
- Xcode command line tools (`xcodebuild`).
- The worktree on branch `agent/perf-phased-device-measure` with the goal changes applied
  (see `Goals/InProgress/perf-phased-device-measure.md`).

## Scratch test (never committed)

Create `AppleHostTests/DevicePhasedBenchmarkScratchTests.swift` locally. It is
deliberately not part of the committed tree — see the "Never commit" section
below. It drives `Simulation` and `CaveRun(schedule:)` through public API only,
no `runPhasedMode()` and no `SimBenchmark` executable dependency.

The scratch test:
1. Runs each dense scene (`sand_avalanche`, `water_oil_pool`, `fire_oil_burn`)
   and `cave_run` under scan (WORKERS=0) and phased on 1, 2 and 4 workers.
2. Uses the same 600-tick scripted input pattern as the host `CaveRunScene`
   for `cave_run`.
3. Prints `THERMAL=<nominal|fair|serious|critical>` from
   `ProcessInfo.processInfo.thermalState` before and after each run.
4. Prints one line per run (`SCENE=... MODE=scan|phased WORKERS=<n>
   TICKS=600 P50_TICK_US=<n> P95_TICK_US=<n> DIGEST=<hex>`) and one summary
   line per scene with the five ratios and `PHASED_DIGEST_MATCH=yes|no`
   (all phased digests equal phased-1).

See the [Command](#command) section below for the exact command; the scratch test
source is created locally in `AppleHostTests/` or recreated at device-run time.

## Command

Run the Release test bundle against the connected device, from the goal
worktree root (`/Users/nora/Noirpx-worktrees/perf-phased-device-measure`):

```sh
set -o pipefail
xcodebuild test -project Noirpx.xcodeproj -scheme Noirpx -configuration Release -destination 'platform=iOS,name=iPhone' -only-testing:AppleHostTests/DevicePhasedBenchmarkScratchTests -derivedDataPath DerivedData/ios-device -allowProvisioningUpdates | tee .goal/device-phased-$(date +%Y%m%d-%H%M%S).log
```
- `set -o pipefail` makes a failed device run detectable from the evidence file: if `xcodebuild` exits non-zero, the pipeline exit code is non-zero even though `tee` succeeds.

- `-configuration Release` is required (the scheme TestAction defaults to Debug;
  Release matches the goal scope and PLAN.md convention).
- `platform=iOS,name=iPhone` matches any connected iPhone. Use the connected
  device's exact name if multiple devices are present.
- `generic/platform=iOS` is invalid for `xcodebuild test` on a real device.

## Thermal capture

The scratch test prints one `THERMAL=<state>` line before and one after each
run, using `ProcessInfo.processInfo.thermalState` (`nominal`, `fair`,
`serious`, `critical`). Capture both lines per run in the log so thermal
throttling across the device session is visible.

## Evidence capture

1. Save each run's log: `.goal/device-phased-<timestamp>.log`.
2. Extract the per-run `SCENE=` lines and the per-scene summary lines into
   PLAN.md's `### Device runs (pending)` table, replacing the `pending`
   placeholders with measured P50/P95 and the observed thermal state.
3. Confirm `PHASED_DIGEST_MATCH=yes` for every scene (phased determinism).
4. Record the host worker count chosen in `host-phased-schedule` as confirmed or
   changed, with the reason, in PLAN.md.

## Never commit

`AppleHostTests/DevicePhasedBenchmarkScratchTests.swift` is scratch-only. It is
created locally so it can be added at device-run time and must never be
committed, merged or pushed. The docs in the repository (`docs/device-benchmark-procedure.md`,
`PLAN.md`, `README.md`) describe the procedure and contract; they do not embed
the scratch source.

At device-run time, the scratch file is added to the local `project.pbxproj`
(membership edit to the `AppleHostTests` group; per-file PBXFileReference entries
in an explicit PBXGroup; no `fileSystemSynchronized` groups). This pbxproj edit
stays uncommitted alongside the scratch file. Only the scratch source itself and
its local pbxproj membership are uncommitted; everything else the procedure
touches (logs in `.goal/`) is gitignored scratch output. The committed tree
contains no reference to the scratch file in `project.pbxproj`.
