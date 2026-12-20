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
