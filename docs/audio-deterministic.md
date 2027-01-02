# Deterministic audio golden hash

## Purpose

`AudioEngine.renderDeterministicBuffer()` mixes sound events into a buffer
without audio hardware, at offsets derived from event ticks. A hosted XCTest,
`AudioDeterministicGoldenTests` (`AppleHostTests/AudioDeterministicGoldenTests.swift`),
pins that buffer for one fixed 1000-event sequence to a hardcoded SHA256. Any
change to what the engine mixes (an asset, the catalog, a gain, the retrigger
cooldown, the take picker, the mixer, the scheduler) changes the hash and
fails the test with the new hash, so an audio change is always a visible,
reviewed diff in one constant.

## What is hashed

- The sequence: 1000 events built from index arithmetic only, ticks 500 to
  749. By `index % 5`: explosion (power 50, 150 or 400), spell cast, creature
  hurt, creature death, material contact. Spell ids, creature kinds and
  materials come from literal lists in the test (not `allCases`), so adding a
  case elsewhere does not change the sequence. No event carries a velocity.
- The router: `AudioRouter(storage: InMemoryAudioSettingsStorage())`, so the
  volumes are the router's defaults and never a saved setting.
- The engine: `AudioEngine(router:, engineStartMode: .deterministic)` with the
  production defaults only (bundled asset loader, 735 samples per tick, the
  manifest's sound catalog, the default take seed). Events are queued with
  draining off, then drained at once.
- The bytes: the raw float32 samples of channel 0 of the returned buffer, for
  `frameLength` frames, in memory order. The digest is SHA256, written as 64
  lowercase hex characters. `frameLength` is printed on a mismatch and is not
  hashed.

## Pinned inputs

The hash covers everything that decides a mixed sample:

- The decoded SFX takes: each bundled `.m4a` take is decoded at run time by
  `AVAudioFile` with the OS AAC decoder, and the one PCM take
  (`material-contact.caf`) is read as is. A different OS decoder can change
  decoded samples, so the OS is an input.
- `AudioManifest.json`: which sounds exist, their takes, gains and
  `retriggerTicks`.
- The router's default bus volumes.
- The `TakePicker` seed, which decides which take each event plays.
- The retrigger cooldown, measured in event ticks per catalog key and bucket.
- The tick-offset mixer and `deterministicSamplesPerTick` (735).

## Not pinned and why

- Ambient beds are traced to the sink but not mixed
  (`AudioEngine.swift`, the `.ambientBed` and `.ambientStop` cases of the
  deterministic drain), so the music assets do not affect the hash.
- The resampler and spatial paths are not exercised: the sequence sets no
  listener, so every `dopplerShift` is 1.0 and no occlusion applies. They are
  covered by `AudioEngineDeterministicDopplerTests` and
  `AudioEngineDeterministicOcclusionTests`.

## Test command

Build once, then run the class (Release, as the merge gate does):

```sh
xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData/mac-release-testable \
  CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=YES build-for-testing

python3 scripts/hosted-test-watchdog.py \
  --host-executable "$PWD/DerivedData/mac-release-testable/Build/Products/Release/Noirpx.app/Contents/MacOS/Noirpx" -- \
  xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData/mac-release-testable \
  CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=YES test-without-building \
  -only-testing:AppleHostTests/AudioDeterministicGoldenTests -parallel-testing-enabled NO
```

Read the result with `grep -E "error:|failed|passed|Executed|golden hash mismatch" <log>`.

## When to regenerate

- An intended change to an audio asset, the catalog, a gain, a retrigger
  window, the take picker, the mixer or the scheduler.
- A macOS update that changes the AAC decode. A mismatch with no asset,
  catalog or mixer change points here.
- Never to silence a mismatch that has no explanation: find the cause first.

## Regeneration workflow

1. Run the test command above. `testRenderMatchesGoldenSHA256` fails and the
   message names the expected hash, the `actual` hash and the `frameLength`.
2. Copy `actual` into `goldenSHA256` in
   `AppleHostTests/AudioDeterministicGoldenTests.swift`.
3. Rebuild and run again; all tests in the class pass.
4. Put the old hash, the new hash and the macOS version
   (`sw_vers -productVersion`) in the commit message.

The other tests in the class do not need the new hash: they compare renders
with each other and with the constant, and they stay valid for any value.

## Coverage

`scripts/checks.sh --full` runs the class in the step "hosted tests macOS
Release (all AppleHostTests)". `--quick` runs no app host tests: with
`NOIRPX_WARNING_GATE=1` it only compiles the `AppleHostTests` target (the
macOS Debug build-for-testing), so the golden hash is checked by `--full`
and `--merge` (the merge gate), by `--affected` when the change reaches the
hosted tests, and by running the class by hand.

## Platform

The hash is recorded on Apple Silicon (`arch=arm64`), in Release, on macOS
with Darwin kernel 27.3.0. The Debug configuration gave the same hash and
frame count on that machine. The hash depends on the OS AAC decoder and on
float arithmetic order, so it is not claimed for Intel Macs, iOS, or another
macOS release.
