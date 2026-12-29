---
id: replay-format-start-and-digest
title: Replay file records how its run started, its active chunks and state digests
status: todo
priority: 48
complexity: 6
track: infra
depends: [worker-snapshot-one-shots, replay-recorder-debug-toggle]
blocked-by: []
areas: [replay, simulation-worker]
runner: claude
group: input-controls-core
---

## Why

A replay file cannot say how its run started, which chunks were simulated, or
what state each tick produced, so playback could neither start the same run nor
show that it matched. This is what makes seeded reproducibility checkable
(PLAN.md decisions "Replay recording" and "Replay claim is narrow"; pillar 7,
scale and performance, for the cost of checking it).

## Scope

Format version 2 in `ReplayRecorder`, `ReplayPlayer` and the worker:

- The header adds the start kind (New Run, seed entry, Restart and Daily are a
  plain level-1 start; later level, sanctuary exit, loaded run, boss arena and
  mid-run file are each distinct), whether craft-anywhere was granted, and a
  `digestVersion`. A file started with `startTick > 0` is the mid-run kind.
- The input line is still written before the step, and adds the resolved active
  chunk rectangle whenever it changes. It depends on the drawable size, which
  no file holds today.
- An optional state line {tick, digest, position, health} is written after the
  step, plus one before the first input. A step that throws writes none.
  The digest is the run's session digest (`CaveRun.sessionDigest`,
  `StreamedRun.stateDigest`); position and health are recorded beside it
  because the digest does not cover them all.
- When the worker applies an action the file cannot carry (wand edit, purchase,
  perk, reroll, assemble, exit shaft, headless grants), the file ends at that
  tick with a logged reason. Saving does not change the run and does not end
  the file.
- The player refuses version 1 with `unsupportedVersion` and refuses a foreign
  `digestVersion`. No compatibility path.
- Measure the digest cost (a 1024x512 cave run and a 361-chunk streamed window
  hash millions of cells) and choose a cadence, or hash off the simulation
  thread with the same result. The format allows ticks without a digest.
- Update `docs/interfaces/host-and-input.md` and PLAN.md.
- Non-goals: playing a file in the app, any UI, the streamed start.

## Acceptance

- Golden bytes are re-recorded for version 2.
- Tests: version 1 and a foreign `digestVersion` are refused; each start kind
  writes its own header value; a window resize while recording writes a new
  chunk rectangle; a throwing step leaves the input line and no state line; an
  unrepresentable action ends the file at its tick with the reason logged.
- A run ends with the same digest whether it was recorded or not.
- `## Result` states the measured digest cost and the chosen cadence.
- Zero new warnings; replay-gate digests unchanged.
- No showcase scenario: recording changes nothing visible.
