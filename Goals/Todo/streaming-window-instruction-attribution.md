---
id: streaming-window-instruction-attribution
title: Explain tick-window instruction growth and hit-rate spread
status: todo
priority: 48
complexity: 3
epic: performance
depends: [streamed-band-pocket-density]
blocked-by: []
areas: [tests-infra]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

The streamed-world tick budget is judged on instructions retired inside each
tick (PLAN.md, streamed world; `docs/interfaces/world-streaming.md`, "Tick
work"). Two things about that figure are unexplained. With two workers the tick
window retires up to 3.9% more instructions than with one, so
`testWorkerInstructionsAreCreditedInsideTheirTick` was loosened from 103% to
106%. And the `--streaming-priority` cache hit rate ranges from 28.8% to 99.6%
between runs. A budget check with unexplained spread can hide a real regression.

## Scope

Window growth
(`Tests/SimulationCoreTests/StreamingPriorityBenchmarkTests.swift`, which runs
with pre-generation off):

- Record at least 10 paired 1-worker and 2-worker runs at each of two load
  levels: the machine as found, and with busy processes that the delivery starts
  itself and stops by PID. Record load averages.
- Record a dispatch-only control beside them: the same number of empty
  `DispatchQueue.concurrentPerform` calls per tick as the phased pass makes, on
  1 and 2 iterations, counted with the same meter. Say how much of the growth it
  explains. An unexplained remainder is recorded as unexplained.
- Set the upper bound from the measurement: the largest observed ratio rounded
  up to a whole percent, plus one point; 103 at the least; never above 106. A
  measured ratio above 106 keeps 106 and is reported as a failure to follow up
  with a goal file in `Goals/Planning/`.
- Move the window and outside assertions into one pure function of the four
  figures, so a test can feed it misattributed numbers. The lower bound (97)
  and the outside bound (3%) stay.

Hit rate:

- The code gives a likely cause: `StreamingPriorityBenchmark.run` ticks back to
  back, and `ChunkPregenerator` workers run at `.utility` priority while the
  tick never waits for them. So the rate measures who wins a race, and load
  decides it. Confirm it with paired runs, unpaced against paced at 60 ticks a
  second, at both load levels. The pacing is a temporary local edit and is not
  delivered.
- The rate affects timing only, never content, so no code changes for it. No
  old terrain version is rebuilt: one build already shows the whole spread.

Out of scope: the P95 tick-work bound, residency, pre-generation behaviour.

## Acceptance

- [ ] `## Result` holds the paired window figures at both load levels, the
      dispatch control and what it explains.
- [ ] The upper bound in the test follows the rule above, and its comment states
      the measured cause, or that it is unknown.
- [ ] A test feeds the assertion function figures that move worker instructions
      from inside the window to outside it, and figures that inflate the window
      past the bound; both fail it.
- [ ] `testWorkerInstructionsAreCreditedInsideTheirTick` passes.
- [ ] `## Result` states the hit-rate cause with the paired unpaced and paced
      figures, or that the runs do not support it, and
      `docs/interfaces/world-streaming.md` says what the rate depends on.
