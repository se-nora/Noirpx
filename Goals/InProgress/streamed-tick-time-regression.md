---
id: streamed-tick-time-regression
title: Find and fix the streamed scene tick-time regression
status: inprogress
priority: 20
complexity: 5
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

`SimBenchmark --snapshot-churn` (app retention, so the tick includes the
publish) shows the streamed scene's median tick time rising between two points
on `main`. With the `SimBenchmark` of `74db414c0` overlaid on both trees:

| Arm | Streamed median tick | Cave median tick |
|---|---|---|
| `bbb49d84` (the 0.313.0 merge) | 156,583 ns | 212,000 ns |
| `64d80e7e7` (`main` before publish-path-allocations) | 194,416 ns | 218,709 ns |

That is +24% on the streamed scene and +3% on the cave. Against `74db414c0`
alone the streamed median is 161,042 ns, so the rise is +20.7%.

All figures were taken at a machine load of 3.2 to 3.8, so none of them is
idle-CPU evidence. The streamed scene's `dirtyPerTick` differs between the arms
(1.00 against 2.00), so the scene itself changed between them and part of the
rise may be a different workload, not slower code. 101 files under
`Sources/SimulationCore` differ between the two commits; the range has not been
bisected.

## Scope

- Use one `SimBenchmark` source on every arm (overlay the same
  `Sources/SimBenchmark` on each checkout) so the harness is not a variable.
- Bisect the range on an idle CPU. First decide whether the `dirtyPerTick`
  difference is a scene change (worldgen, streaming or rule changes that alter
  how much the scene touches) or a per-tick cost change at equal work; compare
  time per dirty chunk as well as time per tick.
- Name the commit or commits that move the figure and either fix the cost or
  record why the extra work is intended.

## Acceptance

- At least 3 alternating runs per arm (A, B, A, B, A, B), with the machine load
  recorded for each run.
- The Result names the commit or commits behind the change in the streamed
  median tick, with the before and after figures and `dirtyPerTick` for each.
- A regression over 10% is fixed, or accepted by the owner in writing in the
  Result; a figure inside 10% is recorded as noise with the run-to-run spread.
- `SimBenchmark --digest` is unchanged and no replay golden is re-recorded.
- The cave scene's median tick is reported alongside and is not worse than the
  `bbb49d84` arm by more than 10%.

## Out of scope

- Per-tick allocation work (`run-wrapper-per-tick-allocations`,
  `snapshot-dictionary-copy-floor`).
- Device timing; local Release numbers are not iPhone evidence.

## Result

The streamed `--snapshot-churn` median tick of the fixed tree is within 10% of
`bbb49d84`: paired ratio 1.025 (0.806-1.198) over 10 rounds, cave 1.058
(0.902-1.333). Both are recorded as noise with that spread and labelled
UNVERIFIED, because the ranges cross 1.10 and the machine was loaded. The goal
figure was already inside 10% before the fix (C/A 1.047, 0.692-1.822); the fix
is credited only with the instruction counts below. Figures in parentheses
after a ratio are the minimum and maximum of the per-round paired ratios; every
such range that crosses 1.10, here and below, is UNVERIFIED against the 10% line.

**Fix.** `StreamedCreatures.advance` no longer rebuilds the eligible-chunk list,
its sets and two creature-list copies on a settled tick. Behaviour is unchanged.
Two tests (new in this goal) run scripted population steps and run ticks twice
in one build, with the settled skip and with the full population pass forced,
and require equal hashes. Both sides use the new eviction check and the
`removeCreatures` early return, so the comparison does not cover those two. With
the skip condition deliberately broken, the steps comparison and four older
tests fail; the run-ticks comparison still passes. Against the code without the
fix, checked once: the 9 shipping `--digest` scenes were identical on
`d80297e41` and the 2 streamed overlay digests on `cbcb0507e`. No golden or
fingerprint was re-recorded.

**Arms.** A `bbb49d84`, B `64d80e7e7`, C `44d14e9aa` (branch point), D C plus the
fix. One `SimBenchmark` source overlaid on every arm, app retention.

| Median tick, ns (dirtyPerTick) | A | B | C | paired B/A | paired C/A |
|---|---|---|---|---|---|
| streamed, rounds r1-r10 | 271,312 (2.00) | 298,083 (1.00) | 315,208 (1.00) | 1.199 (0.759-2.443) | 1.047 (0.692-1.822) |
| cave, rounds r1-r10 | 403,646 (7.83) | 424,979 (7.62) | 481,146 (7.44) | 0.985 (0.758-2.236) | 1.022 (0.692-2.233) |

| Median tick, ns (dirtyPerTick) | A | D | paired D/A |
|---|---|---|---|
| streamed, rounds s1-s10 | 376,729 (2.00) | 388,084 (1.00) | 1.025 (0.806-1.198) |
| cave, rounds s1-s10 | 505,479 (7.83) | 527,896 (7.44) | 1.058 (0.902-1.333) |

Time per dirty chunk, ns: streamed r rounds A 135,656, B 298,083, C 315,208;
s rounds A 188,365, D 388,084. Cave r rounds A 51,551, B 55,772, C 64,670;
s rounds A 64,557, D 70,954. The streamed ratio looks like a 2x regression and
is not like for like: A's extra dirty chunk is (1,-6), away from the basin and
dirty even when idle. It stopped being dirty at `a83a5cd6e` (no churn figure
was measured for that commit), so the goal's
`dirtyPerTick` difference runs the other way round (A 2, later arms 1) and this
figure does not gate. The chunk's own cost was not isolated. The cave D/A
median was 1.170 (0.931-1.333) after the first 5 rounds and 1.058 after 10,
which shows how weak the clock figure is at this load.

**Commits** (3 alternating rounds per pair, before -> after; ratios of
instructions retired per tick are much less sensitive to load than the clock):

| Commit | Pour instructions per tick | Streamed churn median, ns | per dirty chunk, ns | dirtyPerTick |
|---|---|---|---|---|
| `f23592603` (inner `9325641a9`) | 2,444k -> 2,776k | 209,667 -> 234,833 (1.120, 1.062-1.147) | 104,834 -> 117,417 | 2 -> 2 |
| `82f123d78` | 2,386k -> 2,444k | 183,125 -> 188,166 (1.037, 0.733-1.093) | 91,563 -> 94,083 | 2 -> 2 |
| `3f97aaf91` | 2,370k -> 2,387k (idle +68k) | 190,083 -> 188,792 (1.024, 0.832-1.327) | 95,042 -> 94,396 | 2 -> 2 |
| `43487cae9` (after B, a saving) | 2,848k -> 2,601k | 415,208 -> 387,583 (0.898, 0.819-1.107) | same as per tick | 1 -> 1 |

The first three pairs ran at load 3.1-4.2, the last at load 37-41.

- `f23592603` is the main cause: it added creature stepping to the streamed
  run. Stepping the creatures is the feature and is intended. Its per-tick
  bookkeeping (about 96k instructions, measured on C) was not; the fix removes
  about 79k of it (D/C pour 0.969, idle 0.950, one worker 0.970).
- `82f123d78` (before streamed creatures) added the player's health with
  contact and fall damage, and builds the character's body cells each tick. Its
  removable share was not determined; that set belongs to
  `run-wrapper-per-tick-allocations`.
- `3f97aaf91` added buffer spares to the publish path. No rise in the
  churn median is resolvable. Its removable share was not determined.

**Diagnostics, not gates** (`SimBenchmark --tick-work`, D/A paired, s1-s10):

| Case | Instructions per tick | Median tick |
|---|---|---|
| streamed pour, shipping workers | 1.055 (1.048-1.074) | 1.011 (0.856-1.337) |
| streamed pour, 1 worker | 1.056 (1.051-1.061) | 1.123 (0.890-1.226) |
| streamed idle | 1.098 (1.091-1.105) | 1.143 (0.844-1.344) |
| cave, 4 workers | 1.074 (1.033-1.111) | 1.026 (0.809-1.400) |

The wall-clock medians for idle and one-worker pour are over 10%. They are for
the owner's information. The reason for changing code was the idle instruction
ratio C/A of 1.152 (1.150-1.160, rounds s1-s5).

**Load** (1-minute, at each churn run, read at the start of the A run and at the
end of the others; priority 31, no counted run invalid):

- r1-r10, A/B/C: 7.9/7.5/9.7, 7.3/8.1/7.6, 7.0/8.4/7.0, 25.3/24.5/24.7,
  23.9/24.0/24.0, 24.5/24.3/23.8, 5.7/5.6/5.4, 5.4/5.3/5.3, 5.2/4.8/5.1,
  4.8/6.9/8.9.
- s1-s5, A/B/C/D: 26.0/30.8/32.0/32.6, 35.0/34.9/35.1/35.2,
  42.4/38.6/37.7/40.3, 24.0/22.2/20.4/24.2, 19.4/18.5/17.3/16.6.
- s6-s10, A/D: 34.9/36.8, 36.7/36.3, 35.2/34.4, 33.8/32.9, 34.3/35.8.

**Not verified:** idle-CPU timing (the bisection ran under load and used
instruction counts instead); device timing; benchmarks of the fix on current
`main` (timings are on `44d14e9aa`; tests and digests were rerun on
`d80297e41`); the CPU model was not recorded. The app launch check failed: the
muted Debug app aborted twice at music start (AVFAudio `player did not see an
IO cycle`), an audio path this change does not touch; whether `main` does the
same was not checked. The Debug and iOS Simulator builds passed in
`checks.sh --quick`.

**Follow-ups.** `muted-launch-audio-no-io-cycle-abort` (the abort above) and
`creature-tick-material-closure-copy` (an unmeasured estimate of about 47k
instructions per tick, on a path the cave run shares). No showcase scenario: a
performance-only change.
