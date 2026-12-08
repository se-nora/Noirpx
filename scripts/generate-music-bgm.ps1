# First-pass AI background music for Noirpx (ACE-Step 1.5, local GPU).
#
# Design notes, track roles and where each track plays: docs/music-bgm-plan.md.
# Goal that runs this: Goals/Planning/music-bgm-generate.md.
#
# The Gen lines are collected into one jobs file (<OutDir>\jobs.jsonl) and
# rendered by a single `generate-music-ace.ps1 --jobs` call, so the models load
# once for the whole run; -OneByOne starts one process per track instead.
# ACE-Step makes the whole track in one pass at 48 kHz stereo, and --loop
# blends the end into the start.
#
# Each biome's combat track is a *cover* of that biome's explore_a take
# (--source explore_a.raw.wav). It reuses the explore_a loop point, so the two
# have the same length and line up beat for beat and can layer or crossfade.
# If explore_a is missing, combat falls back to a fresh text2music track.
#
# Setup (once): scripts\audio-gen\setup-ace.ps1; see docs/audio-generation.md.
# Output goes to <repo>\.audio-out\music (gitignored) unless $env:NOIRPX_AUDIO_OUT
# or -OutDir says otherwise; scripts\audio-gen\export-music.ps1 then encodes the
# kept takes into Assets/audio/music.
#
# Usage (PowerShell 7, from anywhere):
#   .\scripts\generate-music-bgm.ps1                          # everything, skips files that exist
#   .\scripts\generate-music-bgm.ps1 -Only 'biome/surface/*'  # one group (wildcards)
#   .\scripts\generate-music-bgm.ps1 -Only 'sting/*' -Force   # regenerate
#   .\scripts\generate-music-bgm.ps1 -DryRun                  # print the commands only
#
# A seed reproduces a take; for another take of the same track pass -SeedOffset 1000.

param(
    [string]   $Generator     = (Join-Path $PSScriptRoot "audio-gen\generate-music-ace.ps1"),
    [string]   $OutDir        = $(if ($env:NOIRPX_AUDIO_OUT) { Join-Path $env:NOIRPX_AUDIO_OUT "music" } else { Join-Path $PSScriptRoot "..\.audio-out\music" }),
    [string]   $Model         = "acestep-v15-turbo",
    [double]   $CoverStrength = 0.3,   # how long explore_a's structure guides combat (higher = calmer, closer to explore_a)
    [double]   $CoverNoise    = 0.0,   # 0 = new performance; higher keeps explore_a's actual sound
    [string[]] $Only          = @(),
    [int]      $SeedOffset    = 0,
    [switch]   $Force,
    [switch]   $DryRun,
    [switch]   $OneByOne       # one generator process per track (models reload every time)
)

$ErrorActionPreference = "Stop"
$OutDir = [System.IO.Path]::GetFullPath($OutDir)
$LoopSuffix  = ", instrumental video game soundtrack"
$StingSuffix = ", instrumental, short video game music sting, clear ending"
$Log = Join-Path $OutDir "prompts.tsv"
$script:Failed = @()
$script:Jobs = @()       # tracks for the single batch call (unless -OneByOne)

function Gen {
    param(
        [Parameter(Mandatory)] [string] $Name,     # relative path without extension
        [Parameter(Mandatory)] [double] $Seconds,
        [Parameter(Mandatory)] [int]    $Seed,
        [Parameter(Mandatory)] [string] $Prompt,
        [string] $Key = "",                         # "D minor" etc. (ACE knows major/minor only)
        [int]    $Bpm = 0,
        [string] $CoverOf = "",                     # name of a track to cover (combat)
        [switch] $Sting                             # one-shot, not looped
    )
    if ($Only.Count -gt 0 -and -not ($Only | Where-Object { $Name -like $_ })) { return }

    $out = Join-Path $OutDir ($Name.Replace('/', '\') + ".wav")
    if ((Test-Path $out) -and -not $Force) { Write-Host "skip  $Name (exists)"; return }

    $full = $Prompt + ($(if ($Sting) { $StingSuffix } else { $LoopSuffix }))
    $seed = $Seed + $SeedOffset
    $cmd = @("--prompt", $full, "--seconds", "$Seconds", "--seed", "$seed",
             "--model", $Model, "--output", $out)
    if ($Key) { $cmd += @("--key", $Key) }
    if ($Bpm -gt 0) { $cmd += @("--bpm", "$Bpm") }
    if (-not $Sting) { $cmd += @("--loop", "--loop-crossfade", "4", "--loop-search", "2") }
    if ($CoverOf) {
        $src = Join-Path $OutDir ($CoverOf.Replace('/', '\') + ".raw.wav")
        $srcWav = Join-Path $OutDir ($CoverOf.Replace('/', '\') + ".wav")
        $madeEarlier = @($script:Jobs | Where-Object { $_.Out -eq $srcWav }).Count -gt 0
        if ((Test-Path $src) -or $DryRun -or $madeEarlier) {
            $cmd += @("--source", $src, "--strength", "$CoverStrength", "--noise-strength", "$CoverNoise")
        } else {
            Write-Warning "$Name`: $CoverOf not generated yet, making combat from text only"
        }
    }

    if ($DryRun) { Write-Host ("generate-music-ace.ps1 " + (($cmd | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }) -join ' ')); return }

    New-Item -ItemType Directory -Force (Split-Path $out) | Out-Null
    $job = [pscustomobject]@{ Name = $Name; Out = $out; Cmd = $cmd
        Row = "$Name`t$Seconds`t$seed`t$Model`t$Key`t$Bpm`t$CoverOf`t$full" }
    if (-not $OneByOne) { $script:Jobs += $job; return }

    Write-Host "==> $Name ($Seconds s, seed $seed) $(Get-Date -Format HH:mm:ss)" -ForegroundColor Cyan
    $started = Get-Date
    & $Generator @cmd
    Complete-Job $job $started
}

function Complete-Job($job, [datetime] $started) {
    # Made by this run = the file exists and is newer than the start
    # (with -Force a failed job leaves the old take in place).
    $item = Get-Item -LiteralPath $job.Out -ErrorAction SilentlyContinue
    if (-not $item -or $item.LastWriteTime -lt $started) {
        Write-Warning "FAILED: $($job.Name)"; $script:Failed += $job.Name; return
    }
    if (-not (Test-Path $Log)) { "name`tseconds`tseed`tmodel`tkey`tbpm`tcover_of`tprompt" | Set-Content $Log }
    $job.Row | Add-Content $Log
}

# ============================================================== BIOMES
# Order = descent order. Per biome: explore_a (engine "base" stem),
# explore_b (variation, rotated with a), combat (cover of explore_a; engine "layer1").
# Modal keys from the design (dorian, phrygian) are passed to ACE as their minor key.

# --- 1 Mossy Surface: D dorian, 84 bpm. Curious first steps, earthy, light danger.
Gen biome/surface/explore_a 120 1101 -Key "D minor" -Bpm 84 "mossy cave entrance exploration, D dorian, plucked kalimba melody, warm analog pads, soft brushed drums, gentle dripping textures, curious and adventurous, lo-fi"
Gen biome/surface/explore_b 150 1102 -Key "D minor" -Bpm 84 "earthy cave wandering, D dorian, fingerpicked acoustic guitar, breathy wooden flute, soft hand percussion, roots and moss, slightly mysterious, lo-fi"
Gen biome/surface/combat     90 1103 -Key "D minor" -Bpm 84 -CoverOf biome/surface/explore_a "tense cave skirmish, driving tom drums, staccato plucked strings, pulsing synth bass, urgent but light"

# --- 2 Collapsed Mine: A minor, 76 bpm. Dusty, abandoned, creaking timber.
Gen biome/mine/explore_a     120 1201 -Key "A minor" -Bpm 76 "abandoned collapsed mine exploration, detuned music box, low cello drone, distant metallic clanks as percussion, dusty and eerie"
Gen biome/mine/explore_b     150 1202 -Key "A minor" -Bpm 76 "creaking mine tunnels, slow tremolo electric guitar, hollow wooden knocks, dark ambient pads, lonely harmonica in the distance, western noir"
Gen biome/mine/combat         90 1203 -Key "A minor" -Bpm 76 -CoverOf biome/mine/explore_a "frantic mine fight, pounding metal percussion, aggressive low string ostinato, gritty distorted bass, urgent"

# --- 3 Coal Works: E phrygian, 96 bpm. Industrial, soot, machinery.
Gen biome/coal/explore_a     120 1301 -Key "E minor" -Bpm 96 "industrial coal works, E phrygian, rhythmic anvil hits, chugging low synth bass, hissing steam textures, gritty and mechanical, dark"
Gen biome/coal/explore_b     150 1302 -Key "E minor" -Bpm 96 "smoky furnace halls, E phrygian, slow factory machinery groove, baritone saxophone drone, muffled kick drum, soot and heat, noir industrial"
Gen biome/coal/combat         90 1303 -Key "E minor" -Bpm 96 -CoverOf biome/coal/explore_a "relentless industrial battle, heavy metallic percussion, distorted bass synth, hammering rhythm, aggressive"

# --- 4 Flooded Galleries: F# minor, 70 bpm. Submerged, drifting, wet.
Gen biome/flooded/explore_a  120 1401 -Key "F# minor" -Bpm 70 "flooded underground galleries, chorused electric piano, dub delay echoes, submerged pads, slow sub bass, drifting and wet"
Gen biome/flooded/explore_b  150 1402 -Key "F# minor" -Bpm 70 "sunken halls ambient, glassy harp arpeggios, deep synth swells, soft muffled drums, calm but lonely"
Gen biome/flooded/combat      90 1403 -Key "F# minor" -Bpm 70 -CoverOf biome/flooded/explore_a "tense underwater chase, deep pulsing bass, filtered breakbeat drums, sharp sonar-like synth stabs, urgent"

# --- 5 Frozen Vault: B minor, 64 bpm. Cold, sparse, ancient (falling-ice hazard).
Gen biome/frozen/explore_a   120 1501 -Key "B minor" -Bpm 64 "frozen vault exploration, glass celesta, crystalline bells, airy synth choir pad, sparse and cold, wide reverb, ancient silence"
Gen biome/frozen/explore_b   150 1502 -Key "B minor" -Bpm 64 "icy cavern stillness, bowed glass harmonics, slow solo violin, soft wind-like noise pad, fragile and haunting"
Gen biome/frozen/combat       90 1503 -Key "B minor" -Bpm 64 -CoverOf biome/frozen/explore_a "frost battle, half time, icy staccato strings, heavy timpani with reverb, sharp bell hits, cold and intense"

# --- 6 Fungal Hollow: C minor, 88 bpm. Organic, strange, psychedelic.
Gen biome/fungal/explore_a   120 1601 -Key "C minor" -Bpm 88 "fungal hollow exploration, bubbly marimba, wobbling detuned synth, organic clicky percussion, psychedelic and strange, spores drifting"
Gen biome/fungal/explore_b   150 1602 -Key "C minor" -Bpm 88 "dreamy mushroom grove, warped tape flute, squelchy analog synth, slow swaying groove, hypnotic and woozy"
Gen biome/fungal/combat       90 1603 -Key "C minor" -Bpm 88 -CoverOf biome/fungal/explore_a "chaotic fungal fight, frantic wooden percussion, acid squelch bassline, twitchy arpeggios, unsettling"

# --- 7 Ember Shafts: G minor, 110 bpm. Heat, lava, danger rising.
Gen biome/ember/explore_a    120 1701 -Key "G minor" -Bpm 110 "ember shafts exploration, low taiko pulses, smoldering distorted bass drone, tense string ostinato, heat shimmer, dangerous"
Gen biome/ember/explore_b    150 1702 -Key "G minor" -Bpm 110 "volcanic depths, rumbling low brass, crackling granular textures, slow tribal frame drums, ominous heat"
Gen biome/ember/combat        90 1703 -Key "G minor" -Bpm 110 -CoverOf biome/ember/explore_a "inferno battle, thunderous taiko and war drums, distorted guitar riff, fast strings, epic and furious"

# --- 8 Crystal Lab: C# minor, 100 bpm. Arcane machinery, precise, eerie.
Gen biome/crystallab/explore_a 120 1801 -Key "C# minor" -Bpm 100 "crystal alchemy laboratory, arpeggiated analog synth, glassy FM bells, precise electronic beat, eerie and arcane"
Gen biome/crystallab/explore_b 150 1802 -Key "C# minor" -Bpm 100 "abandoned arcane lab, bubbling glass textures, slow pulsing synth bass, haunting theremin-like lead, cold mystery"
Gen biome/crystallab/combat     90 1803 -Key "C# minor" -Bpm 100 -CoverOf biome/crystallab/explore_a "arcane machine battle, fast sequenced synth bass, glitchy drum machine, shimmering crystal stabs, intense"

# ============================================================== MENUS AND SAFE SPACES

# --- Title screen: D minor, 72 bpm. The game's identity: dark noir, lo-fi, descent.
Gen title/main_theme   150 2001 -Key "D minor" -Bpm 72 "dark mysterious main theme for a pixel cave descent game, slow lo-fi synth pads, lonely plucked melody, deep sub drone, distant bell, warm tape hiss, noir atmosphere"
Gen title/nocturne     150 2002 -Key "D minor" -Bpm 72 "melancholic noir nocturne, soft felt piano, muted trumpet far away, vinyl crackle, brushed drums, rainy night, lo-fi"

# --- Run loading screen: same key as title so it flows from it.
Gen loading/descent_hum 60 2101 -Key "D minor" -Bpm 72 "suspenseful low pulse, ticking clock-like percussion, slowly rising filtered synth drone, anticipation, minimal"

# --- Sanctuary (between levels): F major, 68 bpm. Safety, shop, then the pull downward.
Gen sanctuary/hearth    180 2201 -Key "F major" -Bpm 68 "warm safe haven, soft rhodes chords, gentle kalimba, cozy hearth warmth, brushed snare, calm rest between dangers, lo-fi"
Gen sanctuary/merchant  150 2202 -Key "F major" -Bpm 68 "cozy shop music, plucked nylon guitar, playful marimba melody, soft upright bass, light shuffle, curious and friendly"
Gen sanctuary/threshold 150 2203 -Key "F major" -Bpm 68 "bittersweet calm before the descent, music box, airy synth pad, slow swelling strings, hopeful but uneasy, lo-fi warmth"

# --- Sandbox showcase mode: light, experimental, not tied to danger.
Gen sandbox/workshop_a  150 2301 -Key "C major" -Bpm 92 "playful experimental workshop, quirky plucked synths, marimba, soft beat, tinkering and curious, lo-fi"
Gen sandbox/workshop_b  150 2302 -Key "A minor" -Bpm 85 "chill science sandbox, mellow lo-fi hip hop beat, rhodes piano, vinyl crackle, relaxed and thoughtful"

# ============================================================== ENCOUNTERS AND STATES

# --- Boss (creature-boss-encounters goal): D minor, 120 bpm, one track per phase.
Gen boss/phase1          90 3001 -Key "D minor" -Bpm 120 "ominous boss encounter, massive low brass, pounding war drums, dark church organ, menacing and heavy"
Gen boss/phase2          90 3002 -Key "D minor" -Bpm 120 "escalating boss battle, frantic strings, distorted synth bass, relentless double kick drums, dark organ stabs, climactic"
Gen boss/phase3          90 3003 -Key "D minor" -Bpm 120 "desperate final boss phase, chaotic orchestral hits, screaming synth lead, blast beat drums, overwhelming and epic"

# --- Overlay states, mixed over (or ducking) the biome music. No key: sits over any biome.
Gen state/low_health     60 3101 -Bpm 60  "heartbeat-like low pulse, muffled dark drone, fragile high sine tone, dread and exhaustion, minimal"
Gen state/world_event    60 3102 -Bpm 120 "warning tension, rumbling low drums, rising alarm-like synth pulses, impending collapse, urgent"

# --- Death summary screen: D minor, 66 bpm. Reflective, invites another run.
Gen run_summary/elegy     120 3201 -Key "D minor" -Bpm 66 "melancholic elegy, solo felt piano, soft cello, tape warble, reflective and sad, lo-fi"
Gen run_summary/aftermath 120 3202 -Key "D minor" -Bpm 66 "quiet aftermath, music box, warm pads, distant bells, gentle acceptance, try again"

# ============================================================== STINGERS (one-shots)
# ACE-Step's minimum length is 10 s; trim and fade each sting by ear afterwards.
Gen sting/run_start      10 4001 -Sting -Key "D minor" "short ominous opening sting, low drum hit, rising synth swell, descent begins"
Gen sting/level_complete 10 4002 -Sting -Key "D minor" "short heroic victory sting, slow low brass fanfare rising to a held major chord, timpani roll, low strings swelling underneath, hard-won triumph, solemn and glorious, cinematic"
Gen sting/perk_taken     10 4003 -Sting "short magical power-up sting, sparkling arpeggio, shimmering chime"
Gen sting/new_best       10 4004 -Sting "short victorious fanfare sting, bright synth brass, rising arpeggio, celebration"
Gen sting/boss_appears   10 4005 -Sting -Key "D minor" "short terrifying horror sting, dissonant low brass cluster swelling out of silence, sub-bass boom, screeching high string tremolo, tolling funeral bell, pounding heartbeat drum, dark and sinister, overwhelming dread, facing death"
Gen sting/boss_defeated  14 4006 -Sting -Key "D major" "epic orchestral victory fanfare, bold trumpet melody soaring upward, full brass and strings in unison, cymbal crash, booming timpani, final huge sustained major chord, legendary achievement, exultant and glorious, heroic film score climax"
Gen sting/death          10 4007 -Sting -Key "D minor" "short tragic sting, descending piano notes, low string swell, fading"

if ($script:Jobs.Count -gt 0) {
    $jobsFile = Join-Path $OutDir "jobs.jsonl"
    $script:Jobs | ForEach-Object { ConvertTo-Json -Compress -InputObject @($_.Cmd) } |
        Set-Content -Encoding utf8 $jobsFile
    Write-Host ("==> batch of $($script:Jobs.Count) track(s) $(Get-Date -Format HH:mm:ss): " +
                (($script:Jobs | ForEach-Object Name) -join ', ')) -ForegroundColor Cyan
    $started = Get-Date
    & $Generator --jobs $jobsFile
    foreach ($job in $script:Jobs) { Complete-Job $job $started }
}

if ($script:Failed.Count -gt 0) { Write-Warning ("Failed: " + ($script:Failed -join ', ')) }
Write-Host "Done. Outputs in $OutDir, prompts logged to $Log" -ForegroundColor Green
