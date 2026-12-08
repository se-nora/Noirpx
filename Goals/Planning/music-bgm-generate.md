---
id: music-bgm-generate
title: Generate first-pass AI background music and replace the 10 s biome stems
status: planning
priority: 40
complexity: 4
track: noita
depends: []
blocked-by: [needs the Windows RTX 2080 Ti machine with ACE-Step (generate-music-ace.ps1 in D:/Noirpx) and a person to listen to the takes]
areas: [audio, assets]
group: audio
---

## Why

Every biome's music stems (`AppleHost/Resources/Audio/music-<biome>-base.caf`
and `-layer1.caf`) are 10 s loops, and menus, the sanctuary, the death summary
and future boss fights have no music at all. A 10 s loop heard for a whole
level gets tiring within a minute. `docs/music-bgm-plan.md` designs a first
pass of AI-generated music to try in the game: two exploration tracks and one
combat track per biome, plus title, loading, sanctuary, sandbox, boss, overlay
state and run-summary tracks and seven stingers. 47 files, all loops 60-180 s.
`scripts/generate-music-bgm.ps1` holds the generation command for each one.

## Scope

1. **Generate** on the Windows GPU machine (PowerShell 7):
   `.\scripts\generate-music-bgm.ps1` (outputs to `D:\Noirpx\output\music`,
   prompt log in `prompts.tsv`). Skips existing files, so it can be stopped and
   resumed. Generate the eight biomes first (`-Only 'biome/*'`).
2. **Audition** each track: the loop seam is inaudible, there are no vocals,
   the mood fits the scene, `combat` sits in the same key and tempo as its
   `explore_a`. Regenerate failures with `-Only <name> -Force -SeedOffset
   <n>`. Record keepers and rejected seeds in `## Result`.
3. **Integrate what the engine already supports**: convert each biome's
   `explore_a` to `music-<slug>-base.caf` and `combat` to
   `music-<slug>-layer1.caf` (`afconvert -f caff -d LEI16@48000 -c 2`; the WAVs are already 48 kHz stereo), and
   replace the 10 s stems. File names do not change, so
   `AudioManifest.json` does not change.
4. **Keep the rest** (explore_b, menus, sanctuary, boss, states, stingers) out
   of the bundle and note them in `## Result`. Each needs engine support that
   is its own goal (see "Follow-up goals").

## Acceptance

- All eight biomes' base and layer1 stems are replaced by tracks of at least
  90 s that loop without an audible click.
- Existing tests pass unmodified, including
  `AppleHostTests/AudioEngineMusicLayersTests`, and `scripts/checks.sh
  <worktree> --full` passes.
- Bundle size growth is reported (48 kHz stereo 16-bit is ~11.5 MB per minute;
  consider AAC in CAF if the growth is too large, and record the decision in
  PLAN.md).
- macOS app launch: the new music plays in the first two biomes and crossfades
  between them; report it as unverified if no output device is available.
- No showcase scenario: audio only, and scenario MP4s carry no sound.

## Follow-up goals (not in this goal)

- Rotate `explore_a` / `explore_b` per biome (manifest variants, random but
  seeded pick on level entry).
- Menu, sanctuary, sandbox and run-summary music (a music source that is not
  a biome).
- Stinger playback on run start, level exit, perk, new best, death.
- Boss phase music, once `creature-boss-encounters` exists.
- If layering `combat` over `explore_a` clashes in practice, switch
  `audio-music-layer-intensity` to a crossfade between the two.

## Non-goals

Composed or licensed music, SFX, changes to `Sources/SimulationCore`, more
than two layers per biome.
