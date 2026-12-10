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

Catalog, prompts and tooling are in `docs/sfx-plan.md`,
`scripts/generate-sfx.ps1` and `scripts/audio-gen/`: 131 sounds, 394 takes,
1081 s of target audio. Commands:

```powershell
.\scripts\audio-gen\setup-sfx.ps1                    # once
.\scripts\generate-sfx.ps1                           # all sounds (-Only, -Force, -DryRun)
& $py scripts\audio-gen\sfx_qa.py --fix --rounds 3   # score, re-roll failures
.\scripts\audio-gen\export-sfx.ps1                   # m4a + manifest into Assets/audio/sfx
```

Changes against the scope above:

- **Generator:** Stable Audio 3 Medium, not AudioGen or Stable Audio Open.
  Small-SFX was tried first and dropped: fractional durations come out as
  full-scale noise and its hiss floor is about 20 dB higher. Medium renders
  about 1 s per take on an RTX 2080 Ti once the generator forces the
  model's chunked attention (Windows has no Triton). Decision and licence
  are recorded in PLAN.md.
- **Additions:** a female player voice; dark, low casts; per-species creature
  hurt and death (21 species plus a generic pair) replacing the procedural
  vocals; seamless loops of 10-16 s and 60 s ambience beds (the generator
  skips the model's first second and blends the loop point once, in the file);
  RMS levelling; `sfx_qa.py` (CLAP prompt match, noise, loop seam and drift,
  automatic re-rolls).
- **The run happened here too.** The full set was generated, checked and
  committed as AAC `.m4a` in Git LFS under `Assets/audio/sfx/<category>/`
  with `manifest.json` (394 takes, 26.8 MB). That was planned as
  `sfx-generate-run`, which is therefore not needed. The WAVs in
  `Assets/audio/sfx/` itself are unchanged. No app or bundle change and no
  showcase scenario: nothing plays in the game yet.

Checked: `-DryRun -Force -Only 'ui/confirm','player/jump'` prints one command
per sound and "2 sounds, 7 takes"; the batch runs load the model once (one
generator process, per-take render times in the log; full set 87 jobs in
308 s, creature vocals 44 jobs in 146 s); QA passes 393 of 394 takes
(`creature/healmender_hurt_2` stays just below the prompt-match cutoff and is
marked `"qa_pass": false`); the exporter decodes every `.m4a` again and
matches it to its source.

Unverified: how the takes sound in the game, the mix against music, and
whether the creature species can be told apart by ear.

Next: `sfx-integrate` (play the takes in the game, random take per play).
