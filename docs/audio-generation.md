# Generating music with ACE-Step (Windows)

The tools in `scripts/audio-gen/` make the game's AI music on a Windows PC
with an NVIDIA GPU (tested on an RTX 2080 Ti, 11 GB). They are offline
tooling: nothing here is built into the app. Track design, prompts and where
each track plays are in [music-bgm-plan.md](music-bgm-plan.md).

| File | Purpose |
|------|---------|
| `scripts/audio-gen/setup-ace.ps1` | One-time install of ACE-Step 1.5 (clone at a pinned commit, `uv sync`) |
| `scripts/audio-gen/generate-music-ace.ps1` | Runs `generate_music_ace.py` with ACE-Step's Python |
| `scripts/audio-gen/generate_music_ace.py` | Generator CLI: text to music, covers, repaint, loops, chunked long covers, `--jobs` batches |
| `scripts/audio-gen/audio_loop.py` | Loop-point search and crossfade helpers |
| `scripts/audio-gen/export-music.ps1` | Encodes kept takes to AAC `.m4a` in `Assets/audio/music` with `manifest.json` |
| `scripts/audio-gen/export_music.py`, `mf_transcode.ps1` | The encoder behind it (Windows Media Foundation AAC) |
| `scripts/generate-music-bgm.ps1` | The game's track list: one `Gen` line per track |
| `scripts/generate-sfx.ps1`, `scripts/audio-gen/generate_sfx.py` | Sound effects with Stable Audio 3 ([sfx-plan.md](sfx-plan.md)) |
| `scripts/audio-gen/sfx_qa.py` | Scores SFX takes (prompt match, noise, loop seam and drift), re-rolls failures |
| `scripts/audio-gen/export-sfx.ps1`, `export_sfx.py` | Encodes SFX takes to `.m4a` in `Assets/audio/sfx/<category>` with `manifest.json` |

## Setup (once)

Needs git and [uv](https://docs.astral.sh/uv/) (`winget install astral-sh.uv`).

```powershell
.\scripts\audio-gen\setup-ace.ps1
```

ACE-Step goes to `%LOCALAPPDATA%\Noirpx\ACE-Step-1.5`, outside the repo and
shared by all worktrees. To use another place (or an existing checkout), set
`ACE_STEP_ROOT` to it, or pass `-AceRoot`. The model weights (~10 GB) download
into `<ACE_STEP_ROOT>\checkpoints` on the first generation. ACE-Step 1.5 is
MIT licensed.

Sound effects use a second tool, Stable Audio 3 Medium, with its own
environment ([sfx-plan.md](sfx-plan.md) has the catalog and design):

```powershell
.\scripts\audio-gen\setup-sfx.ps1
```

It goes to `%LOCALAPPDATA%\Noirpx\stable-audio-3` (or `STABLE_AUDIO_3_ROOT`,
or `-Root`). The weights are gated on Hugging Face: accept the licence on
https://huggingface.co/stabilityai/stable-audio-3-medium (and on
https://huggingface.co/stabilityai/SAME-L if asked) and log in once with
`hf auth login`; they download into the Hugging Face cache on the first run.
Commercial use needs a free registration with Stability AI
([audio-licences.md](audio-licences.md)).

## Generate

```powershell
.\scripts\generate-music-bgm.ps1 -DryRun                    # print every job
.\scripts\generate-music-bgm.ps1                            # all missing tracks
.\scripts\generate-music-bgm.ps1 -Only 'sting/*' -Force -SeedOffset 100   # new takes
```

Output goes to `.audio-out\music\` in the worktree (gitignored), or to
`$env:NOIRPX_AUDIO_OUT\music`, or to `-OutDir`. Each loop has `<name>.wav`
(the loop), `<name>.raw.wav` (the untouched take) and `<name>.loop.json` (loop
point, prompt, seed). `prompts.tsv` logs every take that was made.

All selected tracks go into one `jobs.jsonl` and one generator process, so the
models load once (about a minute) instead of once per track; `-OneByOne` runs
a process per track. A failed track is reported and the run goes on.

Combat tracks are covers of their biome's `explore_a` and reuse its loop
point, so the two line up beat for beat. A run renders `explore_a` before its
combat cover.

Sound effects:

```powershell
.\scripts\generate-sfx.ps1 -DryRun                     # print every job
.\scripts\generate-sfx.ps1                             # all missing takes
.\scripts\generate-sfx.ps1 -Only 'ui/confirm' -Force -SeedOffset 1000   # new takes
& $py scripts\audio-gen\sfx_qa.py --fix --rounds 3    # score, re-roll failures
```

`$py` is `<STABLE_AUDIO_3_ROOT>\.venv\Scripts\python.exe`. Takes land in
`.audio-out\sfx\<category>\` (or `NOIRPX_AUDIO_OUT\sfx`) with a sidecar
`.json` / `.loop.json` each; `sfx_qa.py` writes `qa.tsv` there.

## Export to the repo

After listening and regenerating what is not good enough:

```powershell
.\scripts\audio-gen\export-music.ps1 -From <output\music>
```

It writes `Assets/audio/music/<group>/<name>.m4a` (AAC 192 kbps, 48 kHz
stereo) and `manifest.json`, decodes each file again and stops if it does not
match the source. AAC pads the end of a stream and softens its first
milliseconds, so loops are stored with 1 s of their own audio wrapped on each
side; play only the region `loop_start_frame` .. `+ loop_frames` from the
manifest to loop seamlessly. Folders named `_test` are skipped.

Sound effects export the same way, after `sfx_qa.py` has written `qa.tsv`.
The source must hold every take of the catalog, or nothing is written (so a
fresh clone cannot empty the committed set); `-Partial` exports only the takes
present and keeps the rest:

```powershell
.\scripts\audio-gen\export-sfx.ps1
```

It writes `Assets/audio/sfx/<category>/<take>.m4a` (AAC 192 kbps, 44.1 kHz
stereo) and `Assets/audio/sfx/manifest.json` with each take's sound, event,
prompt, seed and QA score, and leaves the WAVs in `Assets/audio/sfx/` itself
alone. Every file starts with padding the game skips: a one-shot plays from
`start_frame` (2048 frames of silence protect its attack, which the encoder
would otherwise flatten), and a loop plays `loop_start_frame` ..
`+ loop_frames` repeatedly.

`Assets/audio/music/*.m4a` and `Assets/audio/sfx/**/*.m4a` are stored with Git
LFS (a `.gitattributes` in each folder). After cloning, run `git lfs install`
once (macOS: `brew install git-lfs`), or the files are small pointer files.
