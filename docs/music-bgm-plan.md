# Music: first-pass AI BGM plan

A first pass at background music, made with local MusicGen to get a feel for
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
  60 s for overlay states. MusicGen is trained on 30 s windows;
  `generate_audio.py` builds longer tracks with a sliding window, so each loop
  is one continuous piece.
- Every looped track goes through `--loop` (4 s end-to-start blend, cut point
  picked within 2 s of the target length to match the rhythm).

## Musical identity

The common thread is "noir lo-fi underground": warm analog pads, tape and vinyl
texture, sparse melodies, low drones. Each biome adds its own instruments on
top. All tracks of one scene share one **key and tempo**, so crossfades and
layered stems stay in tune and in time as far as MusicGen follows the prompt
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

## Known limits of this approach

- **Layering.** The engine plays base and layer1 together, in sync. Two
  separate MusicGen generations share key and tempo only approximately, so
  `combat` stacked on `explore_a` may clash. If it does, crossfade between
  them (base fades out as the intensity rises) rather than adding the layer.
  That is a change to `audio-music-layer-intensity`'s mixing rule.
- **Format.** `generate_audio.py` writes 32 kHz mono 16-bit WAV. The bundled
  stems are 48 kHz stereo CAF; convert on the Mac with
  `afconvert -f caff -d LEI16@48000 -c 2 in.wav out.caf`.
- **Licence.** MusicGen weights are CC-BY-NC 4.0: fine for prototyping and a
  free game, not for a commercial release.
- **Cost.** About 78 minutes of audio. With `musicgen-medium` on an RTX
  2080 Ti, plan on a few hours; `-Model facebook/musicgen-small` is a faster,
  rougher pass.
