---
id: music-bgm-generate
title: Generate first-pass AI background music and replace the 10 s biome stems
status: planning
priority: 40
complexity: 4
track: noita
depends: []
blocked-by: [needs the Windows RTX 2080 Ti machine with ACE-Step (scripts/audio-gen/setup-ace.ps1) and a person to listen to the takes]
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
state and run-summary tracks and seven stingers. 46 files, all loops 60-180 s.
`scripts/generate-music-bgm.ps1` holds the generation command for each one.

## Scope

1. **Generate** on the Windows GPU machine (PowerShell 7):
   `.\scripts\generate-music-bgm.ps1` (outputs to `.audio-out\music`,
   prompt log in `prompts.tsv`; setup in `docs/audio-generation.md`). Skips existing files, so it can be stopped and
   resumed. Generate the eight biomes first (`-Only 'biome/*'`).
2. **Audition** each track: the loop seam is inaudible, there are no vocals,
   the mood fits the scene, `combat` sits in the same key and tempo as its
   `explore_a`. Regenerate failures with `-Only <name> -Force -SeedOffset
   <n>`. Record keepers and rejected seeds in `## Result`.
3. **Commit the takes as assets**: the final loops and stingers as AAC in
   `Assets/audio/music/<group>/<name>.m4a` (192 kbps, 48 kHz stereo, stored
   with Git LFS through `Assets/audio/music/.gitattributes`), with
   `Assets/audio/music/manifest.json` recording prompt, seed, key, bpm, cover
   source and, for loops, the loop region (`loop_start_frame`,
   `loop_frames`). Each loop is padded with 1 s of wrapped audio on both
   sides so AAC priming and tail padding never fall inside the loop. Raw tracks and test takes stay out.
4. Playing them in the game is `music-bgm-integrate` (AAC `.m4a` in the
   bundle, streamed music, biome stems, screen music).

## Acceptance

- 46 tracks in `Assets/audio/music/`, every loop at least 60 s and looping
  without an audible click, each listed in `manifest.json`.
- `*.m4a` there is stored in LFS (`git lfs ls-files` lists them).
- No app code or bundle change; no showcase scenario (assets only).

## Non-goals

Composed or licensed music, SFX, changes to `Sources/SimulationCore`, more
than two layers per biome.
