---
id: deterministic-replay-ci-gate
title: CI gate for deterministic replay digests
status: planning
priority: 15
track: infra
depends: [sim-benchmark-harness]
blocked-by: []
areas: [test, ci, sim-engine]
---

## Why

sim-parallel-chunks and demand-driven streaming threaten the bit-for-bit determinism invariant; today nothing in CI re-verifies golden digests on every change. Cheap insurance, high leverage for M3/M6 exit.

## Scope

A script (scripts/replay-gate.sh) + CI/checks.sh hook that runs a fixed small set of seeded replays (CaveSpawnReplayTests subset, WorldTests golden digest, save round-trip) in Release and fails on digest mismatch; records the digest table in PLAN.md or docs/interfaces. Out of scope: slow exhaustive matrices (stay in slow tier), cross-device determinism (already declared unverified).

## Acceptance

- `scripts/checks.sh --quick` includes the gate and completes within the 5s-start budget; a deliberately corrupted digest fixture fails the gate (negative test).
- Golden digest list checked into the repo with the command that regenerates it.

## Evidence Required

checks.sh output showing gate pass + negative-test failure output.