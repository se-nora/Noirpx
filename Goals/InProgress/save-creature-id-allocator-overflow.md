---
id: save-creature-id-allocator-overflow
title: Reject saves whose next creature id would wrap
status: inprogress
priority: 60
complexity: 2
track: infra
depends: [creature-pathfinding-waypoints]
blocked-by: []
areas: [persistence]
runner: claude
---

## Why
Decode and restore reject duplicate creature ids and ids not below
`nextCreatureId`, but a crafted save with `nextCreatureId` near `UInt64.max`
passes and the next spawns or splits wrap into a repeated id.

## Scope
- Fail closed with `invalidGameplayField(.nextCreatureId)` when the allocator
  could wrap, in decode and restore.
- No save format change.

## Acceptance
- A hardening test in `SaveDecodeHardeningTests` shows such a save is rejected
  and a normal save still loads.

## Result
`RunSaveState.validateCreatureIds`, shared by `SaveCodec.decodeRun` and
`CaveRun.restore`, now also throws `invalidGameplayField(.nextCreatureId)` when
`nextCreatureId` exceeds `UInt64.max - RunSaveState.creatureIdHeadroom` (2^32),
after the duplicate and not-below-next checks and also for an empty creature
list. No save format change; `docs/interfaces/save-format.md` states the rule.
Three tests in `SaveDecodeHardeningTests` cover rejection of `UInt64.max`,
`UInt64.max - 1` and limit + 1 on decode and restore, loading at the limit and
for a normal save, and the check order with an empty list.

Evidence: `SaveDecodeHardeningTests` 56 passed, `SaveCodecTests|SaveResumeTests`
113 passed; `scripts/checks.sh --quick` with the warning gate passed on rerun
(4198 passed, 0 warnings). RED ON MAIN (guard disabled in place, equal to main's
validator): `run-unit-tests.py --filter SaveDecodeHardeningTests` -> `did not
throw an error - nextCreatureId 18446744073709551615 via decode` (line 849).
QA skipped: persistence-only change, no host/UI paths, reviewer APPROVE and
tester PASS cover every criterion. Showcase scenario: exempt (persistence
hardening).

Unverified: the 2^32 headroom is a design bound (a level resets the allocator to
1), not measured; the first quick run failed once on the load-sensitive
`SnapshotAssemblyCacheTests/testRepeatedCleanBuildAllocatesNothing` (unrelated,
passes alone and on rerun); the `--full` suite and app launch are left to
`merge-goal.sh`. The `StreamedCreatures` tick-state allocator also uses `&+=`
and is not covered here.
