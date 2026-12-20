---
id: sim-retire-scan-schedule
title: Remove the scan schedule, leaving phased as the only material pass
status: inprogress
priority: 16
complexity: 8
track: perf
depends: [sim-streamed-phased-schedule]
blocked-by: []
areas: [sim-engine, tests-infra]
runner: claude
---

## Why

The simulation core has two material-pass implementations, scan and phased,
with duplicated write helpers (set, motion, thermal rules). Their digests differ
by design (keyed draws, tile order), so neither checks the other, and every rule
change is written and verified twice. Owner decision: scan is removed, as a hard
cutover. On iPhone 16 Pro phased is 1.52x to 3.7x faster (PLAN.md table).

## Scope

- Delete `SimulationSchedule.scan`, the scan loop in `Simulation.advance`, its
  helpers and `ResidentSimulation`.
- Move the tests that name `.scan` to phased and re-record all golden digests
  with `scripts/regenerate-golden-digests.sh`.
- Re-record the scenario fingerprints in `Tests/ScenarioFingerprints` where
  they move.
- Bump `SaveCodec.rulesVersion`; saves made under scan no longer replay.
- PLAN.md, README and INTERFACES.md describe one schedule.

## Acceptance

- `scripts/replay-gate.sh`, `scripts/phased-replay-gate.sh` and
  `scripts/checks.sh` are green.
- A full grep for `.scan`, `SimulationSchedule.scan` and scan-only branches
  shows no reference to the scan path outside change records.

## Result

Phased is now the only material pass. The scan schedule is removed as a hard cutover.

- Deleted: `SimulationSchedule.scan`, the scan loop in `Simulation.advance` and its helpers, `ResidentSimulation` (with `ResidentSimulationError`, `ResidentSnapshot`, `ResidentTickReport`, `ResidentSimulationTests`, `ResidentSchedulingBenchmark`) and `docs/interfaces/resident-mode.md`. Tests that named `.scan` now run phased.
- `SaveCodec.rulesVersion` is 31 (main was 30, creature relations). Saves from 30 or earlier are rejected with `SaveError.unsupportedRulesVersion`. `save-format.md`, PLAN.md, README.md, INTERFACES.md and the interface docs describe one schedule.
- Golden digests and pins were re-recorded, and 31 scenario fingerprints. Notable pins that moved: Sanctuary save fixture hash, CreatureRelationsSaveTests fixture and seed-42 runs, CreatureFactionCombatTests digest, WorldTests fixture, CreatureDefenses and CreaturePathfinding, BiomeRegistry, BombBlastStrength (sand 27 to 26, rock 15 to 14). PlayerStatusReplayTests and SnapshotBufferRecyclingTests were rewritten for phased.
- Test repairs: main's streamed-save-wand-state delivery repaired the four biome-background capture tests (and the hosted `MetalRendererTests.testSandboxTicksRefreshChunkPixels`) itself, so this branch carries no edit to them. `SnapshotAssemblyCacheTests.testRepeatedCleanBuildAllocatesNothing` now runs its measured closure once uncounted before the counted pass: a one-time 48-byte allocation comes from the Swift runtime building type metadata for `COWArray<Material>.ReadOnly` when the test's own closure first discards the old value of `second` (backtrace in the diagnosis; it shows up only when no earlier test in the process did it first). Per-build allocation is still asserted zero.
- No showcase scenario: this removes a code path and moves no visible behavior by intent (removal goals are exempt under AGENTS.md). Fingerprint moves are the phased pass's keyed draws.
- QA skipped: areas sim-engine and tests-infra only; no AppleHost/, Noirpx.xcodeproj/, GamePresentation or .metal changes; reviewer APPROVE and tester PASS cover each criterion.

Evidence: the full delivery gate on the pre-rebase tree passed (4264 unit tests: 4199 XCTest and 65 Swift Testing, 958 hosted tests, 0 warnings) after the two test repairs above; after rebasing onto the newer main (082a8cd96), `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0 (4176 passed, 49 skipped, 65 Swift Testing), `replay-gate --cross-check-only` exit 0 with all golden entries OK, and the fingerprint and capture suites passed. `merge-goal.sh` reruns the delivery gate on the merged tree.

Follow-ups filed in Goals/Planning: `phased-liquid-seam-bias` and `phased-spawn-landing-fire`. Also worth a goal (not filed): a test that an edge wake still moves a resting neighbour cell, a re-refinement of `snapshot-dirty-precision`, a re-measure of the PLAN seed table, and making `dig-to-exit` robust.

Unverified:

- No macOS or iOS app launch or visual check, and no device performance; PLAN's 1.52x to 3.7x phased speedup is the earlier measurement. Re-run the snapshot and render benchmarks on device.
- Earlier tester, QA and PO verdicts predate this rebase.
- The 48-byte allocation cause comes from a temporary malloc-hook backtrace (removed); why the test passed under `--quick` and on main is inferred from which tests ran earlier in the process.
