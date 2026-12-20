---
id: streamed-save-heavy-dig-cost
title: Measure a heavily dug streamed save and read slot files off the main thread
status: inprogress
priority: 20
complexity: 4
track: perf
depends: [streamed-run-save-slots]
blocked-by: []
areas: [persistence-io, app-host, streaming]
group: world-streaming-modified-chunk-persistence
runner: claude
---

## Why
The streamed save size cap is 278 MB, yet only a 4-cell dig was measured; the
slot file is read on the main thread before the worker decodes it, so a large
save can stall a frame or longer. Serves PLAN.md pillar 4 (Descent and run
structure).

## Scope
- A Release-tier host test or benchmark that digs a fixed, deterministic large
  pattern (for example every resident chunk of a 2,048-deep corridor descent)
  and reports encoded byte count, encode time, decode time and file read time
  on the worker thread.
- `AppleHost/GameModel.swift`: move the slot file read in run loading off the
  main thread (worker or background queue, result handed to the existing load
  command), keeping the error mapping and the run-generation gate unchanged.

## Acceptance
- The Result reports bytes, encode, decode and read time (median of 3) for the
  fixed heavy-dig run on Apple silicon, labelled not iPhone evidence.
- A host test shows `GameModel`'s run loading returns without reading the slot
  file on the main thread (for example an injected slow store whose read
  asserts it is not on the main thread).
- The existing `StreamedRunSaveSlotHostTests` and `GameModelTitleScreenTests`
  stay green unmodified.
- `docs/interfaces/save-format.md` records the measured size per dug chunk, and
  the main-thread-read limit is removed from the docs that state it (check
  `docs/interfaces/world-streaming.md` "Known limits").
- Showcase scenario: exempt (performance and load flow).

## Result
Slot files are no longer read on the main thread. `GameModel.loadRun` opens the
slot (`SaveStore.openPayload`: same prechecks and errors, 24-byte header and
sidecar only) and hands the open `SlotPayload` to the worker through
`SimulationCommand.loadRunFromSlot`; the worker reads the payload and runs the
unchanged load body. Error mapping and the run-generation gate are unchanged.
Corrupted-slot marks now compare file identity instead of bytes, so no payload
is read or compared on main. Accepted tradeoff: rewriting a marked slot with
identical bytes, or a chmod or touch, clears the mark.

Heavy-dig benchmark (`Tests/SimulationCoreTests/StreamedSaveHeavyDigBenchmark.swift`,
env-gated `NOIRPX_BENCHMARK=1`; Apple silicon, Release, warm cache, median of 3,
measured in a package benchmark, not on the app's worker thread; **not iPhone
evidence**):

`STREAMED-SAVE-HEAVY-DIG dugChunks=1536 encodedBytes=6333937 bytesPerDugChunk=4123.7 encodeMs=[33.1,32.2,32.1] encodeMedianMs=32.2 decodeMs=[36.5,30.1,29.9] decodeMedianMs=30.1 readMs=[0.9,0.7,0.5] readMedianMs=0.7 decodeWorkers=2 cache=warm build=release (not iPhone evidence)`

6.3 MB, about 2.3% of the 278,710,402-byte cap, about 4.1 KB per dug chunk
(recorded in `docs/interfaces/save-format.md` "Measured size"; the
main-thread-read limit is gone from `world-streaming.md` "Known limits").
Host test: `RunLoadOffMainHostTests.testLoadRunReturnsBeforeTheWorkerReadsTheSlot`
(gated read observer; the read runs off main). `StreamedRunSaveSlotHostTests`
and `GameModelTitleScreenTests` are unmodified and were green in the focused
Release host run (154 tests).

Showcase scenario: exempt (performance and load flow). QA skipped: no (QA ran,
ACCEPT WITH LIMITS). Visual check: UNVERIFIED (headless Save & Quit then
Continue resumed the run at the same position per the host state log; the title
capture does not show Continue enabled and the resumed capture has no position
overlay; the damaged-slot screen cannot be driven headless).

Unverified: iPhone; cold file cache (benchmark is warm); peak memory of the
payload-sized allocation on the worker; behaviour near the 278 MB cap (only
6.3 MB measured); the 24-byte header, sidecar and stat that still run on main
(cost not measured); an independent re-run of the benchmark before delivery
(`merge-goal.sh --checks full` runs it); the root-only skipped branch of
`SlotPayloadTests`; the 154-test host run predates the last comment and doc
edits.

Follow-ups: measure the main-thread open and the worker peak memory on a save
near the cap, and a cold-cache read; make the damaged-slot screen reachable
headless.
