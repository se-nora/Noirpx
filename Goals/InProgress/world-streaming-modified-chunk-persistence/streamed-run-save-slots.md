---
id: streamed-run-save-slots
title: Save & Quit and Continue for a streamed run
status: inprogress
priority: 19
complexity: 5
track: noita
depends: [streamed-world-save-codec, save-load-game-model, save-slots-ui-pause, save-slots-ui-title, world-streaming-title-entry]
blocked-by: []
areas: [persistence-io, app-host, host, simulation-worker, ui, streaming]
group: world-streaming-modified-chunk-persistence
runner: claude
---

## Why
Save & Quit in a streamed run reports that no run is active: the worker's
save command only handles a Cave Run, and the save slots know one kind of run.
A player who starts a Streamed Run from the title screen loses it on quit.
With a streamed save encoding available, the app's existing slots can carry
it. Serves PLAN.md pillar 4 (Descent and run
structure).

## Scope
- `AppleHost/SimulationWorker.swift`: the save command encodes the active
  streamed run with `streamed-world-save-codec`; a load command starts a
  streamed run from decoded data and publishes its first bundle.
- `Sources/GamePersistence` (`SaveStore`, `SaveSlotMetadata`): a slot records
  which kind of run it holds and, for a streamed run, the depth reached; a
  slot of an unknown kind is shown as unreadable, not loaded.
- `AppleHost/GameModel.swift` and the pause and title slot screens: Save &
  Quit works in a streamed run; Continue and slot load start the streamed run;
  a decode error shows the existing load-failure message and leaves the slot
  untouched.
- `Sources/HUDRender/UICatalog.swift`: an entry for a slot row that holds a
  streamed run.
- Docs: `docs/interfaces/world-streaming.md` ("Streamed run in the app") and
  `docs/interfaces/save-format.md`.
- Non-goals: autosave during a streamed run, the save format itself, Cave Run
  save behaviour, cloud sync.

## Acceptance
- A host test: start a streamed run, dig, move until the dug chunk is evicted,
  Save & Quit, load the slot; the published character position, tick and the
  dug cells equal the state before saving, and the state digest after K more
  ticks equals an uninterrupted run's.
- Tests: slot metadata round-trips the run kind and depth; a Cave Run slot
  still loads a Cave Run with unchanged bytes; a streamed slot with a corrupt
  payload and one with another terrain version each give the load-failure
  state and keep the file.
- A test: Save & Quit while the queued brush strokes exceed their cost limit
  (the encoder refuses the save) either retries on the next tick or shows the
  player a failure message and keeps the run; the run is never lost silently.
- The Result records the known limit: projectiles, debris and explosions in
  flight are not saved.
- `HUDRender --catalog <dir>` renders the new slot-row entry.
- Release screenshots of the pause slot screen in a streamed run and of the
  title Continue row for a streamed save, recorded with `goalq.py visual`.
- Showcase scenario: exempt (save and load flow; no simulation or rendering
  behaviour changes); the Result says so.
