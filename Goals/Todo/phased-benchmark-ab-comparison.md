---
id: phased-benchmark-ab-comparison
title: Compare two SimBenchmark binaries with a main control
status: todo
priority: 38
complexity: 4
epic: performance
depends: [simulation-copy-shared-state]
blocked-by: []
areas: [perf, tests-infra]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

Performance goals need to say whether a change made the tick cheaper (PLAN.md,
"Serial share of a phased tick" and the fixed tick budget). Wall time cannot say
it here. In the nine-round measurement of `simulation-copy-shared-state`, main
against itself is over the 5% P50 limit on 10 of 15 `SimBenchmark --phased`
rows, while median instructions retired differ by at most 0.111% between those
two arms. There is no one command that runs such a comparison, and
`SimBenchmark --tick-passes` reports wall time only, so a change to one serial
pass cannot be judged at all.

## Scope

Two pieces. `phased-material-setup-cost` and `cave-run-logic-cost` use both.

Per-pass instructions in `--tick-passes`
(`Sources/SimBenchmark/TickPassBenchmark.swift`):

- Each scene runs a third time with a `TickPassRecorder` whose clock is the
  process instruction counter (`ProcessWorkCounters.current`,
  `StreamingBenchmark.swift`). The wall-time runs stay as they are, so reading
  the counter does not disturb their shares.
- Each pass line gains `P50_INSTRUCTIONS=`, the total line
  `P50_TICK_INSTRUCTIONS=`. The third run's digest joins the digest match.
- An unreadable counter is an error. There is no fallback to time.
- Each boundary adds the cost of one counter read to its pass. README.md says
  so.

Comparison script `scripts/compare-simbenchmark.py`, in the pattern of
`scripts/measure-audio-sink-cost.py`:

- `--base BIN --candidate BIN --out DIR [--rounds N] [--mode phased|tick-passes]`.
  Three arms: base, candidate, and control (the base binary again). The arm
  order rotates each round. Rounds default to 9, the minimum is 3 and the count
  is a multiple of 3. No run is discarded. Raw outputs stay in `DIR`.
- `phased` mode: per row (scene, workers) the median `INSTRUCTIONS` and
  `P50_TICK_US` of each arm, and candidate/base and control/base ratios.
- Instruction verdict per row: fail when candidate/base is above 1.01. A row
  whose control/base is outside 0.99 to 1.01 is `undecidable`. The limit is the
  1% that PLAN.md already uses for instruction deltas.
- P50 verdict per row, for information: limit 5%, `undecidable` when the control
  is off by more than 5%. It never changes the exit code, because this machine
  is often too loaded to decide it.
- `tick-passes` mode: per (scene, pass) the median `P50_INSTRUCTIONS` of each
  arm and both ratios. It reports only; the goal that uses it sets its own rule.
- A digest that differs between base and candidate is shown in the table. It is
  not a failure, because a rules change moves digests on purpose.
- Exit codes: 0 when every instruction row passes, 3 when a row fails or is
  undecidable, 1 on a missing, malformed or incomplete output or a failed run,
  2 on usage.
- Self-test `scripts/test-compare-simbenchmark.sh` with fake binaries that print
  recorded output. It runs wherever `scripts/checks.sh` runs the
  `measure-audio-sink-cost` self-test.

Out of scope: simulation changes, other `SimBenchmark` modes, what
`SimBenchmark` already counts, and building the two binaries.

## Acceptance

- [ ] `.build/release/SimBenchmark --tick-passes` prints `P50_INSTRUCTIONS=`
      above zero on every tick pass row and `DIGEST_MATCH=yes` on all scenes. A
      test feeds `TickPassRecorder` a scripted counter and checks the per-pass
      figures.
- [ ] One command compares two binaries with a rotating arm order and a control,
      and prints the table and the verdict. Both modes work.
- [ ] The self-test covers: a passing run, an instruction failure, an
      undecidable instruction row, an undecidable P50 row that leaves exit 0, a
      digest difference, a missing row, a malformed number and a failed binary.
- [ ] `scripts/checks.sh` runs the self-test and
      `scripts/check-test-inventory.py` passes.
- [ ] `## Result` holds one `phased` comparison of the two parents' states of the
      `simulation-copy-shared-state` merge (`f245d5214^1` as base, `f245d5214`
      as candidate, exported with `git archive` into `.goal/`), with the
      instruction verdicts and the P50 rows as measured, undecidable rows
      included. A failing row is recorded, not fixed here.
- [ ] README.md says how to run both.
