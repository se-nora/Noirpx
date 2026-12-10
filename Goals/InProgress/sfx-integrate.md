---
id: sfx-integrate
title: Play the generated sound effects in the game (variants, creature vocals, ambience beds)
status: inprogress
priority: 1
complexity: 7
track: noita
depends: [music-bgm-integrate]
blocked-by: []
areas: [audio, host, assets]
group: audio
runner: claude
---

## Why

PLAN.md pillar 6 (presentation and feel). `Assets/audio/sfx/<category>/` now
holds 394 generated takes of 131 sounds (Stable Audio 3 Medium, see
`docs/sfx-plan.md` and `Assets/audio/sfx/manifest.json`), 1-6 takes per sound,
AAC `.m4a` in Git LFS. None of them plays. The game still uses one procedural
or AudioGen file per event: every explosion, cast and creature hurt sounds
the same, all 21 species use procedural vocals, and only the surface and
mine have an ambience bed. After this goal every event that exists plays its
generated sound, a different take each time.

## Scope

**Before you start: Git LFS.** The `.m4a` files under `Assets/audio/sfx/` are stored
in Git LFS. Without it a checkout holds ~130-byte pointer files and nothing
decodes. Once per machine: `brew install git-lfs`, then `git lfs install`. In
this goal's worktree: `git lfs pull`. Check: every line of
`git lfs ls-files -I 'Assets/audio/sfx/**'` shows `*` (file present), not `-` (pointer
only), and `head -c 40` of any of the files does not print
`version https://git-lfs`. If the files stay pointers (no network, no LFS),
block the goal instead of working around it. `scripts/bundle-sfx-assets.sh` must refuse an LFS
pointer file with a clear message rather than bundle it.

1. **Bundling** (`scripts/bundle-sfx-assets.sh`, new, macOS): copy the `.m4a`
   takes of every sound this goal wires (table in step 4) into
   `AppleHost/Resources/Audio/sfx/` as they are (no re-encode, same names),
   and write their takes into `AudioManifest.json`. Add the
   `Noirpx.xcodeproj` entries (the folder is not filesystem-synced). Report
   the bundle growth; all 394 takes are 26.8 MB.
2. **Decoding and padding.** Every file starts with padding the game must
   skip (from `manifest.json`): a one-shot is played from `start_frame` for
   `frames` (2048 frames of leading silence protect the attack from the AAC
   encoder); a loop is played over `loop_start_frame` .. `+ loop_frames`,
   never the padded edges, and wraps seamlessly there.
   - **One-shots** (at most about 5 s; `material/explosion_large` is the
     longest this goal wires) are decoded once into the SFX voices' format
     (mono Float32, 44.1 kHz; the takes are stereo) and preloaded, so `play()`
     reads no file.
   - **Loops** (ambience beds are 60 s, other loops 10-16 s) are streamed from
     file through the path `music-bgm-integrate` adds for music
     (`AVAudioFile` + `scheduleSegment` over the loop region), not decoded
     whole.
   - **File type by asset kind.** `music-bgm-integrate` makes the extension a
     property of the asset kind (music `.m4a`, SFX `.caf`). Extend that rule:
     generated SFX are `.m4a`, the procedural effects that remain stay `.caf`.
     The loader never guesses by trying both.
3. **Variants.** A manifest key maps to a list of takes. The engine picks one
   at random per play from a host-side generator (audio is not part of the
   simulation, digest or replay) and never repeats the last take of that key.
   `AudioManifest.json` gets a `version` bump; a key with one file still
   works.
4. **Wire the existing events** (no `Sources/SimulationCore` change):

   | Event / key | Generated sound (all takes) |
   |---|---|
   | `explosionLow` / `Medium` / `High` | `material/explosion_small` / `_medium` / `_large` |
   | `spellCast`, per `spellId` | `wand/cast_<spellId>` (12 spells); `spellCast` default and `spellFireball` -> `cast_magic_missile` / `cast_firebolt` |
   | `creatureHurt-<id>` / `creatureDeath-<id>` | `creature/<id>_hurt` / `_death` (21 species) |
   | `creatureHurt` / `creatureDeath` (fallback) | `creature/generic_hurt` / `_death` |
   | `impact-water`, `impact-fire` | `material/splash`, `material/ignite` |
   | `ambientBed <biome>` | `ambience/<biome>` (all eight; today only surface and mine have a bed) |

   This replaces the files those keys play today: the 44 procedural creature
   vocal CAFs and their `--creature-vocals` generation, and the procedural
   explosion, spell, water-splash, fire-crackle and ambient CAFs. Remove the
   replaced files and their project entries, and point the fallback names
   hard-coded in `AppleHost/AudioEngine.swift` (today `water-splash`,
   `fire-crackle`, `explosion-low` and `spell`) at the new keys, so no
   fallback names a deleted file. Update `docs/interfaces/host-and-input.md`
   and the creature-vocal bullet in PLAN.md.

   Goals that build on this one and add their keys in the same form:
   `audio-material-sound-assets` (acid, lava + water),
   `audio-mlx-sfx-existing-events` (rock, sand, lava, reactive pairs) and
   `audio-mlx-sfx-new-events` (player hurt and death, gold, flask, spell hit).
   Bundle only the sounds this goal wires; they bundle theirs.
5. **Level.** Every take is levelled to -20 dBFS RMS with peaks at most
   -1 dBFS, much louder than the procedural effects they replace.
   Set the per-key or per-bus gain so the mix against music and the old
   balance holds; record the gains in the manifest, not in the files.
6. Skip takes whose `qa_pass` is `false` in `manifest.json` (today only
   `creature/healmender_hurt_2`).
7. **Remove the AudioGen sounds.** The 22 WAVs in `Assets/audio/sfx/` (root)
   come from AudioGen, whose weights are CC-BY-NC 4.0: they must not ship in a
   sold build (`docs/audio-licences.md`). Delete them, `Assets/audio/manifest.json` (their
   manifest), `scripts/generate_audio_assets.py` and
   `scripts/verify_audio_assets.py` (their generator and check). Nothing is
   bundled from them today, and the goals above no longer convert them.
8. **Licence duties** (`docs/audio-licences.md`):
   - Show "Sound effects powered by Stability AI" in the app: a credits line
     in the settings screen (or an about/credits screen if one exists by
     then), on macOS and iOS. Add or update its `UICatalog` entry.
   - Add a bundle check to `scripts/checks.sh` (or a test): every audio file
     in `AppleHost/Resources/Audio/` is either procedural (listed by
     `scripts/generate-audio-assets.py`), music from
     `Assets/audio/music/manifest.json`, or an SFX take from
     `Assets/audio/sfx/manifest.json`. A file from any other source fails the
     check.
   - Tick the two items of the release checklist this goal covers in
     `docs/audio-licences.md`. Registration with Stability AI is the project
     owner's step; list it as open in `## Result` if it is still unticked.

**Later (own goals, not this one):**

- Hooks for the 44 sounds whose catalog row says "needs a hook" and that
  `audio-mlx-sfx-new-events` does not take (it takes player hurt and death,
  gold, the three flask sounds and spell hit): footsteps, jump and landings,
  dig, kick, wall slide, levitation, low breath, wand fizzle, recharge and
  slot switch, item and perk pickup, UI, doors, falling ice and other world
  events, creature attacks, alerts, wings and burrowing, and the boss.
- Continuous emitters for the material loops (`material/fire`, `water_flow`,
  `gas_hiss`).
- Mono or lower-bitrate re-export if bundle size or memory demands it (record
  the choice in PLAN.md).

## Acceptance

- Every key in the table resolves to its takes and every bundled take loads;
  a test over `Creature.Kind.allCases` covers hurt and death per species, a
  test covers all eight ambience beds.
- Variants: over 50 plays of one key every take is heard, and no take plays
  twice in a row (test with a seeded host generator).
- Padding: a decoded one-shot starts at `start_frame` (its first 10 ms are not
  the encoder's silence) and has `frames` frames; a streamed loop schedules
  only its loop region; tests on the loader.
- Memory: report resident memory of the decoded one-shot buffers on macOS
  (this goal's one-shots are 175 takes, about 167 s, about 30 MB as mono
  Float32; with the three goals that build on it 236 takes, about 230 s, 41 MB, close
  to the limit below). If it
  is over 48 MB, decode lazily per sound or keep fewer takes, and record the
  choice in PLAN.md. No loop is decoded whole.
- Bundle growth is reported. The procedural files that were replaced are gone
  from the bundle and the project.
- Licence: `git ls-files 'Assets/audio/sfx/*.wav'` prints nothing; the bundle
  check passes and fails on a planted file of unknown origin (test); the
  credits line shows on the settings screen on macOS (screenshot) and in the
  UI catalog.
- Existing audio tests change only where the replaced files require it;
  `scripts/checks.sh <worktree> --full` passes; `xcodebuild test -scheme Noirpx
  -destination 'platform=macOS,arch=arm64'` passes for the audio test classes.
- macOS app launch: explosions, casts, creature hurt and death, and two
  biomes' ambience are audible; report as unverified if no output device.
  Also unverified unless heard: the mix against music, and whether the
  species can be told apart.
- No showcase scenario: audio only, scenario MP4s carry no sound. Say so in
  `## Result`.

## Result

The game now plays the generated sound effects: take variants, creature
vocals and one looping ambience bed per biome. A v3 sound catalog replaces the
procedural files (only `material-contact.caf` remains), and the settings screen
credits Stability AI. No showcase scenario: the change is audio only and
scenario videos carry no sound.

Not verified:

- Nobody listened: audible output, the mix against music, loop seams, the click
  on the hard bed stop, and whether the species sound distinct.
- Second live biome: unverified, covered by hosted test. The live app log shows
  one-shots and the surface bed only.
- Explosions and creature hurt or death sounds were never triggered in the live
  app.
- Physical iPhone and iOS Simulator: AAC decode and trim, CPU, memory, the
  credit and safe areas. Release timing and memory.

Open owner steps: Stability AI registration, and the licence section IV(a)
decision (`docs/audio-licences.md`).

Deviations:

- Apple's decoder trims 2112 priming frames where the encoder padded 2048, so
  the bundle script moves each start 64 frames earlier (clamped at 0); about 64
  head frames of each one-shot are lost.
- The start-of-sound test window is 20 ms, not 10 ms: `splitling_hurt_2` and
  `cast_magic_missile_1` open quietly.
- `spellFireball` is dropped; firebolt casts use `spellCast-firebolt`.

Measured:

- Five groups moved over 6 dB: crystalstalker -10.59, smallworm -7.29 and
  spitling -6.23 (0.97 peak limit); flooded bed -9.04 and mine bed -9.71 (bed
  gain capped at 1).
- Decoded takes 28.12 MiB (limit 48); 63 keys, 176 takes. Audio engine init,
  median of 5 (hosted Debug): 4.05 ms before, 2.44 ms after; background preload
  done 386 ms after init.
- Added sound folder: 183 files, 15.64 MiB (gross; removed CAF files offset
  part of it).

Existing tests changed because the files they read are gone:

- `AudioAssetContentTests`, `AudioAssetLoaderTests`: duration, dominant
  frequency, silence, per-category load and total-size tests of the procedural
  files removed; `material-contact` tests remain. `SoundCatalogTests` covers
  decoding every take and the memory budget.
- `AudioCreatureVocalTests`: tests of the per-species WAV files (including
  distinctness) removed; resolution, preload and fallback tests use catalog
  keys.
- `ContactSoundResolutionTests`, `AudioEngineRegressionTests`: assertions on
  loaded buffers and contact tables now assert catalog keys and preload.

Leftover mentions of removed names: `scripts/generate-sfx.ps1` and
`Assets/audio/sfx/manifest.json` (generation records),
`ContactCandidate.swift` (unrelated), and
`Goals/Todo/Audio/audio-liquid-impact-splash.md`, which still says
`water-splash` (the key is now `impact-water`).
