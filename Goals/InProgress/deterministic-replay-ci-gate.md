---
id: deterministic-replay-ci-gate
title: CI gate for deterministic replay digests
status: inprogress
priority: 15
track: infra
depends: []
blocked-by: []
areas: [test, ci, sim-engine]
---

## Why

sim-parallel-chunks and demand-driven streaming threaten the bit-for-bit determinism invariant; today nothing in CI re-verifies golden digests on every change. Cheap insurance, high leverage for M3/M6 exit.

## Scope

**What this goal delivers:**

1. **A gate script** (`scripts/replay-gate.sh`) that runs a fixed small set of seeded replays in Release and fails on digest mismatch.
2. **Hook into `scripts/checks.sh --quick`** so the gate runs on every PR and local verification.
3. **Golden digest list** checked into the repo with the command that regenerates it.
4. **Negative test** — a deliberately corrupted digest fixture that fails the gate, proving it catches regressions.

**Fixed replay set for the gate (all default-tier, no NOIRPX_SLOW_TESTS):**

| Test | Seeds | Size | Ticks | Digest verified |
|------|-------|------|-------|-----------------|
| `CaveSpawnReplayTests.testLiveReplayRep_1_128x64` | 1 | 128×64 | ~127 | snapshot.digest |
| `CaveSpawnReplayTests.testLiveReplayRep_42_128x64` | 42 | 128×64 | ~127 | snapshot.digest |
| `CaveSpawnReplayTests.testLiveReplayRep_64_128x64` | 64 | 128×64 | ~127 | snapshot.digest |
| `CaveRunTests.testDeterministicReplayQuick_128x64` | 1, 42 | 128×64 | 20 | snapshot.digest |
| `CaveRunTests.testDeterministicReplayCrossSeed_256x128` | 1 vs 42 | 256×128 | 120 | snapshot.digest (divergence) |
| `CaveRunTests.testDeterministicReplayWithHealth` | 42 | 128×64 | 60 | health trajectory + outcome |
| `WorldTests.testFixtureReplayAndGoldenDigest` | 42 | HeadlessFixture | 10 | snapshot.digest |
| `CreatureDefensesTests.testDeterministicReplayGoldenDigest` | 1, 42 | 256×128 | ~50 | sessionDigest |

**Out of scope:**
- Slow exhaustive matrices (64 seeds × 2 sizes in `CaveSpawnReplayTests.testLiveReplayAllSeedsAndSizes`, `CaveWorldGenTests` matrices, `BeaconCourseTests` matrices)
- Cross-device determinism (already declared unverified in PLAN.md)
- Benchmark performance numbers (that's `sim-benchmark-harness` which is a separate goal)

## Acceptance

- `scripts/checks.sh --quick` includes the gate and completes within the 5s-start budget (no-change rerun starts tests within 5s; total wall time ≤ 60s).
- A deliberately corrupted digest fixture fails the gate (negative test evidence captured).
- Golden digest list checked into the repo at `Tests/SimulationCoreTests/GoldenDigests.swift` (or similar) with a `scripts/regenerate-golden-digests.sh` command.
- The gate runs in Release configuration (`swift test --parallel -c release`).
- All existing tests pass; no new slow-tier tests added.

## Evidence Required

- `scripts/checks.sh --quick` output showing gate pass (within time budget).
- Negative test output showing gate failure on corrupted digest.
- Golden digest list file and regeneration script in repo.

## Sub-goals (if split)

This goal is small enough for a single implementation pass. If splitting is needed:

1. **deterministic-replay-gate-script** — Create `scripts/replay-gate.sh` and golden digest infrastructure.
2. **deterministic-replay-gate-hook** — Hook into `scripts/checks.sh --quick`, add negative test.
3. **deterministic-replay-gate-verify** — Verify time budget, run full validation, document.

All three share `areas: [test, ci, sim-engine]` so they cannot run concurrently.

## Result

Merged: CI gate for deterministic replay digests. Added `scripts/replay-gate.sh` (default mode runs 8 seeded tests in Release in ~2-3s; cross-check-only mode parses golden table in ~0s), `Tests/SimulationCoreTests/GoldenDigests.swift` (2 absolute digests), `scripts/regenerate-golden-digests.sh` (per-test extraction patterns, byte-identical reruns), and `checks.sh --quick` hook. All acceptance criteria met: checks.sh --quick exits 0 with replay-gate step; negative tests (corrupted digest cross-check, corrupted test literal) fail gate; golden digests checked in with regen script; gate runs swift test -c release --parallel default-tier; full suite passes. Unverified: iOS/physical-device determinism, fresh independent re-run of exit codes, gate covers 8 representative tests / 2 absolute digests only.