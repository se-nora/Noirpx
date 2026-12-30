---
id: streamed-run-sound-effects
title: Play simulation sound effects in the Streamed Run
status: todo
priority: 30
complexity: 6
track: noita
depends: []
blocked-by: []
areas: [sim-rules, sim-engine, audio, host, app-host, simulation-worker, benchmarks]
group: audio
runner: claude
---

## Why

A Streamed Run is silent during play: explosions, casts, creatures, material
contacts and the player's own injuries make no sound. The simulation already
emits most of these events, but the worker installs the audio sink only on a
`CaveRun`.

## Scope

- `StreamedWorld` (`Sources/SimulationCore/Session/StreamedWorld.swift`): a
  public `setAudioPlayback(_:)` that sets `simulation.audioPlayback`, and an
  optional `characterPosition` on the priority-driven
  `advance(focus:visible:priorities:)`, passed to `Simulation.advance`. It only
  ranks material contacts.
- `StreamedRun` (`Sources/SimulationCore/Session/StreamedRun.swift`): a
  `setAudioPlayback(_:)` that forwards to the world and emits no ambient bed.
  `advance(input:residency:)` passes the moved body position, the one it
  already uses for `ownerBodyCells`. The Cave Run passes the position before
  the move; the streamed run steps its body first, so it has the newer one.
- Player hurt and death in `StreamedRun.advance`, by Cave Run's rule
  (`CaveRun.changeVitals`, `flushPlayerAudio`): one hurt when the shown health
  dropped, at most once per `CaveRun.hurtAudioSpacingTicks`; a death plays the
  death sound and drops the hurt. Compare before the sanctuary heal, which
  would hide the damage. The last-hurt tick is presentation only: not saved,
  not in `stateDigest`. Move the rule (spacing, and a death dropping the hurt)
  out of `CaveRun` into one shared type that both runs use; do not write it a
  second time. It stays out of `PlayerVitals`, which knows nothing about audio.
- `SimulationWorker.installStreamedRun` sets the sink before it stores the run.
  New, restarted and loaded streamed runs all pass through it.
- `SimBenchmark` accepts `--audio-sink` with `--streaming-priority`
  (`Sources/SimBenchmark/CommandLineMode.swift`,
  `StreamingPriorityBenchmark.swift`), installs `CountingAudioPlayback` on the
  `StreamedWorld` and prints the event count. The figure covers the world and
  creature tick, not `StreamedRun`. `--streaming` and `--incremental` still
  reject the flag. The tests that pin the exclusive flag
  (`StreamingPriorityBenchmarkTests`, `SimBenchmarkCommandLineModeTests`), the
  usage text in `main.swift`, `README.md` and
  `docs/interfaces/world-streaming.md` follow.
- Out of scope: music, beds and stingers (`streamed-run-music-and-beds`), live
  occlusion for streamed runs, any sandbox sound effect, new sounds.

## Acceptance

- With a recording sink, a streamed run delivers explosion, spell cast, spell
  hit, material contact, creature hurt, creature death, player hurt and player
  death events; one test per event. The spell hit is a spell that hits a
  creature.
- Host tests show that a new, a restarted and a loaded streamed run each
  deliver events to the worker's sink.
- Player hurt spacing, death dropping the hurt, a hurt in the tick that heals
  in an unused sanctuary, and no event after death are tested.
- State digests and save bytes are identical with and without a sink;
  `Tests/ScenarioFingerprints` is unchanged; the NRSW format is unchanged.
- No ambient bed event comes from a streamed run.
- `.build/release/SimBenchmark --streaming-priority` is run with and without
  `--audio-sink`; both results are recorded in the Result.
- `docs/interfaces/host-and-input.md`, `docs/interfaces/world-streaming.md` and
  the Presentation row in `PLAN.md` describe the new behavior and still say
  that the sandbox has no simulation sound effects.

## Result
