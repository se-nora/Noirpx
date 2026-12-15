---
id: world-streaming-creatures
title: Creatures in the streamed world
status: inprogress
priority: 5
complexity: 2
track: noita
depends: [streamed-creature-spawn-plan, streamed-creature-simulation]
blocked-by: []
areas: [creature-ai, entities, streaming]
group: world-streaming-creatures
runner: claude
---

## Why
The streamed world is empty of life: the app publishes no creatures for a
streamed run, and creature spawning and stepping exist only for a whole
`CaveWorld` inside `CaveRun`. A world that loads and unloads by chunk needs
spawns that are a function of position and a rule for what happens to a
creature when its chunk leaves. PLAN.md names creatures as a gap of the
streamed run. Serves PLAN.md pillar 3 (Hostile caves).

## Scope
Parent of two sub-goals; this file is the closing check, not an
implementation pass.

- `streamed-creature-spawn-plan`: a pure per-chunk spawn function from seed,
  chunk and the biome band's roster.
- `streamed-creature-simulation`: creatures live, act and are published in a
  streamed run, tied to chunk residency.
- Non-goals: new creature kinds, nests and spawners
  (`creature-spawner-nests-*`), creature persistence in saves, Cave Run
  creature behaviour.

## Acceptance
- Both sub-goals are merged.
- PLAN.md's streamed-world state and `docs/interfaces/world-streaming.md` no
  longer list creatures as missing from the streamed run.
- `swift test -c release`, `scripts/replay-gate.sh` and
  `SimBenchmark --streaming` pass.
- Showcase scenario: covered by `streamed-creature-simulation`; this closing
  pass adds none.

## Result
Closing check for the two merged sub-goals:
`streamed-creature-spawn-plan` (0.310.0) and `streamed-creature-simulation`
(0.327.0). The limits under "Known limits" in
`docs/interfaces/world-streaming.md` still stand.

PLAN.md's streamed-run paragraph no longer lists `world-streaming-creatures`
as needed to close the gap. It also drops `biome-creature-rosters`, which is
merged and whose band rosters the streamed spawn plan uses. The other ids in
that list (`biome-roster-expansion`, `cave-side-areas`) have files in
`Goals/Merged/`, but whether the streamed world has that content was not
checked. The roadmap table's "Hostile caves" row (whole game, not the streamed
run) still names `biome-creature-rosters` and was not re-audited.
`world-streaming.md` needed no change.

Verified on this branch:
- `scripts/checks.sh <worktree> --quick` (stands for `swift test -c release`):
  exit 0, 3100 XCTest passed, 45 skipped, 31 Swift Testing passed, 549 s.
- `scripts/replay-gate.sh`: all 8 gated tests passed.
- `SimBenchmark --streaming` (run through `swift run -c release`, because the
  direct binary call was denied by the pass's permissions):
  `STREAMING_RESULT PASS`, `PEAK_LIVE=7/162`, `KILLED=0`. Machine load was
  about 24, so its timings are not performance evidence.

One test-only fix came with delivery: the first full check run failed on a
host test from `main` (`testHurtStreamedRunKeepsVitals...`, no creatures near
spawn). The title action draws a random seed and some seeds plan none, so the
test now restarts on a fixed seed. Reviewed (APPROVE); the focused class run
passed 13 of 13. The failing random seed was not logged, so the failure was
not reproduced.

QA skipped: no area or path that requires QA, and the reviews (APPROVE) plus
the test runs (PASS) give command results for each criterion.

Open follow-ups:
- `streamed-creature-offscreen-population` (Planning)
- `streamed-creature-cap-benchmark` (Planning)
- `streamed-creature-shot-damage-tests` (Planning)
- `streamed-creature-habitat-gaps` (Planning)
- `streamed-killed-record-save` (Planning)
- `streamed-load-spawn-clearance` (Planning)
- `streamed-run-vitals-host` (Todo)

No showcase scenario added: `streamed-creature-encounter` from the simulation
sub-goal covers the change.

Unverified:
- No app launch or visual check (docs only).
- No iPhone run.
- Cost near the 162 live-creature cap.
- The app still shows no health loss or death in a streamed run.
