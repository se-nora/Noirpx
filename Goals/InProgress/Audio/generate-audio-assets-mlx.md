---
id: generate-audio-assets-mlx
title: Generate original Noirpx SFX with mlx-audiocraft
status: inprogress
priority: 15
track: noita
depends: [audio-core]
blocked-by: []
areas: [audio, assets]
group: audio
---

## Why

Noirpx currently has no original audio assets — sound effects are placeholders or missing. The `mlx-audiocraft` tool (local MLX on Apple Silicon) can generate original SFX from text prompts, matching the "original assets only" constraint (no copied Noita audio). This goal generates a complete set of SFX. Music loops are out of scope (generated separately by the project owner).

## Scope

**Tool:** `audiogen-mlx` via `mlx-audiocraft` skill. `musicgen-mlx` is not used — music loops are generated separately by the project owner.

**Output structure:**
```
Assets/
  audio/
    sfx/
      explosion_small.wav
      explosion_large.wav
      water_splash.wav
      water_flow.wav
      fire_crackle.wav
      acid_sizzle.wav
      rock_crumble.wav
      sand_shift.wav
      magic_cast.wav
      spell_hit.wav
      player_hurt.wav
      player_death.wav
      item_pickup.wav
      flask_collect.wav
      flask_pour.wav
      flask_throw.wav
      door_open.wav
      door_close.wav
      lava_bubble.wav
      gas_hiss.wav
      steam_hiss.wav
      electric_zap.wav
    manifest.json    # records prompt, model, seed, duration per file
```

**Commit-per-file:** After each SFX file is successfully generated and verified, commit it to the feature branch immediately (`git add Assets/audio/sfx/<file>.wav && git commit -m "audio: add <file>"`). Do not wait until all 22 are done — commit each as it lands so progress is durable and a crash does not lose generated assets. The manifest.json is committed last, after all SFX entries are recorded.

**Asset list (SFX — 22 files):**
| File | Prompt |
|---|---|
| `explosion_small.wav` | "small explosion, dirt rumble, short" |
| `explosion_large.wav` | "large explosion, deep bass, shockwave" |
| `water_splash.wav` | "water splash, droplets, short" |
| `water_flow.wav` | "water flowing, stream, loopable" |
| `fire_crackle.wav` | "fire crackling, flames, loopable" |
| `acid_sizzle.wav` | "acid sizzling, bubbling, corrosive" |
| `rock_crumble.wav` | "rock crumbling, debris falling" |
| `sand_shift.wav` | "sand shifting, granular, soft" |
| `magic_cast.wav` | "magic sparkle, spell cast, ethereal" |
| `spell_hit.wav` | "magic impact, arcane pop" |
| `player_hurt.wav` | "female player grunt, short impact" |
| `player_death.wav` | "female player death, heavy thud" |
| `item_pickup.wav` | "item pickup, bright chime" |
| `flask_collect.wav` | "liquid pour into flask, glass clink" |
| `flask_pour.wav` | "liquid pour out, splash" |
| `flask_throw.wav` | "glass throw, whoosh" |
| `door_open.wav` | "stone door creak open, heavy" |
| `door_close.wav` | "stone door slam shut, heavy" |
| `lava_bubble.wav` | "lava bubbling, deep rumble, loopable" |
| `gas_hiss.wav` | "gas hissing, high pressure" |
| `steam_hiss.wav` | "steam venting, hot hiss" |
| `electric_zap.wav` | "electric zap, crackle, short" |

**Asset list (Music — 4 loops):**
| File | Prompt | Duration |
|---|---|---|
| `cave_ambient_loop.wav` | "dark ambient cave atmosphere, low drones, dripping water, eerie" | 45s |
| `sanctuary_theme.wav` | "peaceful sanctuary theme, warm pads, gentle melody, safe" | 60s |
| `exploration_loop.wav` | "tense underground exploration, minor key, sparse percussion, mystery" | 45s |
| `boss_fight_loop.wav` | "boss fight, aggressive drums, distorted synth, intense" | 60s |

## Acceptance

- All 22 SFX files exist under `Assets/audio/sfx/`, WAV format, duration matches prompt
- `manifest.json` records: `{ "file": "...", "prompt": "...", "tool": "audiogen-mlx", "model": "...", "seed": N, "duration": X, "date": "..." }`
- Assets play correctly (verified with `afplay` or Quick Look)
- No music loops generated — `Assets/audio/music/` must not exist
- Each SFX file committed to the feature branch individually as it is generated

## Verification

Manual:
1. Run generation script (see below)
2. `afplay Assets/audio/sfx/explosion_small.wav` — verify sound
3. Check `manifest.json` completeness
4. `git log --oneline` — verify each SFX file has its own commit

Automated:
- `python3 scripts/verify_audio_assets.py` — validates file count, manifest, WAV headers

## Implementation

Create a generation script `scripts/generate_audio_assets.py` that:
1. Reads the SFX asset list from this goal
2. Runs `audiogen-mlx` via `subprocess` (one at a time, sequentially)
3. Captures seed (if tool exposes) or uses timestamp as seed proxy
4. After each successful SFX, commits the file to the feature branch immediately
5. Writes `manifest.json` at the end (committed last)
6. Runs verification

Run once. Music loops are not generated — the project owner creates them separately.

## Result

**Merge summary:** All 22 SFX assets generated via `mlx-audiocraft` (AudioGen, `facebook/audiogen-medium` at float16) and committed individually to the feature branch. `manifest.json` records prompt, model, seed (crc32 of batch filenames), dtype, generation params, duration, sample rate, and channels for each file. Verification script `scripts/verify_audio_assets.py` passes all 22 files (16 kHz mono PCM16, durations within 0.1 s of target, non-silent). No `Assets/audio/music/` directory created per scope.

**Unverified dimensions:**
- Subjective audio quality / creative fit — verified by automated checks only; project owner listen-check pending
- Loop seamlessness for loopable tracks (`water_flow`, `fire_crackle`, `lava_bubble`) — `loop_verified: false` in manifest; requires manual audition