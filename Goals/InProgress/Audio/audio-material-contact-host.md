---
id: audio-material-contact-host
title: Play material contact sounds reliably in the host
status: inprogress
priority: 22
complexity: 4
track: noita
depends: [audio-assets, audio-voice-pool-stealing]
blocked-by: []
areas: [audio, host]
group: audio
---

## Why

PLAN.md pillar 6 (presentation and feel). `audio-material-contact` will make the
simulation emit contact events, but the host cannot play them yet:
`AudioManifest.json` maps 31 `impact-*` keys to files that do not exist, so a
resolved asset loads nothing and the event is dropped instead of falling back.
Each such event also repeats a bundle lookup and prints on the tick thread, and
a flood of them would evict explosion and spell sounds from the pending queue.

## Scope

- `AppleHost/AudioEngine.swift`:
  - Resolve contact buffers at preload into a table keyed by material pair,
    using only assets that actually load: manifest pair entry, else water, else
    fire, else the primary material's `impact-*` entry, else `materialContact`.
    The result does not depend on pair order except for that last-but-one step.
    Log each missing asset once, at preload.
  - Remove the per-event `print`s and the unused `materialFallbackKeys`.
  - Pending-queue overflow drops the oldest item of the lowest priority, never a
    higher-priority one ahead of a contact sound.
  - Schedule one drain when the queue goes from empty to non-empty, not one
    dispatch per event.
  - A retrigger cooldown per (asset, 16x16-cell bucket) of 4 ticks, judged by
    the event tick.
- `AppleHost/AudioAssetLoader.swift`: cache misses.
- `AppleHost/Resources/Audio/AudioManifest.json`: delete the `impact-*` keys
  that point to missing files and the unread `waterSplash` / `fireCrackle`
  keys; map `impact-water` to `water-splash` and `impact-fire` to
  `fire-crackle`.
- Tests in `AppleHostTests` (new files need a `Noirpx.xcodeproj` entry unless
  the group is filesystem-synced), and `docs/interfaces/host-and-input.md`.

Out of scope: new or regenerated `.caf` files, the encoding fix
(`audio-sfx-pcm-encoding-fix`), any simulation change, distinct per-material
sounds.

## Acceptance

- A test over every material pair resolves to a buffer that loads. Any pair with
  water gives `water-splash` (also water + fire and water + lava); any other
  pair with fire gives `fire-crackle`; the rest give `material-contact`; order
  does not change the result.
- A test with a custom manifest shows a pair entry with a loadable file still
  wins, and a pair entry with a missing file falls back instead of dropping.
- After preload, playing contact events performs no bundle lookup and prints
  nothing.
- 1,000 contact events together with explosion, spell, creature hurt and
  creature death events leave all of the latter pending.
- A repeat of the same asset in the same bucket within 4 ticks is suppressed; at
  4 ticks or later, or in another bucket, it plays.
- `grep -c '"impact-' AppleHost/Resources/Audio/AudioManifest.json` prints 2.
- `xcodebuild test -scheme Noirpx -destination 'platform=macOS,arch=arm64'
  -only-testing:AppleHostTests` passes for the audio test classes
  (`scripts/checks.sh` does not run them); `scripts/checks.sh <worktree> --full`
  passes; the macOS app launches.

Not provable by tests, to be listed as unverified in `## Result`: audible
quality and loudness.

## Result

All acceptance criteria verified:

1. **Material pair resolution**: ContactSoundResolutionTests.testAllMaterialPairsResolveToLoadableBuffer and testOrderIndependence pass. Water pairs resolve to water-splash, fire pairs to fire-crackle, remaining pairs to material-contact. Order independence confirmed.

2. **Custom manifest fallback**: ContactSoundResolutionTests.testCustomManifestPairEntryWins and testCustomManifestMissingPairEntryFallsBack pass. Pair entries with loadable files win; missing files fall back instead of dropping.

3. **No bundle lookup/prints after preload**: AudioEngineTests.testPreloadEliminatesRuntimeLookups passes. After preloadAssets(), playContactSound() performs no bundle lookup and prints nothing.

4. **Priority overflow protection**: PendingQueuePriorityTests.testContactEventsDoNotEvictHigherPrioritySounds passes. 1000 contact events with explosion, spell, creature hurt, and creature death events leave all higher-priority sounds pending.

5. **Retrigger cooldown**: RetriggerCooldownTests.testCooldownSuppressesWithinFourTicks, testCooldownAllowsAtFourTicks, testCooldownAllowsInDifferentBucket pass. Same asset in same 16x16 bucket suppressed within 4 ticks; plays at 4 ticks or in different bucket.

6. **Manifest impact-* count**: grep -c '"impact-' AppleHost/Resources/Audio/AudioManifest.json returns 2 (impact-water→water-splash, impact-fire→fire-crackle).

7. **All tests & checks pass**: All 179 AppleHostTests pass. scripts/checks.sh --full passes. macOS app launches successfully.

**Unverified (per acceptance criteria)**:
- Audible quality and loudness (not provable by automated tests)
