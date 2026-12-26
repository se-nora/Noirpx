---
id: audio-cave-run-listening-pass
title: Listen to a Cave Run for audible artifacts
status: todo
priority: 36
complexity: 2
track: noita
depends: [audio-voice-steal-interrupt]
blocked-by: [nora-listening-session]
areas: [audio]
group: audio
runner: claude
---

## Why

The `audio` umbrella closed with its criterion "No audible artifacts at 60 Hz
tick" open: tests cover the audio logic, but nobody has listened to the game.
`PLAN.md` ("Bus ducking", "Music intensity") also lists zipper noise and the
balance of the intensity layer as not heard on a device.

Blocked on `nora-listening-session`: a person has to listen, and an agent
cannot. It waits for `audio-voice-steal-interrupt`, whose late sounds are a
known defect that would hide others.

## Scope

- The pass prepares a Release build of current `main`, the launch command with
  `--sound`, and a short checklist. Nora plays a Cave Run on the Mac with
  speakers or headphones and answers each line with "fine" or what she heard.
- Checklist:
  1. Explosions, several casts in a row, creature hurt and death: clicks,
     cut-offs, late or missing sounds.
  2. Water splashes and a steady fire: clicks or machine-gun repeats. The fire
     crackle: loop seam, level, and how it fades when the fire ends or the game
     is paused.
  3. A loud explosion over music: zipper noise or an unpleasant dip and
     recovery.
  4. Combat starting and ending: steps or imbalance in the music layer.
  5. Ambience beds and music in at least two biomes: loop seams, and clicks at
     the change of level.
  6. Walking and falling: pops, or the player's own sounds drifting to one side
     (known: `audio-listener-own-event-lag`).
  7. Moving each volume slider and mute while sound plays: clicks. After
     quitting and relaunching, the volumes are as she left them.
- Each artifact becomes its own goal, or a note on the existing goal that
  covers it.
- Out of scope: fixing anything here, loudness taste
  (`audio-sfx-loudness-balance`), the Streamed Run, the sandbox and a physical
  iPhone.

## Acceptance

- The Result records the app version, the Mac's output device, the date and
  Nora's answer to each checklist line. A line she did not check is listed as
  not heard, never as fine.
- Every reported artifact names a goal id, new or existing.
- The "have not been heard on a device" notes in `PLAN.md` ("Bus ducking",
  "Music intensity") are replaced by what was heard on the Mac, or stay when
  their line was not checked. The iPhone stays listed as not heard.
- No app, simulation, test or asset change.

No showcase scenario: a manual check without a behavior change.

## Result
