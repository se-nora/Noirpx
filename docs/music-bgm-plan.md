# Music: first-pass AI BGM plan

A first pass at background music, made with local ACE-Step 1.5 to get a feel for
the game's sound. It does not replace composed music. The exact prompts, lengths
and seeds are in [`scripts/generate-music-bgm.ps1`](../scripts/generate-music-bgm.ps1)
(one `Gen` line per track); this page covers the design behind them. The rules
that pick a track in the game are in
[interfaces/host-and-input.md](interfaces/host-and-input.md) (Music).

## Why more than one track per scene

A biome level runs several minutes and the run revisits the same biome on
every new run. One short loop, heard over and over, gets tiring fast. So:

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
| Overlay states | - | 60 / 120 | Replaces the biome music by crossfade | `state/low_health` 60, `state/world_event` 60 |
| Run summary | D minor | 66 | Reflective, invites another run | `elegy` 120, `aftermath` 120 |
| Stingers | various | - | One-shots, not looped | run_start, level_complete, perk_taken, new_best, boss_appears, boss_defeated, death (4-10 s) |

Title, loading, boss, death sting and run summary all sit in D minor: the run
starts and ends in the same key. The sanctuary is the only major-key place in
the descent.

## Where each track plays

The game bundles these as `AppleHost/Resources/Audio/<asset>.m4a`; `<slug>` is
surface, mine, coal, flooded, frozen, fungal, ember or crystallab.

| Track | Asset | Plays |
|---|---|---|
| `biome/<slug>/explore_a` | `music-<slug>-base` | Level in that biome, for the seeds and levels that do not pick explore_b |
| `biome/<slug>/combat` | `music-<slug>-layer1` | In sync with explore_a, at the music intensity |
| `biome/<slug>/explore_b` | `music-<slug>-base-b` | Level in that biome, for the other seeds and levels |
| `title/main_theme`, `title/nocturne` | `music-title-a`, `music-title-b` | Title screen, alternating per launch |
| `loading/descent_hum` | `music-loading` | Loading screen of a run |
| `sandbox/workshop_a`, `sandbox/workshop_b` | `music-sandbox-a`, `music-sandbox-b` | Sandbox, alternating per visit |
| `run_summary/aftermath`, `run_summary/elegy` | `music-summary-a`, `music-summary-b` | Death summary, alternating |
| `sanctuary/hearth` | `music-hearth` | Sanctuary |
| `state/low_health` | `music-state-low-health` | Level in a biome at low health, in place of the biome music |

`sanctuary/merchant`, `sanctuary/threshold`, `boss/*`, `state/world_event`,
`sting/boss_appears` and `sting/boss_defeated` are not bundled and do not play.

## Generator and known limits

The tracks are made with ACE-Step 1.5 (`scripts/audio-gen/`, turbo model;
setup and workflow in [audio-generation.md](audio-generation.md)). Key and tempo go in as `--key` / `--bpm`. ACE-Step only knows
major and minor keys, so dorian and phrygian biomes are passed as their minor
key and keep the mode word in the prompt.

- **Layering.** The engine plays base and layer1 in sync; layer1's gain
  follows combat intensity (`docs/interfaces/host-and-input.md`, "Music
  intensity"). Each `combat` track is a cover of its biome's `explore_a` take
  (`--source explore_a.raw.wav`, strength 0.3, noise 0; at 0.7 the combat take
  stayed as calm as explore_a, and doubling the bpm made no audible
  difference). It reuses the explore_a loop point, so both tracks have the same
  length and beat grid. If they still clash when layered, crossfade between
  them instead (a change to the music intensity's mixing rule).
- **Length.** Because combat reuses explore_a's loop point, it is as long as
  explore_a (about 120 s), not the 90 s the table lists.
- **Format.** Output is 48 kHz stereo WAV. The repo keeps the tracks as AAC
  `.m4a` (`Assets/audio/music/`, Git LFS), the format the game ships; loops
  carry 1 s of wrapped padding and `manifest.json` gives the loop region to
  play. `scripts/bundle-music-assets.sh` copies the bundled set into the app.
- **Stingers.** ACE-Step's minimum length is 10 s; trim and fade by ear.
- **Licence.** ACE-Step 1.5 is MIT licensed, so commercial use is allowed.
- **Cost.** About 80 minutes of audio, one model load per track.
