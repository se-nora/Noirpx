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

Scan-schedule material contact audio (first slice; the PO narrowed the goal to
the scan schedule, which every game CaveRun uses). `Simulation.advance()`
classifies each acting cell's material action at the single point where it is
applied, before its writes, actor first: only lava, acid, blood, fire, pitch,
oil, corpse and magicLiquid can produce an event (bone and ash are silent). One-off reactions: lava + water, acid
dissolving a solid (sand included), magic-liquid transforms, blood + slime,
water quenching a burning flammable (hot but not burning stays silent), and heat
spread into water. Burning cells count as sustained fire, read from cells the
material pass already visits. Events are grouped by material pair and 16x16
bucket, at most 16 per tick, in storage reserved once; ranked reactions first,
then bucket distance to the character, then position. Fire is tested for being
due when offered and the cadence is written at drain (at most once per 10 ticks
per bucket). `play()` runs after the material pass. No RNG draws; no snapshot,
digest, save or replay change; nothing collected without a sink. The placeholder
`emitMaterialContactAudio` is removed (hard cutover); `Simulation.audioPlayback`
is a public var. Contact types live one per file under
`Sources/SimulationCore/Session/` (ContactBucket, ContactGroup,
ContactCandidate, ContactOutcome, MaterialContact). CaveRun passes the character
position as a side input. SimBenchmark gains `--audio-sink` (counting sink,
`AUDIO_EVENTS=` on SCENE lines), refused in every non-scene mode.
`docs/interfaces/materials-reactions.md` holds the contact contract and the
parallel-band merge contract for the phased follow-up.

Evidence: AudioContactDetectionTests (34 tests: reaction pairs including a
burning corpse quenched by water, corpse burnout to ash and fire (the burnout
tick counts as burning, silence once the fire expires), silent cases,
cadence and starvation, settled world after generation and save load, cap of 16
with capacity read-back, no-sink, ranking, negative buckets, CaveRun default
schedule, phased silent with digests equal at 1/2/4 workers, same event
sequence, scan digests equal with and without sink). `scripts/checks.sh --quick`
before the rebase onto main (merge-goal.sh reruns `--full` on the rebased tree):
2152 XCTest passed, 0 failed, 31 Swift Testing passed, replay-gate 5/5 OK,
simcore-layout PASS. Visual check PASS: Release app builds, title and Cave Run
reached headless. No showcase scenario: contact events are audio only, so a
capture or video shows no change.

Unverified:
- Performance budget (criterion 10). Release `swift run -c release SimBenchmark`,
  two runs per mode, on a heavily loaded machine: sink p95 exceeded 8 ms on
  sand_avalanche, water_oil_pool, fire_oil_burn (both runs) and
  material_motion_10k (run 1), but the plain runs exceeded it equally or more
  (fire_oil_burn plain 1455 ms vs sink 848 ms mean p95). Every sink-minus-plain
  difference was negative: noise, not proof of zero cost. fire_oil_burn
  produced AUDIO_EVENTS 256.
- cave_run_1024x512 aborts in plain and sink runs alike ("outcome is not
  .playing at tick 261"); probably present at the branch base, not checked on
  main. Tracked by bench-cave-run-1024-outcome.
- Listening check (lava on water, lit oil) not done; iPhone not measured; the
  exit code of `--audio-sink --phased` was reported by tooling but not seen by QA.

Known limitations: acid plays the generic contact sound; ice freezing and
melting are silent; the phased schedule emits nothing until
audio-material-contact-phased lands (host-phased-schedule should wait for it);
fire on a water shore emits (fire, water) every tick it steams water, one per
group, up to 32 ticks; fire is guaranteed a sound at least once per 30 ticks
only with 160 or fewer burning buckets and no reactions taking the slots; cadence
is not saved, so the first fire event after a load may come early; the cadence
prune allocates a dictionary every 10 ticks.
