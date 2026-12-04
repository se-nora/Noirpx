---
id: generate-audio-assets-mlx
title: Generate original Noirpx audio assets with mlx-audiocraft
status: inprogress
priority: 15
track: noita
depends: [audio-core]
blocked-by: []
areas: [audio, assets]
group: audio
---

## Why

Noirpx currently has no original audio assets — sound effects and music are placeholders or missing. The `mlx-audiocraft` tool (local MLX on Apple Silicon) can generate original SFX and music from text prompts, matching the "original assets only" constraint (no copied Noita audio). This goal generates a complete set of SFX and music loops.

## Scope

**Tool:** `audiogen-mlx` (SFX) and `musicgen-mlx` (music) via `mlx-audiocraft` skill.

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
    music/
      cave_ambient_loop.wav
      sanctuary_theme.wav
      exploration_loop.wav
      boss_fight_loop.wav
    manifest.json    # records prompt, model, seed, duration per file
```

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
| `player_hurt.wav` | "player grunt, short impact" |
| `player_death.wav` | "player death, heavy thud" |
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
- All 4 music loops exist under `Assets/audio/music/`, WAV format, loopable
- `manifest.json` records: `{ "file": "...", "prompt": "...", "tool": "audiogen-mlx|musicgen-mlx", "model": "...", "seed": N, "duration": X, "date": "..." }`
- Assets play correctly (verified with `afplay` or Quick Look)
- No copied/placeholder audio remains in repo

## Verification

Manual:
1. Run generation script (see below)
2. `afplay Assets/audio/sfx/explosion_small.wav` — verify sound
3. `afplay Assets/audio/music/cave_ambient_loop.wav` — verify loop
4. Check `manifest.json` completeness

Automated:
- `python3 scripts/verify_audio_assets.py` — validates file count, manifest, WAV headers

## Implementation

Create a generation script `scripts/generate_audio_assets.py` that:
1. Reads the asset list from this goal
2. Runs `audiogen-mlx` / `musicgen-mlx` via `subprocess`
3. Captures seed (if tool exposes) or uses timestamp as seed proxy
4. Writes `manifest.json`
5. Runs verification

Run once, commit assets to repo.