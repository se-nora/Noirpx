# Music: first-pass AI BGM plan

A first pass at background music, made with local ACE-Step 1.5 to get a feel for
the game's sound. It does not replace composed music. The exact prompts, lengths
and seeds are in [`scripts/generate-music-bgm.ps1`](../scripts/generate-music-bgm.ps1)
(one `Gen` line per track); this page covers the design behind them. The goal
that generates and integrates the tracks is
[`Goals/Planning/music-bgm-generate.md`](../Goals/Planning/music-bgm-generate.md).

## Why more than one track per scene

A biome level runs several minutes and the run revisits the same biome on
every new run. One short loop, heard over and over, gets tiring fast: today's
stems in `AppleHost/Resources/Audio/music-*.caf` are 10 s each. So:

- Each biome gets **two exploration tracks** (`explore_a`, `explore_b`) to
  rotate, plus **one combat track** (`combat`) for the intensity layer.
- Menus and safe spaces get two or three tracks each.
- Loops are long: 120-180 s for exploration and safe spaces, 90 s for combat
  and boss (fights are shorter and busier, so repetition is less noticeable),
  60 s for overlay states. ACE-Step generates each track at full length in one
  pass, so each loop is one continuous piece.
- Every looped track goes through `--loop` (4 s end-to-start blend, cut point
  picked within 2 s of the target length to match the rhythm).

## Musical identity

The common thread is "noir lo-fi underground": warm analog pads, tape and vinyl
texture, sparse melodies, low drones. Each biome adds its own instruments on
top. All tracks of one scene share one **key and tempo**, so crossfades and
layered stems stay in tune and in time as far as the model follows them
(it follows them loosely; listen before shipping).

| Scene | Key | BPM | Character | Tracks |
|---|---|---|---|---|
| Title | D minor | 72 | Main identity, dark noir, lo-fi | `title/main_theme` 150 s, `title/nocturne` 150 s |
| Loading | D minor | 72 | Rising anticipation, flows out of the title | `loading/descent_hum` 60 s |
| 1 Mossy Surface | D dorian | 84 | Curious first steps, kalimba, earthy | explore_a 120, explore_b 150, combat 90 |
| 2 Collapsed Mine | A minor | 76 | Dusty, eerie, music box, metal clanks | explore_a 120, explore_b 150, combat 90 |
| 3 Coal Works | E phrygian | 96 | Industrial, anvil, steam, soot | explore_a 120, explore_b 150, combat 90 |
| 4 Flooded Galleries | F# minor | 70 | Submerged, dub echoes, drifting | explore_a 120, explore_b 150, combat 90 |
| 5 Frozen Vault | B minor | 64 | Cold, sparse, glass bells, ancient | explore_a 120, explore_b 150, combat 90 |
| 6 Fungal Hollow | C minor | 88 | Organic, psychedelic, marimba, squelch | explore_a 120, explore_b 150, combat 90 |
| 7 Ember Shafts | G minor | 110 | Heat, taiko, distorted drones | explore_a 120, explore_b 150, combat 90 |
| 8 Crystal Lab | C# minor | 100 | Arcane machinery, arpeggios, FM bells | explore_a 120, explore_b 150, combat 90 |
| Sanctuary | F major | 68 | Safety, shop, the pull downward | `hearth` 180, `merchant` 150, `threshold` 150 |
| Sandbox | C major / A minor | 92 / 85 | Playful tinkering, no danger | `workshop_a` 150, `workshop_b` 150 |
| Boss | D minor | 120 | One track per phase, escalating | `phase1`, `phase2`, `phase3`, 90 s each |
| Overlay states | - | 60 / 120 | Over or ducking the biome music | `state/low_health` 60, `state/world_event` 60 |
| Run summary | D minor | 66 | Reflective, invites another run | `elegy` 120, `aftermath` 120 |
| Stingers | various | - | One-shots, not looped | run_start, level_complete, perk_taken, new_best, boss_appears, boss_defeated, death (4-10 s) |

Title, loading, boss, death sting and run summary all sit in D minor: the run
starts and ends in the same key. The sanctuary is the only major-key place in
the descent.

## Where each track plays

| Track | Trigger in the game | Engine support today |
|---|---|---|
| `biome/<slug>/explore_a` | Level in that biome | Yes: becomes `music-<slug>-base` |
| `biome/<slug>/combat` | Combat intensity rises | Yes once `audio-music-layer-intensity` lands: `music-<slug>-layer1` |
| `biome/<slug>/explore_b` | Rotates with explore_a | No: needs variant rotation |
| `title/*`, `loading/*`, `sandbox/*`, `run_summary/*` | Menu screens | No: music only plays per biome |
| `sanctuary/*` | Between levels (`.ambientStop` today) | No |
| `boss/*` | `creature-boss-encounters` (not built yet) | No |
| `state/low_health` | Health below a threshold | No |
| `state/world_event` | `world-dynamic-events` gas sweeps, collapses | No |
| `sting/*` | Run start, level exit, perk, new best, boss, death | No |

Biome slugs match `AudioEngine.biomeSlug(for:)`: surface, mine, coal,
flooded, frozen, fungal, ember, crystallab.

## Generator and known limits

The tracks are made with ACE-Step 1.5 (`scripts/audio-gen/`, turbo model;
setup and workflow in [audio-generation.md](audio-generation.md)). Key and tempo go in as `--key` / `--bpm`. ACE-Step only knows
major and minor keys, so dorian and phrygian biomes are passed as their minor
key and keep the mode word in the prompt.

- **Layering.** The engine plays base and layer1 together, in sync. Each
  `combat` track is a cover of its biome's `explore_a` take
  (`--source explore_a.raw.wav`, strength 0.3, noise 0; at 0.7 the combat take stayed as calm as explore_a, and doubling the bpm made no audible difference). It reuses the
  explore_a loop point, so both tracks have the same length and beat grid. If
  they still clash when layered, crossfade between them instead (a change to
  `audio-music-layer-intensity`'s mixing rule).
- **Length.** Because combat reuses explore_a's loop point, it is as long as
  explore_a (about 120 s), not the 90 s the table lists.
- **Format.** Output is 48 kHz stereo WAV, the same rate and channels as the
  bundled stems. The repo keeps them as AAC `.m4a` (`Assets/audio/music/`, Git
  LFS), the format the game ships; loops carry 1 s of wrapped padding and
  `manifest.json` gives the loop region to play (`music-bgm-integrate`).
- **Stingers.** ACE-Step's minimum length is 10 s; trim and fade by ear.
- **Licence.** ACE-Step 1.5 is MIT licensed, so commercial use is allowed.
- **Cost.** About 80 minutes of audio, one model load per track.
