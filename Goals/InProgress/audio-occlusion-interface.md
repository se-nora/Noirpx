---
id: audio-occlusion-interface
title: Audio occlusion math and provider seam in the audio engine
status: inprogress
priority: 28
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [audio, host]
group: audio-engine
runner: claude
---

## Why

A sound behind solid rock plays as loudly as one in the open: spatial gain
depends only on distance (`AppleHost/SpatialAudio.swift`). Occlusion needs
three things that can be built and tested without the live world: a rule for
which materials block sound, a deterministic ray walk that counts them, and a
seam in `AudioEngine.play(_:)` that multiplies the result into the gain. With
no provider installed the gain factor is 1.0, so the running app is unchanged
until `audio-occlusion-live-wiring` installs one.

## Scope

**`AppleHost/SpatialAudio.swift`** (pure, no engine state):

- `static func occludesAudio(_ material: Material) -> Bool`: true for
  `.solid`, `.sanctuaryWall`, `.crystal`, `.gold`; false for every other
  material, including granular and friable ones (`.sand`, `.pitch`, `.ice`,
  `.gunpowder`). This is a separate rule from character collision.
- `static func occlusionGain(eventPos: CellPosition, listenerPos: CellPosition,
  materialAt: (CellPosition) -> Material?) -> Float`:
  - walks the integer grid cells on the segment between the two positions
    (2D DDA in integer arithmetic), excluding both end cells;
  - multiplies the gain by `occlusionFactorPerCell` (0.5) for each cell whose
    material occludes;
  - a `nil` material (cell not available to the provider) does not occlude;
  - same cell or adjacent cells give 1.0; the walk stops early once the gain
    is below `occlusionSilenceFloor` (1/1024) and returns 0.0;
  - the result is symmetric in its two positions and correct for negative
    coordinates.

**`AppleHost/AudioEngine.swift`**:

- `protocol WorldProvider: Sendable { func material(at position: CellPosition)
  -> Material? }`. It is a host-side read seam: no type in `SimulationCore`
  conforms in this goal, and `Simulation` (a struct) is not expected to.
- `var worldProvider: (any WorldProvider)?`, a strong optional stored under a
  lock like `listenerPosition` (not `weak`: providers may be value types).
  Default `nil`.
- `play(_:)` takes the provider once per call. For a positional event with a
  listener set and spatial gain above 0, it multiplies the gain by
  `SpatialAudio.occlusionGain(...)`. It skips the ray walk when there is no
  provider, no listener, no event position, or the spatial gain is already 0;
  that last rule bounds every ray to `SpatialAudio.maxDistance` (60 cells).
- The listener position used by `play(_:)` is read under `listenerLock` (the
  read at `AudioEngine.swift:671` uses the backing field directly today).

**`AppleHostTests/AudioEngineOcclusionTests.swift`** (new): tests listed under
Acceptance, with a small in-test provider backed by a dictionary.

**Docs**: the spatial audio section of `docs/interfaces/host-and-input.md`
(the non-goals line names occlusion today) describes the occluding set, the
per-cell factor and the provider seam in the present tense.

**Non-goals**: installing a provider in the app (`audio-occlusion-live-wiring`),
occlusion in the deterministic renderer (`audio-deterministic-occlusion`),
frequency filtering or muffling, per-material attenuation values, Doppler,
chunk-level ray acceleration.

Assumption: a cell the provider cannot answer for counts as open. The
alternative (unknown blocks sound) would mute sounds at the edge of loaded
terrain.

## Acceptance

- `occludesAudio` is asserted over `Material.allCases`: exactly the four
  listed materials return true.
- Rays through 0, 1, 2 and 3 occluding cells give 1.0, 0.5, 0.25 and 0.125
  (within 0.0001), for a horizontal, a vertical and a diagonal ray.
- End cells are excluded: an occluding material at the event cell or the
  listener cell does not change the gain.
- Same cell and adjacent cells give 1.0; swapped arguments give the same
  result; a ray crossing negative coordinates counts the expected cells.
- 12 occluding cells in a row give 0.0.
- A provider that returns `nil` for every cell gives 1.0 (test named
  `testUnknownCellsDoNotOcclude`).
- Engine, `.skipped` mode with drain disabled: with a provider placing two
  occluders between an explosion and the listener, the captured pending gain
  equals `SpatialAudio.mix(...).gain * 0.25`; with `worldProvider == nil` it
  equals `SpatialAudio.mix(...).gain`.
- Engine: an event beyond `maxDistance` never calls the provider (the test
  provider counts calls).
- 1000 repeated calls with identical inputs return identical values.
- All existing audio tests pass unmodified.
- `xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -destination
  'platform=macOS,arch=arm64' test
  -only-testing:AppleHostTests/AudioEngineOcclusionTests
  -only-testing:AppleHostTests/SpatialAudioTests
  -only-testing:AppleHostTests/SpatialAudioEngineTests
  -only-testing:AppleHostTests/AudioEngineTests` passes, and
  `scripts/checks.sh <worktree> --full` passes.
- No showcase scenario: no provider is installed in the app, so nothing
  visible or audible changes. Say so in `## Result`.

## Result

`SpatialAudio.occludesAudio` and `SpatialAudio.occlusionGain` (integer cell
walk, 0.5 per occluding cell, 0 below 1/1024) are in place, and
`AudioEngine.worldProvider` (`WorldProvider`, `nil` by default) multiplies the
gain into positional sounds when set. `play(_:)` reads the listener under its
lock. 15 new tests in `AudioEngineOcclusionTests`.

No showcase scenario: the app installs no provider, so nothing visible or
audible changes.

Unverified: nothing was heard on a Mac or a device. The visual check is
UNVERIFIED: the Debug app rendered the title screen and a cave run headless,
while the Release build and the muted `open-app.sh` launch were denied by the
harness permission mode in this pass. `scripts/checks.sh --full` runs at
delivery in `merge-goal.sh`.

Follow-ups: `.deterministic` engines share `play(_:)`, so a provider installed
on one occludes there too (`audio-deterministic-occlusion`).
`audio-occlusion-live-wiring` should be rechecked before it starts: the seam is
`WorldProvider.material(at:)` under `AppleHost/`, and
`Simulation.material(at:)` returns a non-optional `Material`, so it may need an
adapter.
