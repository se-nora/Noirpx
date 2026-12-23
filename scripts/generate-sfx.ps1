# Sound effects for Noirpx (Stable Audio 3 Medium, local GPU), several takes per sound.
#
# Catalog, hooks and take counts: docs/sfx-plan.md (generated from this file with
# -Catalog). Goal: Goals/Todo/sfx-generate.md. Setup: docs/audio-generation.md
# (scripts\audio-gen\setup-sfx.ps1; the model is gated on Hugging Face, log in once).
#
# All selected sounds go into one jobs file and one generator process, so the model
# loads once. Takes of one sound share the prompt and differ by seed (take n uses
# seed + n - 1). Output: <OutDir>\<category>\<sound>_<n>.wav (a single take has no
# _<n>); loops also get <name>.loop.json.
#
# Usage (PowerShell 7):
#   .\scripts\generate-sfx.ps1 -DryRun                     # list jobs, take count, seconds
#   .\scripts\generate-sfx.ps1                             # everything missing
#   .\scripts\generate-sfx.ps1 -Only 'player/*'            # one category (wildcards)
#   .\scripts\generate-sfx.ps1 -Only 'ui/confirm' -Force -SeedOffset 1000   # new takes
#   .\scripts\generate-sfx.ps1 -Catalog > docs\sfx-plan-table.md            # markdown table

param(
    [string]   $OutDir     = $(if ($env:NOIRPX_AUDIO_OUT) { Join-Path $env:NOIRPX_AUDIO_OUT "sfx" } else { Join-Path $PSScriptRoot "..\.audio-out\sfx" }),
    [string[]] $Only       = @(),
    [int]      $SeedOffset = 0,
    [int]      $Steps      = 8,
    [string]   $Model      = "medium",   # stable_audio_3 model id: medium (1.4B) or small-sfx (433M)
    [switch]   $Force,
    [switch]   $DryRun,
    [switch]   $Catalog    # print the catalog as a markdown table and exit
)

$ErrorActionPreference = "Stop"
$OutDir = [System.IO.Path]::GetFullPath($OutDir)
$Log = Join-Path $OutDir "prompts.tsv"
$script:Jobs = @()
$script:Rows = @()

function Gen {
    param(
        [Parameter(Mandatory)] [string] $Name,      # <category>/<sound>
        [Parameter(Mandatory)] [double] $Seconds,   # per take (loop length for -Loop)
        [Parameter(Mandatory)] [int]    $Seed,
        [Parameter(Mandatory)] [int]    $Takes,
        [Parameter(Mandatory)] [string] $Prompt,
        [string] $Event = "needs a hook",           # what plays it in the game
        [switch] $Loop
    )
    $script:Rows += [pscustomobject]@{ Name = $Name; Seconds = $Seconds; Takes = $Takes; Loop = [bool]$Loop; Event = $Event; Prompt = $Prompt }
    if ($Catalog) { return }
    if ($Only.Count -gt 0 -and -not ($Only | Where-Object { $Name -like $_ })) { return }

    $out = Join-Path $OutDir ($Name.Replace('/', '\') + ".wav")
    $first = if ($Takes -gt 1) { $out -replace '\.wav$', '_1.wav' } else { $out }
    if ((Test-Path $first) -and -not $Force) { Write-Host "skip  $Name (exists)"; return }

    $seed = $Seed + $SeedOffset
    $cmd = @("--prompt", $Prompt, "--seconds", "$Seconds", "--seed", "$seed", "--takes", "$Takes",
             "--steps", "$Steps", "--model", $Model, "--output", $out)
    if ($Loop) { $cmd += "--loop" }
    $script:Jobs += [pscustomobject]@{ Name = $Name; Out = $out; First = $first; Cmd = $cmd
        Takes = $Takes; Seconds = $Seconds; Row = "$Name`t$Takes`t$Seconds`t$seed`t$([bool]$Loop)`t$Prompt" }
}

# Seeds: one block of 10 per sound, so takes never share a seed.

# ============================================================== PLAYER
Gen player/footstep_rock    0.6 5000 6 -Event "needs a hook (player walk on rock)" "single light footstep of a woman on rough cave rock, soft leather boot, close, dry, isolated foley"
Gen player/footstep_sand    0.6 5010 6 -Event "needs a hook (walk on sand, gravel, gunpowder)" "single light footstep of a woman in loose sand and gravel, soft crunch, close, dry, isolated foley"
Gen player/footstep_liquid  0.7 5020 6 -Event "needs a hook (walk in shallow liquid)" "single light footstep of a woman stepping into a shallow water puddle, boot splash, close, isolated foley"
Gen player/footstep_ice     0.6 5030 6 -Event "needs a hook (walk on ice)" "single light footstep of a woman on hard ice, crisp crunch, soft boot, close, dry, isolated foley"
Gen player/jump             0.7 5040 4 -Event "needs a hook (jump)" "young woman jumping, short soft effort exhale, light boot push-off and cloth whoosh, close, dry"
Gen player/land_soft        0.6 5050 4 -Event "needs a hook (landing)" "light landing on cave floor, soft boot thud, cloth rustle, close, dry foley"
Gen player/land_hard        0.9 5060 4 -Event "needs a hook (landing after a long fall)" "heavy landing on rock after a fall, boots hit the stone floor with a hard thud, a woman exhales sharply, close, dry foley"
Gen player/hurt             0.8 5070 5 -Event "needs a hook (player damage: audio-mlx-sfx-new-events; today player_hurt.wav)" "young woman getting hit, short sharp female pain grunt, dull impact thud with leather armour rattle, close, dry"
Gen player/death            3.0 5080 2 -Event "needs a hook (player death: audio-mlx-sfx-new-events; today player_death.wav)" "young woman dying, final pained female gasp and fading breath, body collapsing onto rock, gear clattering, dark"
Gen player/dig              1.0 5090 5 -Event "needs a hook (dig)" "magic dig into rock, chunks of stone breaking loose and crumbling, close, dry"
Gen player/kick             0.7 5100 4 -Event "needs a hook (kick)" "boot kicking a stone block, solid thump, close, dry foley"
Gen player/wall_slide       12.0 5110 2 -Loop -Event "needs a hook (wall slide)" "steady continuous scraping of gloves and boots sliding down a rough rock wall, even and sustained, close"
Gen player/levitation       12.0 5120 2 -Loop -Event "needs a hook (levitation)" "steady continuous low magical hum with a soft airy drone, even and sustained, dark mysterious levitation spell"
Gen player/breath_low       2.5 5130 2 -Event "needs a hook (low stamina)" "young woman breathing heavily, exhausted female adventurer catching her breath, close, no words"

# ============================================================== WAND AND SPELLS
# One cast per projectile spell in the spell registry (AudioEvent.spellCast spellId).
Gen wand/cast_magic_missile   1.0 5200 4 -Event "AudioEvent.spellCast magic_missile" "magic wand casting a dark arcane bolt, deep low whoosh with a hollow resonant pulse, mysterious and ominous, low pitched, clean, gentle volume, dark fantasy video game spell sound"
Gen wand/cast_firebolt        1.2 5210 4 -Event "AudioEvent.spellCast firebolt" "magic wand casting a dark fire bolt, deep low whoosh with a smoky ember rumble, mysterious and ominous, low pitched, clean, gentle volume, dark fantasy video game spell sound"
Gen wand/cast_bomb            1.0 5220 4 -Event "AudioEvent.spellCast bomb" "magic wand casting a dark conjured bomb being tossed, low muffled thump and a deep airy whoosh, mysterious and ominous, low pitched, clean, gentle volume, dark fantasy video game spell sound"
Gen wand/cast_dig_bolt        1.0 5230 4 -Event "AudioEvent.spellCast dig_bolt" "magic wand casting a dark earth spell, deep rumbling whoosh with a gritty stone grind, mysterious and ominous, low pitched, clean, gentle volume, dark fantasy video game spell sound"
Gen wand/cast_ice_shard       1.0 5240 4 -Event "AudioEvent.spellCast ice_shard" "magic wand casting a dark ice shard, low cold whoosh with a deep creaking frost crack, mysterious and ominous, low pitched, clean, gentle volume, dark fantasy video game spell sound"
Gen wand/cast_waterjet        1.2 5250 4 -Event "AudioEvent.spellCast waterjet" "magic wand casting a dark water spell, deep low whoosh with a heavy murky gush, mysterious and ominous, low pitched, clean, gentle volume, dark fantasy video game spell sound"
Gen wand/cast_acid_spray      1.2 5260 4 -Event "AudioEvent.spellCast acid_spray" "magic wand casting a dark acid spell, low whoosh with a thick sinister wet gurgle, mysterious and ominous, low pitched, clean, gentle volume, dark fantasy video game spell sound"
Gen wand/cast_lava_lob        1.2 5270 4 -Event "AudioEvent.spellCast lava_lob" "magic wand casting a dark lava spell, deep low whoosh with a thick slow molten bubble, mysterious and ominous, low pitched, clean, gentle volume, dark fantasy video game spell sound"
Gen wand/cast_steam_cloud     1.2 5280 4 -Event "AudioEvent.spellCast steam_cloud" "magic wand casting a dark steam spell, low breathy whoosh with a deep hollow exhale, mysterious and ominous, low pitched, clean, gentle volume, dark fantasy video game spell sound"
Gen wand/cast_gunpowder_blast 1.0 5290 4 -Event "AudioEvent.spellCast gunpowder_blast" "magic wand casting a dark powder spell, low whoosh ending in a deep muffled thud, mysterious and ominous, low pitched, clean, gentle volume, dark fantasy video game spell sound"
Gen wand/cast_golden_touch    1.2 5300 4 -Event "AudioEvent.spellCast golden_touch" "magic wand casting a dark golden spell, low mysterious hum with a deep metallic resonance, mysterious and ominous, low pitched, clean, gentle volume, dark fantasy video game spell sound"
Gen wand/cast_blood_boil      1.2 5310 4 -Event "AudioEvent.spellCast blood_boil" "magic wand casting dark blood magic, low ominous hum with a deep wet heartbeat pulse, mysterious and ominous, low pitched, clean, gentle volume, dark fantasy video game spell sound"
Gen wand/fizzle               0.8 5320 4 -Event "needs a hook (cast with empty mana)" "failed spell fizzle, weak sputtering spark and puff, short"
Gen wand/recharge             1.2 5330 3 -Event "needs a hook (wand recharged)" "magic wand recharging, rising soft hum ending in a gentle click, short"
Gen wand/slot_switch          0.4 5340 4 -Event "needs a hook (wand slot switch)" "quick wooden wand handling click and soft magical tick, very short"
Gen wand/spell_hit            0.8 5350 5 -Event "needs a hook (spell hits a creature: audio-mlx-sfx-new-events; today spell_hit.wav)" "magic projectile impact on rock, sharp burst and debris crackle, short"

# ============================================================== PICKUPS
Gen pickup/gold           0.6 5400 6 -Event "needs a hook (gold pickup: audio-mlx-sfx-new-events)" "picking up a few gold coins, bright metallic clink, short"
Gen pickup/flask_collect  0.8 5410 4 -Event "needs a hook (flask collect: audio-mlx-sfx-new-events; today flask_collect.wav)" "picking up a glass potion flask, glass clink and liquid slosh, short"
Gen pickup/flask_pour     2.0 5420 3 -Event "needs a hook (flask pour: audio-mlx-sfx-new-events; today flask_pour.wav)" "pouring liquid out of a glass flask, glugging stream, close"
Gen pickup/flask_throw    0.8 5430 4 -Event "needs a hook (flask throw: audio-mlx-sfx-new-events; today flask_throw.wav)" "throwing a glass flask, quick whoosh with liquid slosh, short"
Gen pickup/item           0.8 5440 4 -Event "needs a hook (item pickup, once there are items; today item_pickup.wav)" "picking up a small metal and leather item, short pleasant rustle and clink"
Gen pickup/perk           2.0 5450 2 -Event "needs a hook (perk taken)" "mystical power gained, deep resonant shimmer swelling and settling, magical"

# ============================================================== MATERIALS
Gen material/explosion_small  2.0 5500 3 -Event "AudioEvent.explosion (low power)" "small explosion in a cave, sharp blast, dirt and pebbles falling"
Gen material/explosion_medium 3.0 5510 3 -Event "AudioEvent.explosion (mid power)" "medium explosion in a cave, punchy blast, rumbling debris"
Gen material/explosion_large  4.5 5520 3 -Event "AudioEvent.explosion (high power)" "huge explosion in a cave, deep boom, shockwave, long rumbling collapse"
Gen material/ignite           1.0 5530 4 -Event "materialContact fire" "fire igniting, quick whoosh as flames catch, short"
Gen material/fire             16.0 5540 2 -Loop -Event "needs a hook (burning loop: no continuous emitter)" "steady crackling fire, burning wood and oil, flames, close"
Gen material/splash           1.0 5550 5 -Event "materialContact water; today water_splash.wav" "splash into water, falling debris hitting a pool, close"
Gen material/water_flow       16.0 5560 2 -Loop -Event "needs a hook (flowing water loop: no continuous emitter)" "steady trickling water flowing over cave rocks, close"
Gen material/lava_bubble      1.5 5570 4 -Event "needs a hook (lava bubbling: lava emits only lava + water; key impact-lava)" "thick molten lava bubble popping, deep gloopy burst"
Gen material/acid_sizzle      1.5 5580 4 -Event "materialContact acid; today acid_sizzle.wav" "acid eating through rock, harsh fizzing sizzle"
Gen material/steam_hiss       1.5 5590 4 -Event "materialContact lava+water" "steam bursting from water on hot rock, sharp hiss"
Gen material/ice_crack        1.0 5600 4 -Event "needs a hook (ice cracks)" "ice cracking under stress, sharp creaking snap"
Gen material/ice_shatter      1.5 5610 4 -Event "needs a hook (ice breaks)" "block of ice shattering into pieces, crystalline crash and tinkle"
Gen material/rock_crumble     1.5 5620 5 -Event "needs a hook (rock landing or breaking: no contact has rock first; key impact-rock)" "rocks crumbling and tumbling down, gravel cascade"
Gen material/sand_pour        2.0 5630 4 -Event "materialContact sand into oil, blood, slime or magic liquid (splash, key impact-sand; pouring or landing on solid needs a hook)" "loose sand pouring and shifting, soft hiss of grains"
Gen material/gunpowder_fizz   1.5 5640 3 -Event "needs a hook (gunpowder + fire: gunpowder is no contact actor; burning emits fire alone)" "gunpowder fuse fizzing and sparking, crackling hiss"
Gen material/electric_zap     1.0 5650 5 -Event "needs a hook (electricity: no electric material or source exists)" "electric spark zap, crackling discharge, short"
Gen material/gas_whoosh       2.0 5660 3 -Event "needs a hook (gas ignition: no flammable gas material exists)" "flammable gas igniting, sudden deep whoosh of fire"
Gen material/gas_hiss         10.0 5670 2 -Loop -Event "needs a hook (gas leak loop: no leaking gas material exists)" "steady gas leaking from a crack, soft continuous hiss"

# ============================================================== WORLD
Gen world/cave_in        6.0 5700 2 -Event "needs a hook (world event: cave-in)" "cave ceiling collapsing, deep rumble, falling boulders, dust"
Gen world/flood_pulse    5.0 5710 2 -Event "needs a hook (world event: flood pulse)" "sudden rush of floodwater through tunnels, roaring surge"
Gen world/gas_sweep      5.0 5720 2 -Event "needs a hook (world event: gas sweep)" "poison gas sweeping through a cave, eerie low hissing rush"
Gen world/debris_shower  4.0 5730 3 -Event "needs a hook (world event: debris)" "shower of small rocks and debris falling from a cave ceiling"
Gen world/falling_ice    2.0 5740 4 -Event "needs a hook (BiomeHazard.fallingIce)" "icicle breaking off a cave ceiling and smashing on the ground"
Gen world/level_exit     3.0 5750 2 -Event "needs a hook (level exit)" "magical portal opening and pulling you through, deep whoosh and shimmer"
Gen world/sanctuary_enter 4.0 5760 1 -Event "needs a hook (sanctuary enter)" "heavy stone door opening into a calm sanctuary, warm resonant hum"
Gen world/door_open      1.5 5770 2 -Event "needs a hook (door opens, once there are doors; today door_open.wav)" "heavy wooden door creaking open, iron hinges"
Gen world/door_close     1.2 5780 2 -Event "needs a hook (door closes, once there are doors; today door_close.wav)" "heavy wooden door slamming shut, iron latch"

# ============================================================== CREATURES
# Per-species hurt/death vocals are further down (CREATURE VOCALS); they replace the
# procedural ones from audio-assets-creature-vocals.
Gen creature/attack_swipe    0.7 5800 5 -Event "needs a hook (melee attack)" "creature claw swipe, fast whoosh, short"
Gen creature/spit            0.8 5810 4 -Event "needs a hook (spitling, turretmoth shot)" "creature spitting a glob of slime, wet launch, short"
Gen creature/alert           1.0 5820 4 -Event "needs a hook (creature notices player)" "small cave creature alarmed chitter and hiss, short, no human voice"
Gen creature/wings           10.0 5830 2 -Loop -Event "needs a hook (emberwing, splitwing flight)" "leathery wings flapping steadily, cave creature in flight"
Gen creature/burrow          12.0 5840 2 -Loop -Event "needs a hook (worms burrowing)" "giant worm burrowing through earth, grinding dirt and rock, continuous"
Gen creature/boss_roar       4.0 5850 2 -Event "needs a hook (boss appears)" "monstrous roar of a huge cave beast, deep and terrifying, echoing"
Gen creature/boss_phase      4.0 5860 2 -Event "needs a hook (boss phase change)" "giant monster enraged, deep guttural growl with rumbling ground"
Gen creature/boss_slam       2.5 5870 3 -Event "needs a hook (boss slam attack)" "enormous creature slamming the ground, heavy impact, rocks shaking"

# ============================================================== CREATURE VOCALS
# Per-species hurt and death, replacing the procedural creature-<id>-hurt/-death.caf.
Gen creature/generic_hurt             0.5 7000 3 -Event "creatureHurt (fallback; today creature-hurt.caf)" "small cave creature hurt, short pained squeal, close, dry, no human voice"
Gen creature/generic_death            1.0 7010 2 -Event "creatureDeath (fallback; today creature-death.caf)" "small cave creature dying, fading pained cry, close, dry, no human voice"
Gen creature/crawler_hurt             0.5 7020 3 -Event "creatureHurt crawler (today creature-crawler-hurt.caf)" "small fleshy cave crawler bug, chittering insect, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/crawler_death            1.0 7030 2 -Event "creatureDeath crawler (today creature-crawler-death.caf)" "small fleshy cave crawler bug, chittering insect, dying, fading death cry, close, dry, no human voice"
Gen creature/basher_hurt              0.5 7040 3 -Event "creatureHurt basher (today creature-basher-hurt.caf)" "armored beetle-like cave brute, heavy shell, low growl, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/basher_death             1.0 7050 2 -Event "creatureDeath basher (today creature-basher-death.caf)" "armored beetle-like cave brute, heavy shell, low growl, dying, fading death cry, close, dry, no human voice"
Gen creature/scuttler_hurt            0.5 7060 3 -Event "creatureHurt scuttler (today creature-scuttler-hurt.caf)" "small insect bug, fast clicking chitter, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/scuttler_death           1.0 7070 2 -Event "creatureDeath scuttler (today creature-scuttler-death.caf)" "small insect bug, fast clicking chitter, dying, fading death cry, close, dry, no human voice"
Gen creature/bounder_hurt             0.5 7080 3 -Event "creatureHurt bounder (today creature-bounder-hurt.caf)" "round fleshy hopping cave creature, springy croak, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/bounder_death            1.0 7090 2 -Event "creatureDeath bounder (today creature-bounder-death.caf)" "round fleshy hopping cave creature, springy croak, dying, fading death cry, close, dry, no human voice"
Gen creature/skitter_hurt             0.5 7100 3 -Event "creatureHurt skitter (today creature-skitter-hurt.caf)" "tiny skittering cave critter, squeaky chirp, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/skitter_death            1.0 7110 2 -Event "creatureDeath skitter (today creature-skitter-death.caf)" "tiny skittering cave critter, squeaky chirp, dying, fading death cry, close, dry, no human voice"
Gen creature/emberwing_hurt           0.5 7120 3 -Event "creatureHurt emberwing (today creature-emberwing-hurt.caf)" "fiery flying cave bat creature, crackling embers, screech, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/emberwing_death          1.0 7130 2 -Event "creatureDeath emberwing (today creature-emberwing-death.caf)" "fiery flying cave bat creature, crackling embers, screech, dying, fading death cry, close, dry, no human voice"
Gen creature/slimeskimmer_hurt        0.5 7140 3 -Event "creatureHurt slimeskimmer (today creature-slimeskimmer-hurt.caf)" "slimy swimming cave creature, wet gurgle, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/slimeskimmer_death       1.0 7150 2 -Event "creatureDeath slimeskimmer (today creature-slimeskimmer-death.caf)" "slimy swimming cave creature, wet gurgle, dying, fading death cry, close, dry, no human voice"
Gen creature/crystalstalker_hurt      0.5 7160 3 -Event "creatureHurt crystalstalker (today creature-crystalstalker-hurt.caf)" "crystal-shelled climbing cave stalker, glassy clicking, resonant chime, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/crystalstalker_death     1.0 7170 2 -Event "creatureDeath crystalstalker (today creature-crystalstalker-death.caf)" "crystal-shelled climbing cave stalker, glassy clicking, resonant chime, dying, fading death cry, close, dry, no human voice"
Gen creature/spitling_hurt            0.5 7180 3 -Event "creatureHurt spitling (today creature-spitling-hurt.caf)" "small flying fire-spitting cave creature, hissing gurgle, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/spitling_death           1.0 7190 2 -Event "creatureDeath spitling (today creature-spitling-death.caf)" "small flying fire-spitting cave creature, hissing gurgle, dying, fading death cry, close, dry, no human voice"
Gen creature/chargeshade_hurt         0.5 7200 3 -Event "creatureHurt chargeshade (today creature-chargeshade-hurt.caf)" "shadowy charging cave beast, breathy snarl, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/chargeshade_death        1.0 7210 2 -Event "creatureDeath chargeshade (today creature-chargeshade-death.caf)" "shadowy charging cave beast, breathy snarl, dying, fading death cry, close, dry, no human voice"
Gen creature/burstback_hurt           0.5 7220 3 -Event "creatureHurt burstback (today creature-burstback-hurt.caf)" "bloated flying spore creature, puffy wheeze, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/burstback_death          1.0 7230 2 -Event "creatureDeath burstback (today creature-burstback-death.caf)" "bloated flying spore creature, puffy wheeze, dying, fading death cry, close, dry, no human voice"
Gen creature/turretmoth_hurt          0.5 7240 3 -Event "creatureHurt turretmoth (today creature-turretmoth-hurt.caf)" "armored stationary giant moth, dry rattling buzz, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/turretmoth_death         1.0 7250 2 -Event "creatureDeath turretmoth (today creature-turretmoth-death.caf)" "armored stationary giant moth, dry rattling buzz, dying, fading death cry, close, dry, no human voice"
Gen creature/healmender_hurt          0.5 7260 3 -Event "creatureHurt healmender (today creature-healmender-hurt.caf)" "small floating cave creature, soft cooing warble, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/healmender_death         1.0 7270 2 -Event "creatureDeath healmender (today creature-healmender-death.caf)" "small floating cave creature, soft cooing warble, dying, fading death cry, close, dry, no human voice"
Gen creature/cowardmite_hurt          0.5 7280 3 -Event "creatureHurt cowardmite (today creature-cowardmite-hurt.caf)" "tiny timid cave mite, high frightened squeak, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/cowardmite_death         1.0 7290 2 -Event "creatureDeath cowardmite (today creature-cowardmite-death.caf)" "tiny timid cave mite, high frightened squeak, dying, fading death cry, close, dry, no human voice"
Gen creature/suicidegrub_hurt         0.5 7300 3 -Event "creatureHurt suicidegrub (today creature-suicidegrub-hurt.caf)" "swollen fizzing cave grub, wet bubbling squeal, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/suicidegrub_death        1.0 7310 2 -Event "creatureDeath suicidegrub (today creature-suicidegrub-death.caf)" "swollen fizzing cave grub, wet bubbling squeal, dying, fading death cry, close, dry, no human voice"
Gen creature/smallworm_hurt           0.5 7320 3 -Event "creatureHurt smallworm (today creature-smallworm-hurt.caf)" "small burrowing worm, slimy squelch, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/smallworm_death          1.0 7330 2 -Event "creatureDeath smallworm (today creature-smallworm-death.caf)" "small burrowing worm, slimy squelch, dying, fading death cry, close, dry, no human voice"
Gen creature/largeworm_hurt           0.5 7340 3 -Event "creatureHurt largeworm (today creature-largeworm-hurt.caf)" "giant burrowing cave worm, deep earthy groan, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/largeworm_death          1.0 7350 2 -Event "creatureDeath largeworm (today creature-largeworm-death.caf)" "giant burrowing cave worm, deep earthy groan, dying, fading death cry, close, dry, no human voice"
Gen creature/broodmaw_hurt            0.5 7360 3 -Event "creatureHurt broodmaw (today creature-broodmaw-hurt.caf)" "large brood mother cave creature, deep wet gurgling growl, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/broodmaw_death           1.0 7370 2 -Event "creatureDeath broodmaw (today creature-broodmaw-death.caf)" "large brood mother cave creature, deep wet gurgling growl, dying, fading death cry, close, dry, no human voice"
Gen creature/broodmite_hurt           0.5 7380 3 -Event "creatureHurt broodmite (today creature-broodmite-hurt.caf)" "medium brood cave creature, wet chittering, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/broodmite_death          1.0 7390 2 -Event "creatureDeath broodmite (today creature-broodmite-death.caf)" "medium brood cave creature, wet chittering, dying, fading death cry, close, dry, no human voice"
Gen creature/splitwing_hurt           0.5 7400 3 -Event "creatureHurt splitwing (today creature-splitwing-hurt.caf)" "winged splitting cave creature, raspy flutter and screech, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/splitwing_death          1.0 7410 2 -Event "creatureDeath splitwing (today creature-splitwing-death.caf)" "winged splitting cave creature, raspy flutter and screech, dying, fading death cry, close, dry, no human voice"
Gen creature/splitling_hurt           0.5 7420 3 -Event "creatureHurt splitling (today creature-splitling-hurt.caf)" "tiny split-off cave creature, high squeal, hit and hurt, short pained cry, close, dry, no human voice"
Gen creature/splitling_death          1.0 7430 2 -Event "creatureDeath splitling (today creature-splitling-death.caf)" "tiny split-off cave creature, high squeal, dying, fading death cry, close, dry, no human voice"

# ============================================================== UI
Gen ui/menu_move       0.3 5900 4 -Event "needs a hook (menu move)" "soft subtle interface tick, short wooden click"
Gen ui/confirm         0.6 5910 3 -Event "needs a hook (menu confirm)" "pleasant interface confirm sound, soft magical chime, short"
Gen ui/back            0.5 5920 3 -Event "needs a hook (menu back)" "soft interface back sound, low muted wooden tap, short"
Gen ui/error           0.6 5930 3 -Event "needs a hook (not allowed)" "interface error buzz, dull low thunk, short"
Gen ui/inventory_open  0.8 5940 2 -Event "needs a hook (inventory open)" "opening a leather satchel, buckle and flap, short"
Gen ui/inventory_close 0.8 5950 2 -Event "needs a hook (inventory close)" "closing a leather satchel, flap and buckle, short"
Gen ui/map_open        1.0 5960 2 -Event "needs a hook (map open)" "unrolling an old parchment map, paper rustle, short"
Gen ui/grid_place      0.6 5970 4 -Event "needs a hook (spell placed in crafting grid)" "placing a small rune stone into a slot, soft stone click and faint shimmer"

# ============================================================== AMBIENCE (beds under the music)
# 60 s loops, so the repeat is hard to hear (the model makes at most 120 s).
Gen ambience/surface    60 6000 1 -Loop -Event "AudioEvent.ambientBed surface"    "cave entrance ambience, soft wind through the opening, distant water drips, no music"
Gen ambience/mine       60 6010 1 -Loop -Event "AudioEvent.ambientBed mine"       "abandoned mine ambience, creaking timber supports, settling dust, distant drips, no music"
Gen ambience/coal       60 6020 1 -Loop -Event "AudioEvent.ambientBed coal"       "underground coal works ambience, low machinery hum, distant clanks, no music"
Gen ambience/flooded    60 6030 1 -Loop -Event "AudioEvent.ambientBed flooded"    "flooded cave ambience, water gently lapping against rock, echoing drips, no music"
Gen ambience/frozen     60 6040 1 -Loop -Event "AudioEvent.ambientBed frozen"     "frozen ice cave ambience, cold wind, ice creaking and groaning, no music"
Gen ambience/fungal     60 6050 1 -Loop -Event "AudioEvent.ambientBed fungal"     "damp fungal cave ambience, soft squelches, spores, slow drips, no music"
Gen ambience/ember      60 6060 1 -Loop -Event "AudioEvent.ambientBed ember"      "volcanic cave ambience, deep lava rumble, bubbling magma, hot hiss, no music"
Gen ambience/crystallab 60 6070 1 -Loop -Event "AudioEvent.ambientBed crystallab" "crystal laboratory cave ambience, faint electric hum, resonant crystal tones, no music"

# ============================================================== RUN
$totalTakes = ($script:Rows | Measure-Object Takes -Sum).Sum
$totalSecs  = ($script:Rows | ForEach-Object { $_.Takes * $_.Seconds } | Measure-Object -Sum).Sum
if ($Catalog) {
    "| Sound | Plays on | Takes | Length | Loop | Prompt |"
    "|---|---|---|---|---|---|"
    foreach ($r in $script:Rows) {
        "| ``$($r.Name)`` | $($r.Event) | $($r.Takes) | $($r.Seconds) s | $(if ($r.Loop) { 'loop' } else { '' }) | $($r.Prompt) |"
    }
    ""
    "$($script:Rows.Count) sounds, $totalTakes takes, {0} s of audio." -f [math]::Round($totalSecs)
    return
}

$sa3Root = if ($env:STABLE_AUDIO_3_ROOT) { $env:STABLE_AUDIO_3_ROOT } else { Join-Path $env:LOCALAPPDATA "Noirpx\stable-audio-3" }
$python = Join-Path $sa3Root ".venv\Scripts\python.exe"
$generator = Join-Path $PSScriptRoot "audio-gen\generate_sfx.py"

if ($DryRun) {
    foreach ($j in $script:Jobs) {
        Write-Host ("generate_sfx.py " + (($j.Cmd | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }) -join ' '))
    }
    $t = ($script:Jobs | Measure-Object Takes -Sum).Sum
    Write-Host "$($script:Jobs.Count) sounds, $t takes selected (catalog: $($script:Rows.Count) sounds, $totalTakes takes, $([math]::Round($totalSecs)) s)" -ForegroundColor Green
    return
}
if ($script:Jobs.Count -eq 0) { Write-Host "Nothing to do." -ForegroundColor Green; return }
if (-not (Test-Path $python)) { Write-Error "stable-audio-3 Python not found at $python (scripts\audio-gen\setup-sfx.ps1)" }

New-Item -ItemType Directory -Force $OutDir | Out-Null
$jobsFile = Join-Path $OutDir "jobs.jsonl"
$script:Jobs | ForEach-Object { ConvertTo-Json -Compress -InputObject @($_.Cmd) } | Set-Content -Encoding utf8 $jobsFile
Write-Host "==> $($script:Jobs.Count) sounds, $(($script:Jobs | Measure-Object Takes -Sum).Sum) takes $(Get-Date -Format HH:mm:ss)" -ForegroundColor Cyan
$env:PYTHONIOENCODING = "utf-8"
$started = Get-Date
& $python $generator --jobs $jobsFile

$failed = @()
foreach ($j in $script:Jobs) {
    $item = Get-Item -LiteralPath $j.First -ErrorAction SilentlyContinue
    if (-not $item -or $item.LastWriteTime -lt $started) { $failed += $j.Name; continue }
    if (-not (Test-Path $Log)) { "name`ttakes`tseconds`tseed`tloop`tprompt" | Set-Content $Log }
    $j.Row | Add-Content $Log
}
if ($failed.Count -gt 0) { Write-Warning ("Failed: " + ($failed -join ', ')) }
Write-Host "Done. Outputs in $OutDir, prompts logged to $Log" -ForegroundColor Green
