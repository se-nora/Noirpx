---
id: audio-fire-crackle-loop
title: Loop a fire crackle while fire burns nearby
status: inprogress
priority: 38
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [audio, host, assets]
group: audio
runner: claude
---

## Why

Burning fire repeats the short ignite whoosh (`impact-fire` plays
`material/ignite`), so a steady fire sounds like repeated ignitions. Two
recorded crackle loops (`Assets/audio/sfx/material/fire_1.m4a`, `fire_2.m4a`)
are not in the app.

## Scope

- `scripts/bundle-sfx-assets.sh`: bundle one `material/fire` take with its loop
  region and gain into an optional manifest section, parsed by `SoundCatalog`
  the way the optional stinger section is.
- `AppleHost/AudioEngine.swift`: one loop player under the SFX mixer, built like
  the ambience bed (`applyAmbienceBed`, `openBed`, `startBedIfLoaded`,
  `MusicStream`), so the take is streamed and not decoded whole.
- A fire contact is a drained item that resolves to `impact-fire` and is
  audible at the listener: its level from distance, occlusion and intensity is
  above 0. That level is kept apart from the SFX volume, which
  `PendingItem.volume` already contains, so a mute does not look like the end
  of the fire and the volume is not applied twice.
- `drainPending` handles a fire contact for the loop before
  `passesRetriggerCooldown`, whose 45-tick window per 16x16 bucket would
  otherwise hide most contacts of a steady fire:
  - every fire contact refreshes the hold, including one the cooldown drops;
  - a fire contact starts the loop when none is live, even when the cooldown
    drops its ignite sound;
  - the cooldown gates only the ignite one-shot, which plays only for a contact
    that starts the loop. While the loop lives, fire contacts play no ignite.
- Gain and pan follow the loudest fire contact of the drained batch, moved in
  steps so that neither jumps.
- Stop: 90 steps of the shared 1/60 s step chain (`scheduleStepTick`,
  `runStepTick`) after the last fire contact, then a short fade. A live loop
  keeps the chain running (`stepTickerWantsToRun`). A burning bucket may wait 30
  simulation ticks between events
  (`testPhasedBurningCadenceStaysWithinTenToThirtyTicks`), while the hold counts
  host steps, so 90 steps bridge that wait down to a third of full simulation
  speed; below that the loop may stop and start again. The docs state this
  limit.
- A fire contact during the fade cancels the fade, keeps the same loop and
  plays no ignite.
- Pause and run end stop the contacts, so the same hold ends the loop. An
  interruption and an engine restart close it at once; the next fire contact
  starts it again.
- The step chain runs only in `.real`. A test seam advances the hold and the
  fade by a number of steps in `.skipped`, like
  `advanceBusDuckerForTesting(steps:)`.
- `.deterministic` renders no loop, as with beds, and keeps its present ignite
  sounds.
- When the loop section is absent, or its file is missing, cannot be opened or
  is shorter than its loop region, the loop stays off and fire plays the ignite
  sound under the cooldown.
- Out of scope: new simulation events, more than one loop voice, water flow and
  lava loops.

## Acceptance

- One bucket burning at a 10, a 20 and a 30 tick cadence, sent through `play`
  and the drain with the hold advanced one step per tick, gives exactly one loop
  start and one ignite sound at each cadence; tested.
- A contact whose ignite the cooldown drops still starts the loop when none is
  live; tested.
- A contact the cooldown drops refreshes the hold: after the loop starts,
  advance 80 steps, send a contact inside the 45-tick window, advance 80 more,
  and the loop is still live; tested.
- Contacts from many buckets keep exactly one loop voice, and the loop stops
  within the documented number of steps after the last contact; tested through
  the step seam in `.skipped`.
- Tests show it stops on pause, run end and interruption, and does not resume
  by itself after an interruption or an engine restart.
- SFX volume, master volume and mute apply to a loop that is already playing;
  unmuting while the fire still burns brings it back; tested.
- When the loop section is absent, or its file is missing, cannot be opened or
  is shorter than its loop region, the loop stays off and fire plays the ignite
  sound under the cooldown; tested.
- An invalid loop entry in the manifest rejects the whole document, as an
  invalid stinger entry does; tested.
- No simulation source changes; `Tests/ScenarioFingerprints` is unchanged.
- `docs/sfx-plan.md` and `docs/interfaces/host-and-input.md` describe the loop,
  its hold, its fade in steps and the slow-simulation limit.
- Heard once with `--sound`; the Result says what was heard, or that nobody
  listened.

## Result
