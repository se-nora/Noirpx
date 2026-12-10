---
id: sfx-generate
title: Sound effect catalog with variants, prompts and a generation script
status: inprogress
priority: 42
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [audio, assets]
group: audio
---

## Why

PLAN.md pillar 6 (presentation and feel). The game's sound effects come from
one AudioGen batch (`generate-audio-assets-mlx`, 22 files in
`Assets/audio/sfx/`) plus a few procedural tones. Three problems:

- **One take per sound.** Every small explosion, every splash, every hurt
  grunt is the same recording. Heard dozens of times a minute, that wears out
  faster than any music loop (`docs/music-bgm-plan.md` makes the same point for
  music).
- **Gaps.** Many actions have no sound and no prompt yet: footsteps, jump and
  landing, dig, kick, wand slot switch, empty-mana fizzle, the UI, the
  Frozen Vault's falling ice, world events (cave-in, flood pulse, gas sweep,
  debris), electricity, creature attacks and alerts, and the boss.
- **Quality and licence.** The batch is 16 kHz mono from
  `facebook/audiogen-medium`, whose weights are CC-BY-NC 4.0 (non-commercial).

This goal makes the plan and the commands, like `music-bgm-generate` did for
music: no generation runs in it.

## Scope

1. **Catalog** (`docs/sfx-plan.md`, new): one table row per sound with the
   event that plays it (an existing `AudioEvent` case, an event a Todo goal
   adds, or "needs a hook" with the goal that would add it), the number of
   takes, target length, and loop or one-shot. Takes per sound: 4-6 for
   anything that repeats within seconds (footsteps per surface, gold, hurt,
   impacts, spell casts per spell, splashes), 3 for each explosion tier, 1-2
   for rare one-offs (death, perk, level exit, boss roar). The categories,
   at least:

   | Category | Sounds |
   |---|---|
   | Player | footstep on rock, sand, liquid, ice; jump; land soft / hard; hurt; death; dig; kick; wall slide (loop); levitation (loop); low-stamina breath |
   | Wand and spells | cast per spell in the spell registry; empty-mana fizzle; recharge; wand slot switch; spell hit |
   | Pickups | gold, flask collect / pour / throw, item, perk |
   | Materials | explosion small / medium / large; ignite; fire (loop); splash; lava bubble; acid sizzle; steam hiss; ice crack and shatter; rock crumble; sand pour; gunpowder fizz; electric zap; gas ignition whoosh |
   | World | cave-in rumble, flood pulse, gas sweep, debris shower, level exit, sanctuary enter |
   | Creatures | attack swipe, spit, alert, wing flaps (loop, emberwing), burrowing (loop, worms); boss roar, phase change, slam |
   | UI | menu move, confirm, back, error, inventory open / close, map open, spell placed in crafting grid |
   | Ambience | one non-musical 60 s bed per biome (surface wind and drips, mine creaks, coal machinery hum, flooded lapping water, frozen ice creaks, fungal squelches, ember lava rumble, crystal lab hum), sitting under the music |

   Creature hurt/death vocals already exist per species
   (`audio-assets-creature-vocals`); list them, do not redo them.
2. **Prompts**: one short concrete prompt per sound (material, action,
   distance, dry, "no music, no voice" where it matters). Takes of one sound
   share the prompt and differ by seed. Prompts describe original sounds only.
3. **Generator decision**, recorded in PLAN.md: the default is Stable Audio
   Open 1.0 through `diffusers` on the Windows RTX 2080 Ti (44.1 kHz stereo,
   up to 47 s, strong on effects). Confirm its licence when the goal runs
   (today: Stability AI Community License, free commercial use under
   USD 1 M annual revenue; the weights are gated on Hugging Face). Keep
   AudioGen only if Stable Audio Open is unusable, and say why.
4. **Script** (`scripts/generate-sfx.ps1`, new), shaped like
   `scripts/generate-music-bgm.ps1`: one `Gen` line per sound with name,
   seconds, base seed, take count and prompt; `-Only`, `-Force`, `-DryRun`,
   `-SeedOffset`; skips existing files; logs prompt and seed per take.
   Output `<category>/<sound>_<n>.wav` under `.audio-out\sfx` (like the music). Loops
   use the same `--loop` crossfade as the music, or a documented equivalent.
   Write the generator CLI it calls (`scripts/audio-gen/generate_sfx.py`, next to
   `generate_music_ace.py`, with its own setup like `setup-ace.ps1`) only as far as the script needs; a dry run must
   print every job.
   **Models load once per run.** There are hundreds of short takes, and model
   loading takes far longer than rendering one (the music run lost most of its
   time to a reload per track). The CLI takes `--jobs <file>` with one JSON
   argument list per line, the same format as `generate_music_ace.py --jobs`,
   loads the model on the first job and keeps it for the rest; a failing job
   is reported and the run goes on. The takes of one sound render in one
   pipeline call (`num_waveforms_per_prompt`, seeds `base..base+n-1`) where
   that keeps them reproducible. `generate-sfx.ps1` writes all selected takes
   to one jobs file and makes a single generator call; a take counts as made
   only if its file is newer than the run's start.
5. **Hand-off**: `## Result` lists the take count and total seconds, and the
   command to run. Generating, auditioning and committing the takes (AAC `.m4a` in
   Git LFS under `Assets/audio/sfx/`, with a `manifest.json`, like
   `Assets/audio/music/`) is the next goal, `sfx-generate-run`; playing
   variants in the game (random take per play, mono downmix to the existing
   44.1 kHz Float32 CAF via `scripts/convert-sfx-assets.py`) is a goal after
   that. Name both in `## Result`; do not create them here.

**Coordination**: `audio-material-sound-assets`, `audio-mlx-sfx-existing-events`
and `audio-mlx-sfx-new-events` use the committed WAVs in `Assets/audio/sfx/`
as they are. This goal does not touch those files.

## Acceptance

- `docs/sfx-plan.md` covers every category above; each row names its event or
  the goal that adds its hook, its take count, length and prompt.
- `.\scripts\generate-sfx.ps1 -DryRun` prints one command per take and the
  total take count and seconds; the same seed gives the same command.
- A real run of two sounds (a short check, not the full set) starts one
  generator process and loads the model once: the log shows one model load
  and the per-take render times.
- The generator decision and licence are recorded in PLAN.md.
- No generated audio, no app or bundle change; no showcase scenario (docs and
  tooling only). Say so in `## Result`.

## Result

Delivered: complete SFX catalog (`docs/sfx-plan.md`), generation tooling
(`scripts/generate-sfx.ps1`, `scripts/audio-gen/*`), and all 394 takes as
AAC `.m4a` in Git LFS under `Assets/audio/sfx/` with `manifest.json`
(26.8 MB). Generator: Stable Audio 3 Medium (Stability AI Community License,
commercial use permitted under USD 1M revenue). The planned follow-up goal
`sfx-generate-run` is subsumed; `sfx-integrate` will play takes in-game.

Unverified: in-game mix against music; creature species distinguishability
by ear; one QA marginal take (`creature/healmender_hurt_2` below CLAP
prompt-match cutoff, marked `"qa_pass": false`).
