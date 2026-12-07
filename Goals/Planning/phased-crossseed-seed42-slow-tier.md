---
id: phased-crossseed-seed42-slow-tier
title: Cover CrossSeed seed 42 under phased workers 1, 2 and 4 in the slow tier
status: planning
priority: 60
track: perf
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why
phased-replay-suite-verification ran the CrossSeed walk-then-fall script under `.phased(workers:)` for seed 1 only, because seeds 1 and 42 together exceed the 3 s default-tier cap (4.6 s measured). Seed 42 walk-then-fall at 256x128 is therefore unverified on phased workers 1, 2 and 4.

## Scope
Add one slow-tier test (per the README test tiers) that runs the CaveRunTests `scriptedCaveRun` walk-then-fall script at seed 42, 256x128, 120 ticks under `.phased(workers:)` 1, 2 and 4 through `assertPhasedReplayAgrees`, pinned as a ninth `GoldenDigests.phasedTable` entry. Update the regenerate carry-through count and the gate's expected counts only if the test joins the gate filter. Out of scope: changing the default-tier tests.

## Acceptance
- The new test prints 3 identical trace lines for seed 42 and passes against a pinned `phasedTable` entry.
- Default-tier run time and `scripts/replay-gate.sh` 8/8 are unchanged; `scripts/regenerate-golden-digests.sh` stays byte-idempotent.
