---
id: audio-material-contact
title: Emit sounds for material reactions and burning fire
status: inprogress
priority: 1
complexity: 6
track: noita
depends: [audio-core, material-reactions, audio-material-contact-host, audio-sfx-pcm-encoding-fix]
blocked-by: []
areas: [audio, sim-engine, sim-rules]
runner: claude
group: audio
---

## Why

PLAN.md pillar 6 (presentation and feel): the world is silent when materials
react. Lava meeting water, acid eating terrain and burning oil make no sound,
because nothing in `Sources/` calls `Simulation.emitMaterialContactAudio`; the
host side exists, the producer does not. After this goal the player hears
reactions where they happen and hears fire for as long as it burns.

## Scope

- **Detection** (SimulationCore): at the single place in `Simulation.advance()`
  where a cell's material action is applied, so that behaviour files stay
  untouched.
  - One-off reactions count: lava + water, acid dissolving a solid,
    magic-liquid transforms, blood + slime, water quenching a burning
    flammable.
  - Movement does not count (falls, swaps, displacement, including diagonal and
    sideways swaps that go through `action.writes`), nor does self-decay (fire
    expiring, lava cooling, steam condensing) or fire spawning into empty air.
  - Sustained fire counts: cells that are `.fire` or thermally `isBurning`,
    taken from the cells the material pass already visits. No new grid scan.
- **Aggregation** (SimulationCore): at most 16 events per tick, grouped by
  material pair and 16x16-cell bucket, in storage reserved once. `play()` is
  called after the material pass, never inside the cell loop. One-off reactions
  rank above sustained fire, then buckets nearest the character, then a stable
  position order. The character position reaches the simulation as a side input
  that is not saved or digested.
- No RNG draws; nothing new in the snapshot, digest, replay or save format;
  nothing is accumulated when no audio sink is attached.
- Replace the placeholder `emitMaterialContactAudio` (hard cutover, update
  `AudioPlaybackHookTests`).
- `SimBenchmark`: an option that attaches a counting audio sink, so the cost is
  measurable.
- `docs/interfaces/materials-reactions.md`: the contact-event contract,
  including how parallel bands must merge (the same total order and cap), for
  `sim-parallel-chunks`.
- Check which simulation type `CaveRun` drives at delivery time and hook that
  path.

Known limitations to record in `## Result`: acid has no hiss of its own (it
plays the generic contact sound; see `audio-material-sound-assets`); ice
freezing and melting are silent.

Out of scope: splashes from falling material (`audio-liquid-impact-splash`),
host asset selection and throttling (`audio-material-contact-host`), new sound
assets, changes to material behaviour.

## Acceptance

- Lava next to water emits a `(lava, water)` event whose position lies inside
  the bucket where it reacted; acid on a solid, blood + slime and a water quench
  each emit their pair.
- Sand falling or swapping into water, a flowing liquid, steam condensing and
  fire expiring emit no event.
- A burning region emits at least once every 30 ticks and at most once every
  10 ticks per bucket, and emits nothing from 30 ticks after burnout.
- A settled world with nothing reacting or burning emits no contact events,
  including the first ticks after generation and after a save is loaded.
- 1,000 simultaneous reactions emit at most 16 events in that tick, and event
  storage does not grow past its reserved capacity.
- With more than 16 active buckets, a reaction next to the character is
  delivered and farther sustained fire is dropped first. Negative coordinates
  bucket correctly.
- The same seed and commands give the same event sequence twice; per-tick
  digests are identical with and without a sink; golden digest files and rules
  version are unchanged and
  `scripts/replay-gate.sh <worktree> --cross-check-only` passes.
- Release `SimBenchmark` on every scene, with and without the sink: p95 with the
  sink stays at most 8 ms and at most 0.2 ms above p95 without it. The numbers
  are recorded in `## Result`.
- `scripts/checks.sh <worktree> --full` passes; the macOS app launches. Manual
  macOS check, done or listed as unverified: pour lava onto water, then light
  oil.

## Result
