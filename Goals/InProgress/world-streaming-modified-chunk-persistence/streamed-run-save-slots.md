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

## Result

The three save slots now hold a streamed run as well as a Cave Run. A streamed
save writes an NRSW format 2 file (`StreamedRunCodec`, which includes the
character's health, outcome and damage causes) and a sidecar whose `runKind` is
`streamed`. Cave saves stay byte-identical NRSV, and their sidecar has no
`runKind`. When a slot is loaded from the title Continue row, its run kind and
the character's health are restored. Restart and New Run keep the streamed kind
and start at full health. A damaged file (bad vitals included) or one from
another terrain version is refused with the existing messages, and the run on
screen is kept. A format 1 streamed file reads as "save is from another game
version", is not marked damaged and keeps its files. An unknown `runKind`, or a
streamed file over its size cap (278,698,109 bytes, the codec's largest
encoding), lists as corrupted and never starts a run. A save refused because
queued brush work is over the cost limit shows "Save failed: resume a moment,
then retry" and keeps the run. A save of a dead streamed run is refused with
"Save failed: Run has ended" before anything is encoded, so the slot keeps its
earlier save byte for byte.

Measurement (Release build, AppleHostTests A1, Apple silicon Mac, not iPhone
evidence): the measured run is only lightly dug (4 cells dug, one chunk
evicted). Its encoded format 2 save is 11,269 bytes, and one logged run took
34.4 ms. The test pumps a never-started worker, so this was timed on the test's
thread, not the app's worker thread. The size and stall time of a
heavily dug save, including the main-thread file read, are not measured.
Follow-up: `streamed-save-heavy-dig-cost`.

Known limits (format 2):
- Creatures are not saved. A loaded run rebuilds them from the spawn plan, so
  killed creatures return, wounded ones are whole, and one can reappear right
  beside the player. Follow-ups: `streamed-killed-record-save`,
  `streamed-load-spawn-clearance`.
- "Resumes like an uninterrupted run" is checked on the simulation snapshot
  digest (`snapshot.digest`, what the spec names), not on `stateDigest`, which
  also covers the creature population. Chunk stores match at load; character,
  tick and vitals match at load and over the following 60 ticks.
- A save replaces the data file before the sidecar. A failure between the two
  loses the slot's earlier save and lists the slot as corrupted. The write order
  is unchanged from before this goal.
- Projectiles, debris and explosions in flight are not saved.
- The wand is not saved; a loaded run gets the seed's starting wand back.
  Follow-up: `streamed-save-wand-state`.
- The streamed HUD still shows full health, also after loading a hurt run,
  and a dead character stands frozen. That is the host side of the vitals,
  owned by `streamed-run-vitals-host`.
- A dead run cannot be saved. A hand-crafted dead NRSW file still decodes and
  loads as a dead, frozen run.
- The explored map, rigid bodies and a checksum are not stored. A damaged
  payload is caught by structural decoding, not by a checksum.
- A save while queued brush work is over the cost limit is refused; the
  player resumes and retries.
- The slot file is read on the main thread before the worker decodes it. The
  worst case is the 278,698,109-byte streamed cap; this is recorded, not
  changed.

Showcase scenario: exempt. Neither the simulation nor any visual rule changes;
the new slot-row entry is covered by the UI catalog
(`slot-picker-load-streamed`).

Release screenshots of the current code were taken headless with isolated saves
(`build/launch/save-slots-2/`, not committed): pause menu in a streamed run,
empty pause save picker, title screen after Save & Quit, Continue picker with
the streamed row (depth 71), and the run after loading it (same position and
depth; saved at tick 125 and continuing from there, the capture shows tick
336). The check is recorded as UNVERIFIED because
re-rendering the UI catalog picture was denied by the loop's permissions; the
last render of `slot-picker-load-streamed` predates the rebase, the HUD sources
are unchanged since, and `UICatalogTests` passes.

Unverified:
- Not driven on screen, covered by host tests only: the load-failure message
  for a damaged, other-terrain or format 1 streamed save (corrupting the file
  from the loop's shell is denied), the refused save with queued brush work,
  and the refused save of a dead run.
- Dug cells and lost health surviving a load were not shown on screen (host
  tests only; the HUD does not show streamed health yet).
- Size and stall time of a heavily dug save, including the main-thread file
  read: not measured.
- Physical iPhone: not tested.
- The full check set, which runs in `merge-goal.sh`.
