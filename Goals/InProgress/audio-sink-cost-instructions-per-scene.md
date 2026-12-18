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

Written at delivery.
