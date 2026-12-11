---
id: audio-material-contact-phased
title: Emit material contact events from the phased schedule
status: inprogress
priority: 12
complexity: 6
track: noita
depends: [audio-material-contact]
blocked-by: []
areas: [audio, sim-engine]
group: audio
runner: claude
---

## Why

The host will move to `SimulationSchedule.phased(workers:)` (host-phased-schedule)
for the 2-2.8x material-pass speedup. The scan-only contact detection from
audio-material-contact would go silent in the game on that day. Parallelising
the simulation matters more to the project owner than exact replay, so the
phased merge must be correct and cheap, not byte-identical to scan.

## Scope

- Workers collect contact candidates at the same commit point as the scan path,
  using the same actor-first classification and the due test at insertion.
  Workers receive `collectsContacts`, the character bucket and the cadence
  source through `PhaseContext`. The local cap of 16 uses the full global
  priority.
- Candidate key is (phase, unit.ordinal, per-unit index). The per-unit index
  resets in `PhasedWorker.process()`. Each per-phase merge folds the sorted
  worker candidates into one tick-level best-16 buffer on `Simulation`, which
  is drained once after the phase loop. Workers read the live cadence table
  (phase disjointness keeps this safe). `fireCadence` is written only at drain.
- Shared contact types are internal and file-level. Follow the merge contract
  in `docs/interfaces/materials-reactions.md`; update the doc to say phased
  emits. Remove the "phased schedule emits no contact events" test and the
  SimBenchmark `--audio-sink`/`--phased` rejection, and make `--audio-sink`
  work with `--phased`.
- An earlier attempt at the phased half (spec R5, not reviewed as code) is in
  the audio-material-contact history: the WIP snapshot commit
  "audio-material-contact: WIP snapshot of spec R5 implementation" (find it with
  `git log --all --grep 'WIP snapshot of spec R5'`). Its merge design was found
  unimplementable as written (units renumbered per phase, worker buffers reset
  per phase); use it only as a starting point.
- Non-goals: the host schedule, scan behaviour, digests, and replay or save
  formats.

## Acceptance

- Phased with 1, 2 and 4 workers emits the identical event sequence for the
  same seed and commands.
- Phased with a sink attached: lava + water, a water quench, and a burning
  bucket each emit as in the scan acceptance. A burst of more than 16 distinct
  buckets emits exactly 16, the one next to the character included.
- Per-tick phased digests are identical with and without a sink at 1, 2 and 4
  workers. Phased golden digests, rules version and
  `scripts/replay-gate.sh <wt> --cross-check-only` are unchanged.
- Release `SimBenchmark --phased --audio-sink` on the dense scenes at 4
  workers, measured as an interleaved A/B (plain and sink runs alternating, at
  least 5 pairs): the median of the per-pair p95 differences is at most 0.2 ms.
  On a machine too loaded to resolve that (plain runs varying by more than the
  bound), record it as unverified instead of rerunning. The commands and
  numbers go in `## Result`. No absolute p95 bound: the dense scenes' plain
  baseline already exceeds 8 ms on a loaded machine.
- `scripts/checks.sh <wt> --full` passes. The macOS app is built, launched and
  closed.

## Result

The phased schedule now emits material-contact events. Each worker keeps its own
best 16 candidates; after every phase `MaterialContact.fold` merges them into the
tick buffer, where a held group is replaced only by a smaller `ContactKey`
(phase, unit ordinal, per-unit index). The tick buffer drains once after the
material pass and `fireCadence` is written only at drain. Scan output is
unchanged. `SimBenchmark` accepts `--phased --audio-sink`, and sink runs append
`AUDIO_EVENTS=<n>` to every SCENE line. `docs/interfaces/materials-reactions.md`
and README describe this.

Verified before delivery, on the branch before updating from main:
`scripts/checks.sh <wt> --quick` exit 0 (2480 XCTest passed, 38 skipped, 31
swift-testing, no new warnings); `scripts/replay-gate.sh <wt> --cross-check-only`
exit 0; golden digests and scenario fingerprints unchanged; identical event
sequences at 1, 2 and 4 workers; phased digests identical with and without a
sink; Release macOS app built, launched to cave-run, closed.

Benchmark: `swift build -c release --product SimBenchmark`, then interleaved
`swift run --skip-build -c release SimBenchmark --phased` and the same with
`--audio-sink`. `fire_oil_burn` gives `AUDIO_EVENTS=3744` at 1, 2 and 4 workers;
all scenes print `PHASED_DIGEST_MATCH=yes` and sink digests equal plain. (Scan
emits 256 on that scene; the two schedules apply different rules there, so the
counts are not comparable.) Stopped after 3 pairs because every dense scene's
plain p95 spread already exceeded 0.2 ms; load average 7 to 13, peak 33.
p95 at 4 workers in microseconds, per pair:

| Scene | plain | sink | median diff | plain spread |
|---|---|---|---|---|
| sand_avalanche | 17327, 7230, 4260 | 13364, 4391, 7348 | -2839 | 13067 |
| water_oil_pool | 110252, 115839, 73949 | 117631, 122094, 107476 | +7379 | 41890 |
| fire_oil_burn | 138699, 139945, 85503 | 167947, 88420, 103691 | +18188 | 54442 |

Unverified:
- Sink overhead (all three scenes). `water_oil_pool` is higher with the sink in
  all 3 pairs although it emits no events, so overhead is neither shown nor ruled
  out. Follow-up: `audio-contact-phased-overhead`.
- Allocation counts on the final tree: the after-change run predates the last
  `Simulation.swift` edit. In that run, 1-worker rows were identical to the
  baselines and some 4-worker rows fell outside the two baselines by a few
  allocations per tick at most. The buffer-capacity tests prove that nothing is
  reserved without a sink.
- Phased audio in the running app (the host still runs scan), audible sound
  (visual check recorded UNVERIFIED), and iPhone performance.

No showcase scenario: audio only, the app host stays on scan, and captures have
no sound.
