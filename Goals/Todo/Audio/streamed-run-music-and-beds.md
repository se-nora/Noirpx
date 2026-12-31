---
id: streamed-run-music-and-beds
title: Play the Cave Run's music and ambience beds in the Streamed Run
status: todo
priority: 40
complexity: 3
epic: audio
depends: []
blocked-by: []
areas: [audio, host, app-host]
group: audio
runner: claude
refinement-costs: 5.92
refinement-costs-architect: 2.10
refinement-costs-manager: 3.82
---

## Why

The Streamed Run has no music and no ambience bed during play, although it
descends through eight depth bands whose biomes already have tracks and beds in
the Cave Run. The player should hear each biome as they reach it (PLAN.md gap
table, presentation row).

Owner direction (2026-12-30): "yes, use the cave run music as suggested". The
Streamed Run reuses the Cave Run's music and beds per depth band. Where the
points below leave a choice, parity with the Cave Run decides.

## Scope

Host presentation only; nothing under `Sources/SimulationCore` changes, so state
digest, saves and replays are unaffected.

- `AppleHost/MusicDirector.swift` stops treating a streamed run as silent in the
  cue, the bed and the low-health state.
- **Band boundaries.** Boundaries wobble by column, so the biome name can flip
  while the character moves near one. The director holds the current streamed
  biome and takes the published one only when the character is in the nominal
  rows of its own band (`StreamedWorldGenerator.nominalDepths(band:)`), or when
  it holds none. The streamed builder in `AppleHost/SnapshotPublisher.swift`
  publishes that fact as one Bool, taken at the same cell as `biomeName`. The
  hold is cleared by a sanctuary frame, loading, the title, death, the sandbox
  and a new or loaded run; pause and settings keep it. A player who bypasses a
  sanctuary room can therefore hear the previous biome for up to 384 rows after
  the HUD names the next one; this is accepted.
- **Sanctuary rooms** (used or not) play `sanctuary/hearth` with no bed and
  clear the low-health state, as in the Cave Run. The director reads
  `inStreamedSanctuary`; `sanctuaryState` is not changed for streamed runs.
- **Track variant.** `MusicVariant.usesAlternate(seed:level:)` with the held
  biome's band index + 1, so a seed and biome play the same track as in the Cave
  Run and keep it on every revisit. The published `level` is not used.
- **Low health** switches as in the Cave Run (on at 30% or below, off at 45% or
  above) and keeps the biome's bed.
- **Second music layer.** Nothing to build: it follows simulation sounds, which
  a streamed run does not emit until `streamed-run-sound-effects`.
- Tests that assert streamed silence are changed, in `MusicDirectorTests`,
  `MusicLowHealthTests` and, if affected, `GameModelMusicTests`.
- Docs rewritten: the cue table, bed table, variant and low-health text and the
  streamed silence paragraph in `docs/interfaces/host-and-input.md`, the "Play
  is silent" limit in `docs/interfaces/world-streaming.md` (simulation sound
  effects stay absent), and the presentation row and Music entry in `PLAN.md`.

Out of scope: new recordings, stingers, simulation sound effects
(`streamed-run-sound-effects`), a bed crossfade, world-event or other music
overlays (`music-state-overlays`), a streamed level number, and any change to
Cave Run or sandbox audio.

Do not run at the same time as `run-readout` (if it has landed, the Bool goes in
the run readout) or a `music-state-overlays` goal; either order works.

No showcase scenario fits: the change is audio only and sandbox screens play the
workshop tracks. `## Result` says so.

## Acceptance

Committed tests use only the daily seeds (AGENTS.md).

- Each of the eight bands resolves to its own biome cue and bed, and every named
  asset exists; a test covers all bands.
- Going from one band's nominal rows to the next switches cue and bed once, and
  going back switches them back once.
- Moving sideways along a real generator boundary, at a depth where the
  published biome name changes at least twice, changes neither cue nor bed. The
  test fails if it finds no such row.
- A run whose first frame lies between two bands' nominal rows plays the
  published biome and holds it until the character reaches another band's
  nominal rows. A new or loaded run never keeps the previous run's biome.
- A streamed sanctuary room plays hearth with no bed; leaving it upward or
  downward plays the biome the character is then in.
- For the same seed and biome, the streamed variant equals the Cave Run's at
  level = band index + 1.
- In a streamed run low health switches the cue at the Cave Run's thresholds and
  keeps the bed.
- A host test takes a real streamed run through loading, play, pause, death and
  title and checks the cue changes and bed state.
- Existing Cave Run and sandbox music expectations pass unchanged.
- The listed docs describe the new behaviour.
- `## Result` states how the sound was checked. Headless runs use a disabled
  audio engine, so a headless visual check shows only that the streamed screens
  still work; if nobody listened with `--sound`, Result says the mix was not
  checked by ear.

## Result
