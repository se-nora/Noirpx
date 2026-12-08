# First-pass AI background music for Noirpx (MusicGen, local GPU).
#
# Design notes, track roles and where each track plays: docs/music-bgm-plan.md.
# Goal that runs this: Goals/Planning/music-bgm-generate.md.
#
# Every Gen line below is one generation command. Loops are generated with
# generate_audio.py's sliding window and --loop (end blended into start), so a
# 120 s loop is one continuous piece, not a 30 s clip repeated.
#
# Usage (PowerShell 7, from anywhere):
#   .\scripts\generate-music-bgm.ps1                         # everything, skips files that exist
#   .\scripts\generate-music-bgm.ps1 -Only 'biome/surface/*' # one group (wildcards)
#   .\scripts\generate-music-bgm.ps1 -Only 'sting/*' -Force  # regenerate
#   .\scripts\generate-music-bgm.ps1 -Model facebook/musicgen-small  # fast rough pass
#   .\scripts\generate-music-bgm.ps1 -DryRun                 # print the commands only
#
# A seed reproduces a take; for another take of the same track pass -SeedOffset 1000.

param(
    [string]   $Generator  = "D:\Noirpx\generate_audio.py",
    [string]   $OutDir     = "D:\Noirpx\output\music",
    [string]   $Model      = "facebook/musicgen-medium",
    [double]   $Guidance   = 3.5,
    [string[]] $Only       = @(),
    [int]      $SeedOffset = 0,
    [switch]   $Force,
    [switch]   $DryRun
)

$ErrorActionPreference = "Stop"
$LoopSuffix  = ", instrumental, no vocals, video game soundtrack, seamless loop"
$StingSuffix = ", instrumental, no vocals, short video game music sting, clear ending"
$Log = Join-Path $OutDir "prompts.tsv"

function Gen {
    param(
        [Parameter(Mandatory)] [string] $Name,     # relative path without extension
        [Parameter(Mandatory)] [double] $Seconds,
        [Parameter(Mandatory)] [int]    $Seed,
        [Parameter(Mandatory)] [string] $Prompt,
        [switch] $Sting                             # one-shot, not looped
    )
    if ($Only.Count -gt 0 -and -not ($Only | Where-Object { $Name -like $_ })) { return }

    $out = Join-Path $OutDir ($Name.Replace('/', '\') + ".wav")
    if ((Test-Path $out) -and -not $Force) { Write-Host "skip  $Name (exists)"; return }

    $full = $Prompt + ($(if ($Sting) { $StingSuffix } else { $LoopSuffix }))
    $seed = $Seed + $SeedOffset
    $cmd = @($Generator, "--prompt", $full, "--seconds", "$Seconds", "--seed", "$seed",
             "--model", $Model, "--guidance", "$Guidance", "--output", $out)
    if (-not $Sting) { $cmd += @("--loop", "--loop-crossfade", "4", "--loop-search", "2") }

    if ($DryRun) { Write-Host ("python " + (($cmd | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }) -join ' ')); return }

    New-Item -ItemType Directory -Force (Split-Path $out) | Out-Null
    Write-Host "==> $Name ($Seconds s, seed $seed)" -ForegroundColor Cyan
    & python @cmd
    if ($LASTEXITCODE -ne 0) { Write-Warning "FAILED: $Name"; return }
    if (-not (Test-Path $Log)) { "name`tseconds`tseed`tmodel`tguidance`tprompt" | Set-Content $Log }
    "$Name`t$Seconds`t$seed`t$Model`t$Guidance`t$full" | Add-Content $Log
}

# ============================================================== BIOMES
# Order = descent order. Per biome: explore_a (engine "base" stem),
# explore_b (variation, rotated with a), combat (engine "layer1" / intensity).
# All three share one key and tempo so they can crossfade or layer.

# --- 1 Mossy Surface: D dorian, 84 bpm. Curious first steps, earthy, light danger.
Gen biome/surface/explore_a 120 1101 "mossy cave entrance exploration, D dorian, 84 bpm, plucked kalimba melody, warm analog pads, soft brushed drums, gentle dripping textures, curious and adventurous, lo-fi"
Gen biome/surface/explore_b 150 1102 "earthy cave wandering, D dorian, 84 bpm, fingerpicked acoustic guitar, breathy wooden flute, soft hand percussion, roots and moss, slightly mysterious, lo-fi"
Gen biome/surface/combat     90 1103 "tense cave skirmish, D dorian, 84 bpm, driving tom drums, staccato plucked strings, pulsing synth bass, urgent but light"

# --- 2 Collapsed Mine: A minor, 76 bpm. Dusty, abandoned, creaking timber.
Gen biome/mine/explore_a     120 1201 "abandoned collapsed mine exploration, A minor, 76 bpm, detuned music box, low cello drone, distant metallic clanks as percussion, dusty and eerie"
Gen biome/mine/explore_b     150 1202 "creaking mine tunnels, A minor, 76 bpm, slow tremolo electric guitar, hollow wooden knocks, dark ambient pads, lonely harmonica in the distance, western noir"
Gen biome/mine/combat         90 1203 "frantic mine fight, A minor, 76 bpm, pounding metal percussion, aggressive low string ostinato, gritty distorted bass, urgent"

# --- 3 Coal Works: E phrygian, 96 bpm. Industrial, soot, machinery.
Gen biome/coal/explore_a     120 1301 "industrial coal works, E phrygian, 96 bpm, rhythmic anvil hits, chugging low synth bass, hissing steam textures, gritty and mechanical, dark"
Gen biome/coal/explore_b     150 1302 "smoky furnace halls, E phrygian, 96 bpm, slow factory machinery groove, baritone saxophone drone, muffled kick drum, soot and heat, noir industrial"
Gen biome/coal/combat         90 1303 "relentless industrial battle, E phrygian, 96 bpm, heavy metallic percussion, distorted bass synth, hammering rhythm, aggressive"

# --- 4 Flooded Galleries: F# minor, 70 bpm. Submerged, drifting, wet.
Gen biome/flooded/explore_a  120 1401 "flooded underground galleries, F sharp minor, 70 bpm, chorused electric piano, dub delay echoes, submerged pads, slow sub bass, drifting and wet"
Gen biome/flooded/explore_b  150 1402 "sunken halls ambient, F sharp minor, 70 bpm, glassy harp arpeggios, deep synth swells, soft muffled drums, calm but lonely"
Gen biome/flooded/combat      90 1403 "tense underwater chase, F sharp minor, 70 bpm, deep pulsing bass, filtered breakbeat drums, sharp sonar-like synth stabs, urgent"

# --- 5 Frozen Vault: B minor, 64 bpm. Cold, sparse, ancient (falling-ice hazard).
Gen biome/frozen/explore_a   120 1501 "frozen vault exploration, B minor, 64 bpm, glass celesta, crystalline bells, airy synth choir pad, sparse and cold, wide reverb, ancient silence"
Gen biome/frozen/explore_b   150 1502 "icy cavern stillness, B minor, 64 bpm, bowed glass harmonics, slow solo violin, soft wind-like noise pad, fragile and haunting"
Gen biome/frozen/combat       90 1503 "frost battle, B minor, 64 bpm half time, icy staccato strings, heavy timpani with reverb, sharp bell hits, cold and intense"

# --- 6 Fungal Hollow: C minor, 88 bpm. Organic, strange, psychedelic.
Gen biome/fungal/explore_a   120 1601 "fungal hollow exploration, C minor, 88 bpm, bubbly marimba, wobbling detuned synth, organic clicky percussion, psychedelic and strange, spores drifting"
Gen biome/fungal/explore_b   150 1602 "dreamy mushroom grove, C minor, 88 bpm, warped tape flute, squelchy analog synth, slow swaying groove, hypnotic and woozy"
Gen biome/fungal/combat       90 1603 "chaotic fungal fight, C minor, 88 bpm, frantic wooden percussion, acid squelch bassline, twitchy arpeggios, unsettling"

# --- 7 Ember Shafts: G minor, 110 bpm. Heat, lava, danger rising.
Gen biome/ember/explore_a    120 1701 "ember shafts exploration, G minor, 110 bpm, low taiko pulses, smoldering distorted bass drone, tense string ostinato, heat shimmer, dangerous"
Gen biome/ember/explore_b    150 1702 "volcanic depths, G minor, 110 bpm, rumbling low brass, crackling granular textures, slow tribal frame drums, ominous heat"
Gen biome/ember/combat        90 1703 "inferno battle, G minor, 110 bpm, thunderous taiko and war drums, distorted guitar riff, fast strings, epic and furious"

# --- 8 Crystal Lab: C# minor, 100 bpm. Arcane machinery, precise, eerie.
Gen biome/crystallab/explore_a 120 1801 "crystal alchemy laboratory, C sharp minor, 100 bpm, arpeggiated analog synth, glassy FM bells, precise electronic beat, eerie and arcane"
Gen biome/crystallab/explore_b 150 1802 "abandoned arcane lab, C sharp minor, 100 bpm, bubbling glass textures, slow pulsing synth bass, haunting theremin-like lead, cold mystery"
Gen biome/crystallab/combat     90 1803 "arcane machine battle, C sharp minor, 100 bpm, fast sequenced synth bass, glitchy drum machine, shimmering crystal stabs, intense"

# ============================================================== MENUS AND SAFE SPACES

# --- Title screen: D minor, 72 bpm. The game's identity: dark noir, lo-fi, descent.
Gen title/main_theme   150 2001 "dark mysterious main theme for a pixel cave descent game, D minor, 72 bpm, slow lo-fi synth pads, lonely plucked melody, deep sub drone, distant bell, warm tape hiss, noir atmosphere"
Gen title/nocturne     150 2002 "melancholic noir nocturne, D minor, 72 bpm, soft felt piano, muted trumpet far away, vinyl crackle, brushed drums, rainy night, lo-fi"

# --- Run loading screen: same key as title so it flows from it.
Gen loading/descent_hum 60 2101 "suspenseful low pulse, D minor, 72 bpm, ticking clock-like percussion, slowly rising filtered synth drone, anticipation, minimal"

# --- Sanctuary (between levels): F major, 68 bpm. Safety, shop, then the pull downward.
Gen sanctuary/hearth    180 2201 "warm safe haven, F major, 68 bpm, soft rhodes chords, gentle kalimba, cozy hearth warmth, brushed snare, calm rest between dangers, lo-fi"
Gen sanctuary/merchant  150 2202 "cozy shop music, F major, 68 bpm, plucked nylon guitar, playful marimba melody, soft upright bass, light shuffle, curious and friendly"
Gen sanctuary/threshold 150 2203 "bittersweet calm before the descent, F major, 68 bpm, music box, airy synth pad, slow swelling strings, hopeful but uneasy, lo-fi warmth"

# --- Sandbox showcase mode: light, experimental, not tied to danger.
Gen sandbox/workshop_a  150 2301 "playful experimental workshop, C major, 92 bpm, quirky plucked synths, marimba, soft beat, tinkering and curious, lo-fi"
Gen sandbox/workshop_b  150 2302 "chill science sandbox, A minor, 85 bpm, mellow lo-fi hip hop beat, rhodes piano, vinyl crackle, relaxed and thoughtful"

# ============================================================== ENCOUNTERS AND STATES

# --- Boss (creature-boss-encounters goal): D minor, 120 bpm, one track per phase.
Gen boss/phase1          90 3001 "ominous boss encounter, D minor, 120 bpm, massive low brass, pounding war drums, dark church organ, menacing and heavy"
Gen boss/phase2          90 3002 "escalating boss battle, D minor, 120 bpm, frantic strings, distorted synth bass, relentless double kick drums, dark organ stabs, climactic"
Gen boss/phase3          90 3003 "desperate final boss phase, D minor, 120 bpm, chaotic orchestral hits, screaming synth lead, blast beat drums, overwhelming and epic"

# --- Overlay states, mixed over (or ducking) the biome music.
Gen state/low_health     60 3101 "heartbeat-like low pulse, 60 bpm, muffled dark drone, fragile high sine tone, dread and exhaustion, minimal"
Gen state/world_event    60 3102 "warning tension, 120 bpm, rumbling low drums, rising alarm-like synth pulses, impending collapse, urgent"

# --- Death summary screen: D minor, 66 bpm. Reflective, invites another run.
Gen run_summary/elegy    120 3201 "melancholic elegy, D minor, 66 bpm, solo felt piano, soft cello, tape warble, reflective and sad, lo-fi"
Gen run_summary/aftermath 120 3202 "quiet aftermath, D minor, 66 bpm, music box, warm pads, distant bells, gentle acceptance, try again"

# ============================================================== STINGERS (one-shots)
Gen sting/run_start       6 4001 -Sting "short ominous opening sting, D minor, low drum hit, rising synth swell, descent begins"
Gen sting/level_complete  8 4002 -Sting "short triumphant sting, F major, bright bells, warm brass chord, relief"
Gen sting/perk_taken      4 4003 -Sting "short magical power-up sting, sparkling arpeggio, shimmering chime"
Gen sting/new_best        5 4004 -Sting "short victorious fanfare sting, bright synth brass, rising arpeggio, celebration"
Gen sting/boss_appears    6 4005 -Sting "short menacing sting, D minor, huge low brass hit, deep impact, dread"
Gen sting/boss_defeated  10 4006 -Sting "short heroic victory sting, D major, full orchestra chord, timpani roll, triumphant resolve"
Gen sting/death           6 4007 -Sting "short tragic sting, D minor, descending piano notes, low string swell, fading"

Write-Host "Done. Outputs in $OutDir, prompts logged to $Log" -ForegroundColor Green
