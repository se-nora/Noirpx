---
id: snapshot-dictionary-copy-floor
title: Remove the per-tick copy of the snapshot chunk dictionary
status: inprogress
priority: 60
complexity: 5
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

After the publish-path work, the one remaining in-scope allocation on the
streamed scene is a copy of the `all` dictionary each tick: 32,896 B for 204
chunks, about 42% of the 78,805 B per tick measured at app retention.

Retention keeps snapshots N and N-1 alive while N+1 is built, so the first
changed entry written in a tick finds the dictionary storage shared and copies
it once. A build that changes no entry never copies it.

Removing the copy needs one of:

- a class box (or a persistent structure) behind `IncrementalChunks.all` in
  `Sources/SimulationCore/Session/SimulationSnapshot.swift`, whose contract
  stays as it is: digest, equality, `fullChunks` order and `chunk(at:)`;
- a dictionary ring that does not block spare reuse.

PLAN.md records the alternatives already rejected for the assembly cache (a
generation or tick stamp per value or per box, a process-wide atomic counter, a
per-table identity token, copy-on-divergence of the box, a cross-thread buffer
pool, a new representation of `all`); a design here must not reintroduce them
and must say how it differs.

This goal is optional and low priority.

## Scope

- Measure the floor first: the copy per tick and its share of the streamed and
  cave totals with `SimBenchmark --snapshot-attribution`.
- Pick the design that keeps every published snapshot immutable and equal
  buffer identities implying equal content, and implement it, or show with
  measurements why no design can remove the copy without a cost elsewhere that
  outweighs it.
- Lower `SceneKind.allBytesPerTickBudget` in
  `Sources/SimBenchmark/SnapshotChurnBenchmark.swift` to 110% of the new
  measured values.

## Acceptance

- The per-tick dictionary copy is gone from the streamed scene's attribution, or
  the Result gives the measured reason it cannot be removed.
- The determinism and digest tests pass unedited; `scripts/replay-gate.sh` and
  `scripts/phased-replay-gate.sh` pass with no golden re-recorded;
  `SimBenchmark --digest` matches `main`.
- A held snapshot is unchanged after later ticks (existing immutability tests
  pass unedited).
- The budgets are lowered to 110% of the new values and
  `SimBenchmark --snapshot-churn` passes.
- `SimBenchmark --phased` P50 tick is not worse than `main` on any scene (local
  Release numbers, recorded in the Result).

## Out of scope

- Allocations inside `Simulation.advance` and the run wrappers
  (`run-wrapper-per-tick-allocations`).
- Changes to the snapshot digest or the save format.

## Result

The per-tick copy of the snapshot chunk dictionary is gone. `IncrementalChunks`
now reads its entries from a class-boxed `SnapshotChunkTable`
(`Sources/SimulationCore/Session/SnapshotChunkTable.swift`), and `SnapshotCache`
keeps a ring of up to three of them: the table last published plus two spares.
A table that a snapshot, a front/back/held reference or another simulation copy
still holds is never written. `Simulation.snapshot` updates a uniquely owned
current table in place, republishes a held table when no entry changed, and
otherwise writes a spare (`Simulation.advance` clears free spares at its start
so they hold no chunk objects). When every table is held it copies the previous
entries once. Digest, equality,
`fullChunks` order and `chunk(at:)` are unchanged. PLAN.md (Decision
`publish-path-allocations`, "Snapshot chunk tables") and
`docs/interfaces/snapshots-digest.md` describe the design and how it differs
from the rejected alternatives.

Measured locally on 2026-12-21, before the branch was rebased onto the newer
`main` (Release, interleaved A/B of the unchanged and changed binaries, 3 pairs
unless noted; not iPhone evidence). On the rebased tree (2026-12-24)
`--snapshot-churn` passes with `allBytesPerTick` 46,675 streamed app (about 800 B
above the figure below, so the budget leaves about 8% headroom there) and 136,958
cave app; all 9 `--digest` lines still equal the saved baseline and both replay
gates pass. `--snapshot-attribution` and the phased timing were not rerun there.

- Streamed scene, app retention: `allBytesPerTick` 78,748-78,762 to
  45,856-45,876 (down about 32,890 B; the 32,896 B entry is gone from
  `--snapshot-attribution`, `phase=advance` allocations per tick 262.88 to
  258.13).
- Cave scene, app retention: 138,056-138,082 to 136,934-136,978 (no copy there
  to remove). Chunk-array allocations per tick and allocations per dirty chunk
  are identical to baseline.
- Stress retention: cave median 215,169 against 216,189 allowed; streamed
  147,553 against 176,376.
- Churn timing (3 runs each, median of the changed binary against the
  baseline): streamed app 193,375 against 179,959 (+7.5%), streamed stress
  194,500 against 187,750 (+3.6%); every changed median lies within the
  baseline's own min-max range, so this is noise-level and not proven either
  way.
- Digest: all 9 `SCENE= ... DIGEST=` lines of `SimBenchmark --digest` equal
  `main`; `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass with
  no golden re-recorded; the determinism, digest and immutability tests pass
  unedited. Only `Tests/skip-list.tsv` (one line) and the new
  `SnapshotTableRetentionTests.swift` (13 tests: held snapshots stay immutable
  across the ring, unheld builds update in place, a held clean build republishes
  the held table, three tables cycle under app retention, two alternate when only
  the last snapshot is held, free spares are emptied at advance start, released
  spares drop stale keys after a live-set change, a new table when all are held
  and the chunk count changes, the reader-thread case, copies in A/B/A order)
  changed under `Tests/`.
- Budgets: `SceneKind.allBytesPerTickBudget` streamed 86,684 to 50,463 (110% of
  the 45,876 maximum). The cave budget stays 142,452: 110% of the new cave
  maximum would be 150,676, which would raise it, so it is not changed; the
  current runs are 136,918 against it (`--snapshot-churn` exit 0).
- Phased P50 (`SimBenchmark --phased`, local and noisy), pooled over 16 runs of
  the changed binary and 17 of the baseline: 13 of 15 scene/worker rows have a
  median ratio of 1.10 or less and within 5% plus 50 us. Two rows exceed that:
  `fire_oil_burn` with four workers 48,585 us against 43,447 us (1.118; ranges
  38,205-100,777 and 38,244-89,207) and `sand_avalanche` with two workers
  5,032 us against 4,654 us (1.081; ranges 3,648-12,690 and 3,929-13,614).
  Read as noise, not as a slowdown: the timed region of those scenes is
  `Simulation.advance` alone (the snapshot build is timed separately), where the
  change adds two nil checks per tick; instruction counts (whole run, 11 runs
  of each binary) equal the baseline within 0.01% on the two rows above and
  within 0.16% on every row; and a control batch (4 runs each) with two builds
  of the unchanged source put their `fire_oil_burn` four-worker medians at
  43,496 and 61,794 us, further apart than either is from the changed binary
  (49,354 us). A real difference below that spread cannot be ruled out on this
  machine.

  | Scene | Workers | Changed / baseline median P50 us | Ratio |
  | --- | --- | --- | --- |
  | cave_run_512x256 | 1 / 2 / 4 | 888/915, 601/622, 517/470 | 0.970, 0.966, 1.100 |
  | fire_oil_burn | 1 / 2 / 4 | 104,651/100,510, 62,482/62,472, 48,585/43,447 | 1.041, 1.000, 1.118 |
  | idle_cave | 1 / 2 / 4 | 307/307, 245/248, 243/239 | 0.998, 0.986, 1.015 |
  | sand_avalanche | 1 / 2 / 4 | 7,046/7,347, 5,032/4,654, 3,972/4,493 | 0.959, 1.081, 0.884 |
  | water_oil_pool | 1 / 2 / 4 | 100,983/104,291, 61,592/61,058, 43,474/45,540 | 0.968, 1.009, 0.955 |
- Checks on the rebased tree: `NOIRPX_WARNING_GATE=1 scripts/checks.sh
  <worktree> --quick` exit 0 (4,602 XCTest passed, 52 skipped; 65 Swift Testing
  passed; no new warnings). Code review approved the implementation on
  2026-12-21 (before the rebase); a second review on 2026-12-24 found no new
  reader or writer on the rebased `main` that the ring misses and asked for one
  of the added tests to be fixed; after that fix and a two-file documentation
  correction the review approved the tree as delivered (2026-12-24).
  `merge-goal.sh` runs the delivery checks.

Showcase scenario: none; a pure performance change with no visible or
behavioral effect (exempt in AGENTS.md).
QA skipped: the only area is sim-engine, the diff touches no `AppleHost/`,
`Noirpx.xcodeproj/`, `Sources/GamePresentation/` or `.metal` file, and review
plus test evidence cover every criterion. No visual check was required
(`goalq.py visual-required`: not required).

Unverified: ThreadSanitizer was not run; the reader-thread test and a
release-only meter test pair stand in for it. Timing numbers are local, not
iPhone evidence. The phased timing cannot resolve differences of about 10% on
this machine (see above). `Goals/Todo/run-wrapper-per-tick-allocations.md` still quotes the old
streamed budget of 86,684; it belongs to another goal and was left alone.
