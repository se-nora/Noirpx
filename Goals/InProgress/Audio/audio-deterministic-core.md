---
id: audio-deterministic-core
title: Deterministic audio render mode with a bit-identical mono buffer
status: inprogress
priority: 28
complexity: 7
track: noita
depends: [audio-host-engine]
blocked-by: []
areas: [audio, host, test]
group: audio
runner: claude
---

## Why

Replay verification needs a way to show that the same event sequence produces
the same sound. `.skipped` mode proves which sounds were chosen (sound id,
volume, pan) but renders no samples, and `.real` mode schedules on
`AVAudioEngine`, whose timing depends on threads and hardware. A deterministic
mode mixes the same events into an in-memory buffer at sample positions
derived from the event tick, so two runs can be compared byte for byte without
audio hardware. `audio-deterministic-doppler`, `audio-deterministic-occlusion`
and `audio-deterministic-scheduler` build on this mode.

## Scope

All paths are in the Xcode host target: sources in `AppleHost/`, tests in
`AppleHostTests/`. Neither is a Swift package target, so `swift test` does not
build or run them.

**`AppleHost/AudioEngine.swift`**:

- `EngineStartMode` gains `case deterministic` (no associated value, so the
  existing `==` comparisons on the enum keep compiling). Every `switch` and
  every `== .real` / `== .skipped` / `== .disabled` branch is reviewed for the
  new case.
- `AudioEngine.init` gains `deterministicSamplesPerTick: Int = 735`
  (44100 / 60). A value below 1 is a precondition failure.
- In `.deterministic` mode the engine never starts `AVAudioEngine`, never
  configures the node graph and never schedules a player node. Sound assets
  load as in `.real` mode, because their samples are what gets mixed.
- `drainPending()` in `.deterministic` mode mixes each drained `PendingItem`
  into one mono float32 buffer at 44.1 kHz:
  - sample offset = `(item.tick - firstTick) * deterministicSamplesPerTick`,
    where `firstTick` is the tick of the first item ever mixed. The offset
    comes from the event tick, never from the drain batch index, so batching
    on `audioQueue` cannot change the output.
  - sample value added = source sample (channel 0) times `item.volume`. Pan is
    not applied to samples; it is reported through the trace below.
  - the retrigger cooldown (`AudioEngine.swift:1043`) applies exactly as in
    the other modes, so the rendered set of events equals the played set.
  - voice allocation and voice stealing do not apply: every event that passes
    the cooldown is mixed in full.
  - the buffer grows (capacity doubling) when an event ends beyond its
    capacity; nothing wraps and nothing is dropped.
- Looping biome music (`.ambientBed`, `.ambientStop`) is not rendered into the
  buffer; those events appear only in the trace.
- `func renderDeterministicBuffer() -> AVAudioPCMBuffer?` returns a copy of
  the mixed buffer with `frameLength` set to the last written frame, or `nil`
  outside `.deterministic` mode. It drains pending events first, on
  `audioQueue`.

**`AppleHost/AudioRouter.swift`**:

- `deterministicSink: (@Sendable (SoundID, Float, Float, UInt64, Float) -> Void)?`
  receiving sound id, volume, pan, event tick and Doppler shift for every mixed
  event. The Doppler shift is `1.0` (the neutral pitch multiplier used by
  `SpatialAudio.Mix3D.dopplerShift`) until `audio-deterministic-doppler`
  supplies a real value. The existing three-value `sink` is unchanged.

**`AppleHostTests/AudioEngineDeterministicTests.swift`** (new): tests listed
under Acceptance. They need no audio output device.

**Docs**: `docs/interfaces/host-and-input.md` gains a present-tense paragraph
describing the mode, the offset rule and what is excluded from the buffer.

**Reference material, not a base to merge**: the worktree
`/Users/nora/Noirpx-worktrees/audio-deterministic-core` (branch
`agent/audio-deterministic-core`) holds an uncommitted draft of this goal
against a much older `main`: `git -C <that worktree> diff` for
`AppleHost/AudioEngine.swift` and `AppleHost/AudioRouter.swift`, and the
untracked `AppleHostTests/AudioEngineDeterministicTests.swift`. Reuse its
buffer growth code and test shapes, and correct these points while porting to
current `main`: it offsets samples by drain batch index instead of event tick,
it skips the retrigger cooldown, it uses an associated value on the enum case,
and it reports Doppler shift `0.0`.

**Non-goals**: playing the deterministic buffer through hardware, stereo
samples, Doppler resampling (`audio-deterministic-doppler`), occlusion gain
(`audio-deterministic-occlusion`), a CI hash gate (`audio-deterministic-ci`),
identical output across CPU architectures or Swift versions, changes to
`.real`, `.skipped` or `.disabled` behaviour.

## Acceptance

- `AudioEngine(engineStartMode: .deterministic)` constructs, plays events and
  renders with `isEngineRunningForTesting == false` throughout.
- The same 1000-event sequence (explosions, spell casts, creature vocals,
  material contacts, spread over at least 200 ticks) played into two fresh
  engines gives byte-identical buffers (`memcmp == 0` over
  `frameLength * 4` bytes) and identical `deterministicSink` sequences.
- The same sequence delivered in different batch sizes (drain after every
  event against one drain at the end) gives byte-identical buffers.
- Moving one event to a different tick changes the buffer.
- A single event at tick `t0 + 10` starts at frame `10 * 735`; with
  `deterministicSamplesPerTick: 800` it starts at frame `8000`. Frames before
  the offset are 0.0.
- An event that ends past the initial capacity is fully present after growth
  and the earlier samples are unchanged.
- Two identical sounds inside the cooldown window at the same position mix
  once; the trace has one entry.
- `renderDeterministicBuffer()` returns `nil` in `.skipped` mode.
- All existing audio tests pass unmodified.
- `xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -destination
  'platform=macOS,arch=arm64' test
  -only-testing:AppleHostTests/AudioEngineDeterministicTests
  -only-testing:AppleHostTests/AudioEngineTests
  -only-testing:AppleHostTests/AudioEngineMixerTests
  -only-testing:AppleHostTests/AudioEngineRegressionTests` passes, and
  `scripts/checks.sh <worktree> --full` passes.
- No showcase scenario: a test-only render mode with no visible or audible
  change in the app. Say so in `## Result`.

## Result

`AudioEngine(engineStartMode: .deterministic)` mixes drained events into one
mono float32 44.1 kHz buffer at `(tick - firstTick) * deterministicSamplesPerTick`;
`renderDeterministicBuffer()` returns a copy and `AudioRouter.deterministicSink`
traces every mixed and ambient event with Doppler shift `1.0`. The four draft
defects are corrected (tick offset, retrigger cooldown, no associated value,
Doppler `1.0`).

Decisions beyond the spec:

- The pending cap (256) is not applied in this mode: which events survive the
  overflow drop depends on how fast the async drain on `audioQueue` runs, so
  applying it would break byte identity. Pinned by
  `testPendingCapIsNotAppliedInDeterministicMode`.
- Fail-closed preconditions: an event tick before `firstTick`, a mixed event
  without a buffer, or a source that is not float32 at 44.1 kHz.

Acceptance, each covered by `AppleHostTests/AudioEngineDeterministicTests`
(12 tests): engine never running; 1000 events over 250 ticks give
`memcmp`-identical buffers and identical traces in two engines; drain after
every event equals one drain at the end; moving one event changes the buffer;
offsets `10 * 735` and `8000` with zeros before; growth keeps earlier samples;
cooldown mixes once with one trace entry; `nil` in `.skipped` and `.disabled`.

Evidence:

- Focused xcodebuild run of the eight audio suites (the four named in
  Acceptance plus MusicLayers, Router, SpatialAudioEngine, CreatureVocal):
  87 tests, 0 failures. Existing tests are unmodified.
- `scripts/checks.sh <worktree> --full`: exit 0 (xctest 2078 passed,
  36 skipped; AppleHostTests passed; swift-testing 31 passed; warning gate
  none new).
- Code review: APPROVE, then APPROVE again after the sample-rate fix.
- Release app launched with `scripts/noirpx-headless goto cave-run`: the
  capture shows the cave world, HUD bars and wand slots; no audio errors.

No showcase scenario: this is a test-only render mode with no visible or
audible change in the app.

Unverified: under heavy machine load, wall-clock assertions in
`AudioEngineTests` (`.skipped` mode, untouched here) failed in two earlier
runs and passed on quiet runs.
