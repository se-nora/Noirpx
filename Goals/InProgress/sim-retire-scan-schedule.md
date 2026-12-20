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
- Test repairs for main's own breakage: four capture tests got `background: .cave(run.biomeName)` on the reference path (main commit 0bb396b6a added biome backgrounds to the game path only). `SnapshotAssemblyCacheTests.testRepeatedCleanBuildAllocatesNothing` got one uncounted warm-up build (a one-time 48-byte allocation the scan loop used to absorb); per-build allocation is still asserted zero.
- No showcase scenario: this removes a code path and moves no visible behavior by intent (removal goals are exempt under AGENTS.md). Fingerprint moves are the phased pass's keyed draws.
- QA skipped: areas sim-engine and tests-infra only; no AppleHost/, Noirpx.xcodeproj/, GamePresentation or .metal changes; reviewer APPROVE and tester PASS cover each criterion.

Evidence: `scripts/checks.sh --quick` exit 0 (4155 passed, 49 skipped, warning gate 0 warnings). `replay-gate --cross-check-only` exit 0 with all 5 golden entries OK. The slow tier and `--full` run in `merge-goal.sh`.

Follow-ups filed in Goals/Planning: `phased-liquid-seam-bias` and `phased-spawn-landing-fire`. Also worth a goal (not filed): a test that an edge wake still moves a resting neighbour cell, a re-refinement of `snapshot-dirty-precision`, a re-measure of the PLAN seed table, and making `dig-to-exit` robust.

Unverified:

- No macOS or iOS app launch or visual check, and no device performance; PLAN's 1.52x to 3.7x phased speedup is the earlier measurement. Re-run the snapshot and render benchmarks on device.
- Earlier tester, QA and PO verdicts predate this rebase.
- Not run by hand on main alone: the failure of the four capture tests on main.
