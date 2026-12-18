---
id: audio-sink-cost-instructions-per-scene
title: Measure the audio sink's cost per scene in instructions retired
status: inprogress
priority: 12
complexity: 4
track: perf
depends: [audio-contact-phased-overhead]
blocked-by: []
areas: [perf, tests-infra]
runner: claude
---

## Why

PLAN.md pillar 6 with the performance budget. `audio-material-contact-phased`
and `audio-contact-phased-overhead` could not resolve the audio sink's
wall-clock cost per scene: the loop machine never reaches a load below 2, so the
timing pairs of `scripts/measure-audio-sink-cost.py` stay unresolved and the
per-scene question ("what does the sink cost on a dense scene?") is still open.

Instructions retired do not depend on load. `HeadlessWatchdogTests` bounds its
10 000-tick runs on `proc_pid_rusage` `ri_instructions`
(`watchdog-cpu-bound-change`), and a probe there saw instructions agree within
0.24 % across default, parallel-suite and background priority.

## Scope

- `SimBenchmark --phased` lines gain an instructions-retired figure for each
  (scene, schedule) section of the 4-worker and the 1-worker runs. The counter
  is process-wide (`proc_pid_rusage`, `ri_instructions`), read before and after
  the section, so worker threads are included.
- `scripts/measure-audio-sink-cost.py` gains a summary that compares sink-on
  and sink-off instructions per scene over at least 3 interleaved pairs, with no
  load gate.
- Record the result in PLAN.md "Audio sink cost on the phased schedule".
- Optimize only if a dense scene's median per-pair delta exceeds the plain
  spread and 1 % of its plain instruction count; otherwise change nothing in the
  sink.

Non-goals: sink behavior, event kinds, host changes, allocation work
(`audio-sink-allocation-delta-phased-1`).

Overlap: this goal edits SimBenchmark files that `audio-contact-phased-overhead`
(this branch) and `bench-cave-run-1024-outcome` also touch. Refresh this brief
after those merge.

## Acceptance

- `SimBenchmark --phased` prints an instructions figure per scene and schedule.
  The sink-off line format is otherwise unchanged except the added field, with a
  parser/line-format test.
- A counter that reads zero or errors fails the run with an explicit message;
  there is no silent fallback to time.
- For `sand_avalanche`, `water_oil_pool` and `fire_oil_burn`, `## Result`
  records the plain spread and the median per-pair sink-minus-plain instructions
  at 4 workers, each marked resolved or unresolved. Unresolved is never a pass.
- Digests with and without the sink stay equal; `AudioContactPhasedTests` and
  the golden digests pass unmodified.

## Result

The audio sink costs 0.75 to 0.94 percent of the retired instructions on the
three dense scenes at 4 workers, every scene is resolved, none exceeds 1
percent, so the optimize rule does not fire and the sink is unchanged.

Added:

- `INSTRUCTIONS=<n>` on every `SimBenchmark --phased` run line (process-wide
  `ri_instructions` delta around `runScene`). A failed read, a zero delta or a
  backwards counter fails the run with `no instructions-retired count for
  SCENE=<name> schedule <label>: <reason>`; there is no wall-clock fallback.
  Parser and line-format tests are in `SimBenchmarkPhasedRunTests`.
- `instructions-pair` and `instructions-summary` in
  `scripts/measure-audio-sink-cost.py`: gate-free (no load check, no priority
  check), at least 3 interleaved pairs, resolved when the absolute median
  per-pair delta exceeds the plain spread, optimize only when resolved,
  positive and above 1 percent of the median plain count. The 18-case
  self-test `scripts/test-measure-audio-sink-cost.sh` runs from
  `scripts/checks.sh`.
- README and PLAN.md ("Audio sink cost on the phased schedule") updated with the
  command, the counted section, the rules and the figures.

Measurement: 5 interleaved pairs, commit 5c6fafe09 plus the uncommitted work,
Apple Swift 6.4.2, arm64 macOS 27.2.0. Commands:
`python3 scripts/measure-audio-sink-cost.py instructions-pair --out .goal/instr2`
run 5 times in sequence (all exit 0; one early duplicate pair-2 launch was
killed and rerun alone and recorded nothing), then
`python3 scripts/measure-audio-sink-cost.py instructions-summary --out .goal/instr2`
exit 0, last line `RESULT workers=4 resolved=3/3 optimize=none anomalous=none`.
Raw files: `.goal/instr2/` (`summary.txt`, `instructions-ledger.tsv`,
`instructions-pair-0N-{plain,sink}.out`).

4 workers (required), plain spread and median per-pair sink-minus-plain delta:

| Scene | plain spread | median delta | delta % of median plain | verdict |
|---|---|---|---|---|
| sand_avalanche | 108664968 | +622391290 | +0.7545% | RESOLVED |
| water_oil_pool | 1565076937 | +8411990805 | +0.7641% | RESOLVED |
| fire_oil_burn | 1227861469 | +11699410850 | +0.9443% | RESOLVED |

1 worker (supplementary):

| Scene | plain spread | median delta | delta % of median plain | verdict |
|---|---|---|---|---|
| sand_avalanche | 29814455 | +640162055 | +0.7795% | resolved |
| water_oil_pool | 489639387 | +8337430205 | +0.7582% | resolved |
| fire_oil_burn | 1058217348 | +11758345439 | +0.9495% | resolved |

Digests: in pair 1 the plain and `--audio-sink` runs print equal DIGEST per
scene and schedule (`sand_avalanche`: scan `578a144553938018`, phased 1/2/4
`4112c34acd1c08a5` in both), the script requires equality in every pair, and
`PHASED_DIGEST_MATCH=yes`. The scan digest differing from the phased digest is
the existing schedule difference, not a sink effect.

Optimize decision: the rule did not fire (no scene above 1 percent of its plain
count), the sink is unchanged, no follow-up goal. `fire_oil_burn` is closest to
the line at 0.94 percent. The counted section includes scene preparation,
warm-up and rasterisation, so the denominator is larger than the simulation
ticks alone and the rule is biased toward not optimizing; the tick-only share
is therefore somewhat higher. No tick-only figure is claimed.

Evidence from earlier stages: code review APPROVE. Tester PASS:
`SimBenchmarkPhasedRunTests` 23, `AudioContactPhasedTests` 12,
`SnapshotDigestPinTests` 3, `SnapshotDigestTests` 3, `DeterministicReplayTests`
11, `sh scripts/test-measure-audio-sink-cost.sh`, check-test-inventory ok,
`NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exit 0 with 3662
XCTest passed.

QA skipped: areas are perf and tests-infra, no AppleHost/, Noirpx.xcodeproj/,
Sources/GamePresentation/ or .metal path changed, and the reviewer APPROVE plus
the tester PASS plus the measurement cover every acceptance criterion.

No showcase scenario and no visual check: measurement and tooling goal, no
behavior or visible change.

Not verified: no wall-clock result (still unresolved on a loaded machine); no
iPhone or other hardware; the machine was loaded during the run (`uptime` at the
end reported high load averages; the output was not archived, and the idle state
and `hw.ncpu` were not recorded), which does not change instructions retired;
only five pairs; an end-to-end real
counter failure was not triggered (covered by the unit tests and by reading
only); the full delivery checks run in `merge-goal.sh`.

Overlap: `Goals/Todo/bench-cave-run-1024-outcome.md` also edits SimBenchmark
files (`Scene.swift`, `AllocationBenchmark.swift`); this goal edits
`PhasedBenchmark.swift` and `main.swift`, and the goal is still in Todo.
