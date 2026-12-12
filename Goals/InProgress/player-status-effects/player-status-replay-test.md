---
id: player-status-replay-test
title: Player status effects deterministic replay test
status: inprogress
priority: 26
complexity: 3
track: noita
depends: [player-status-hazard-mapping]
blocked-by: []
areas: [sim-rules, character]
group: player-status-effects
---

## Why

Status effects must be deterministic: identical material exposure sequences must produce identical effect timelines. This verifies the player status pipeline (slots + hazard mapping) preserves the fixed-tick determinism guarantee from PLAN.md architecture section 3.

## Scope

- Add XCTest tests under `Tests/SimulationCoreTests/` for player status determinism:
  - Identical fire exposure (same seed, same position, same ticks) → identical `burning` timeline (remainingTicks, potency)
  - Identical acid exposure → identical `poisoned` timeline
  - Identical explosion → identical `stunned` timeline
  - Identical full run with mixed exposure → identical `sessionDigest` including player statuses
- Tests use the existing `CaveRun` test infrastructure (seeded runs, `sessionDigest`)

Out of scope:
- Creature replay tests (already covered by `CreatureDefensesTests`)
- Cross-device determinism (unverified per PLAN.md)

## Acceptance

- [ ] `CaveRunTests` (or new test class) includes player status determinism tests
- [ ] Identical fire exposure sequence → identical `burning` remainingTicks across two runs
- [ ] Identical acid exposure sequence → identical `poisoned` remainingTicks across two runs
- [ ] Identical explosion → identical `stunned` remainingTicks across two runs
- [ ] `sessionDigest` includes player statuses; identical runs produce identical digests

## Result

**Merge summary:** Added `PlayerStatusReplayTests.swift` with 4 deterministic replay tests for player status effects (fire/burning, acid/poisoned, explosion/stunned, mixed exposure + sessionDigest). All tests pass; full suite and quick checks green.

**Unverified dimensions:**
- Cross-device determinism (explicitly out of scope per PLAN.md)
- iOS Simulator build not run (explicitly not required per brief)
