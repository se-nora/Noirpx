---
id: test-suite-quiet-timing
title: Time checks.sh --full on a quiet machine
status: planning
priority: 4
track: tooling
depends: [test-suite-profile-and-prune]
blocked-by: []
areas: [tests-infra, tooling]
runner: claude
complexity: 6
---

## Why

`test-suite-profile-and-prune` measured only on a loaded machine. Its half-time target is not judged and the saving of
its test lanes is UNVERIFIED (`docs/test-suite-audit.md`, "The lane comparison").

## Scope

- The criterion as first written: `checks.sh --full` is timed before and after on the same quiet machine, at least 3
  runs each. Target: at most half the starting time. If it is missed, `## Result` says what the remaining time is and
  which follow-up goal or owner decision would remove it. "Before" is the merge base of
  `test-suite-profile-and-prune`.
- Measure the lanes against the same steps run one after another (serial) on the same commit. Time the ThreadSanitizer
  build separately, in the same cold or warm state on both sides. With no gain, remove the lanes; then also decide on
  f3d92cc48 (the separate TSan build step) and the lane cases in `scripts/test-checks-build-gate.sh`. The loaded figures,
  TSan build excluded from both sides: lane group 1621 s against about 1766 s for the same steps in the baseline run.
- Measure the peak memory of the ThreadSanitizer test process. The TSan tests run behind the hosted tests in one lane
  until it is known whether they fit beside them under the 3072 MB headroom.
- Close the survivor gap: SIGTERM to the whole process group on the `--scripts` lanes under load left three fake
  processes alive (case in `scripts/test-checks-build-gate.sh`, which runs it only on `--full`'s lanes). A likely
  cause, not proved, is a child that ignores SIGTERM and starts after the last record of the lane's processes.
- Product owner: the survivor-gap fix needs no quiet machine and can be split into its own small tooling goal and done
  first (acceptance: the process-group case runs on the `--scripts` lanes under load, leaves no process, cause recorded).
- Cover `scripts/stop-lanes.py` when `ps` fails and the lane message "failed before its first step".

A run needs a machine with no other pass or build on it.

## Acceptance

- At least 3 complete `--full` runs before and 3 after on a quiet machine, with load and step times recorded, and the
  half-time target judged.
- The lanes are kept with a measured saving, or removed.
- The process-group case runs on the `--scripts` lanes too and leaves no process.

## Result

Written at delivery.
