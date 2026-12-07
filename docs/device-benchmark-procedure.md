# On-device phased-schedule benchmark procedure

Measures tick cost on a physical iPhone under scan and phased on 1, 2 and 4
workers (WORKERS=0|1|2|4) for `sand_avalanche`, `water_oil_pool`,
`fire_oil_burn` and `cave_run`. Local Mac and Simulator numbers are not device
evidence. An agent builds, installs or runs on a physical iPhone only when the
project owner asks.

## Harness

`iOSDeviceTests/DevicePhasedBenchmarkTests.swift` is the only source of the
`iOSDeviceTests` target. The target is in the `iOSDeviceTests` scheme and no
other, so the app's test runs and `scripts/checks.sh` never execute it. It
drives `Simulation` and `CaveRun` through public API only.

Its workloads are not the `SimBenchmark` scenes: water and oil span 128 cells,
each scene simulates a fixed chunk region, and `cave_run` has no following
camera. Device rows compare with other device rows from this harness, not with
host `--phased` rows.

Each run prints two `THERMAL=<nominal|fair|serious|critical>` lines (state
before and after the measured loop) and one
`SCENE=... MODE=scan|phased WORKERS=<n> TICKS=600 P50_TICK_US=<n> P95_TICK_US=<n> DIGEST=<hex>`
line. Each scene ends with the five ratios and `PHASED_DIGEST_MATCH=yes|no`.
The test fails when a scene's phased digests differ between worker counts.

## Command

From the repository root, with the iPhone connected and unlocked
(`xcrun xctrace list devices` prints its identifier):

```sh
set -o pipefail
mkdir -p .goal
xcodebuild test -project Noirpx.xcodeproj -scheme iOSDeviceTests -destination 'id=<device-id>' -derivedDataPath DerivedData/ios-device -allowProvisioningUpdates | tee .goal/device-phased-$(date +%Y%m%d-%H%M%S).log
```

The scheme tests in Release. `pipefail` keeps a failed run visible through `tee`.

This command is unverified on a physical device: the harness has only run from
this target on the iOS Simulator. `xcodebuild build-for-testing` with
`-destination 'generic/platform=iOS'` stops with `Could not find test host`,
in Debug and Release, while `xcodebuild build` with that destination succeeds.

## Recording results

Copy the `SCENE=` lines into the device tables in `PLAN.md` with the device
model, iOS version and date.
