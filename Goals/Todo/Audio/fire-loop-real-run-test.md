---
id: fire-loop-real-run-test
title: Test the fire loop through a real run
status: todo
priority: 45
complexity: 4
track: noita
depends: [audio-fire-crackle-loop]
blocked-by: []
areas: [audio, host]
group: audio
runner: claude
---

## Why

`FireLoopTests` sends fire contacts by hand and shows pause and run end only in
parts. A change to fire contacts, the worker's audio sink or its pause handling
could leave the crackle silent, or running after a pause, with every test green.
An uncommitted attempt saw the loop start, stop on pause and restart on resume,
but failed because it counted every material contact sound as an ignite.

## Scope

- `AppleHostTests` only, no production change.
- Drive a `SimulationWorker` Cave Run with a tray of burning pitch beside the
  character and a `.skipped` `AudioEngine` as its playback, one fire loop step
  per pumped tick.
- Write a viewport (`worker.writeViewport`), or only chunk (0, 0) is simulated
  and the pitch never burns.
- Count ignites by the resolved key `impact-fire`, not by the `materialContact`
  sound id.
- Check for the audio device only after the first contact, because the engine
  starts with the first sound.
- Out of scope: app, simulation and asset changes.

## Acceptance

- Burning pitch in a real run gives exactly one "fire loop start" and one
  `impact-fire` one-shot while it burns.
- Pausing the worker ends the loop within 120 steps while the fire still burns,
  and it stays off; resuming starts it again.
- Ending the run through the host's own path (death or leaving the run) ends the
  loop within 120 steps, with no later start.
- The test waits on no wall clock and passes three times in a row; it skips only
  without an audio output device.

No showcase scenario: tests only.

## Result
