# Sound effect plan

Catalog of the game's generated sound effects: what plays each sound, how many
takes, how long, and the prompt. The source of truth is
`scripts/generate-sfx.ps1` (one `Gen` line per sound); this table is its
`-Catalog` output. Setup and workflow: [audio-generation.md](audio-generation.md).
Goal: `Goals/Todo/sfx-generate.md`.

## Design

- **Takes.** Sounds heard many times a minute get 4-6 takes (footsteps, gold,
  hits, casts, splashes); explosions 3 per tier; rare one-offs 1-2. The game
  picks a take at random per play (a later goal), so repeats stop sounding
  like one recording.
- **Generator.** Stable Audio 3 Small-SFX (433M, sound effects only), 44.1 kHz
  stereo, 8 steps; about 1 s per take and 2 GB of VRAM on an RTX 2080 Ti, so
  the whole catalog renders in about 5 minutes. Take *n* of a sound uses
  seed + *n* - 1, so every take can be reproduced alone.
- **Length.** The model only renders whole seconds cleanly: fractional
  durations (0.5, 1.2, 1.8 s ...) come out as full-scale noise. Every take is
  rendered at the length rounded up to a whole second (at least 1 s);
  one-shots are then trimmed to the sound (silence cut, 30 ms fade-out), so
  the length column is a target, not exact. Loops (wall slide, fire, water,
  wings, ambience beds) get the music's crossfade loop treatment.
- **Level.** Every take is levelled to -20 dBFS RMS (measured over its louder
  half, so silence does not count) with peaks at most -1 dBFS. Peak
  normalisation alone made noisy sounds (fire, steam) far louder than tonal
  ones. The mixer sets the per-event level in the game.
- **Checked.** `scripts/audio-gen/sfx_qa.py` scores every take against its
  prompt (LAION CLAP) and for noise (spectral flatness), writes `qa.tsv`, and
  with `--fix` re-rolls failing takes with new seeds (recorded in each take's
  sidecar `.json` / `.loop.json`). Listen anyway: CLAP catches takes that
  miss the prompt, not every take that sounds bad.
- **Voice.** The player is a young woman: vocal sounds (jump effort, hard
  landing, hurt, death, low-stamina breathing) and lighter footsteps say so.
- **Plays on.** `AudioEvent` cases that exist today, or "needs a hook" with
  the action that would play it. "today X.wav" names the existing AudioGen
  file a sound replaces.
- **Not here.** Per-species creature hurt and death vocals already exist
  (`audio-assets-creature-vocals`) and are not redone.

## Licence

Stable Audio 3 Small-SFX is under the Stability AI Community License: free
under USD 1 M annual revenue (above that an Enterprise licence is needed).
Read the licence on the model page before shipping for its attribution terms;
the earlier Stable Audio Open licence asked for a "Powered by Stability AI"
notice, and the credits should carry one. The weights are gated on Hugging
Face.

Models tried and not used (December 2026, RTX 2080 Ti 11 GB):
Stable Audio Open 1.0 (works, but about 40 s per take at 100 steps and 10.6 GB
of VRAM); MOSS-SoundEffect v2.0 (Apache-2.0, 48 kHz mono; its loader keeps the
DiT in fp32 and fills the card, about 8 s per take after casting to fp16);
Stable Audio 3 Medium (1.4B; without Triton/Flash Attention on Windows its
fallback attention needs about 8.7 GB and 20-80 s per take); Sony Woosh (best
published scores, but its weights are CC-BY-NC).

## Catalog

| Sound | Plays on | Takes | Length | Loop | Prompt |
|---|---|---|---|---|---|
| `player/footstep_rock` | needs a hook (player walk on rock) | 6 | 0.6 s |  | single light footstep of a woman on rough cave rock, soft leather boot, close, dry, isolated foley |
| `player/footstep_sand` | needs a hook (walk on sand, gravel, gunpowder) | 6 | 0.6 s |  | single light footstep of a woman in loose sand and gravel, soft crunch, close, dry, isolated foley |
| `player/footstep_liquid` | needs a hook (walk in shallow liquid) | 6 | 0.7 s |  | single light footstep of a woman splashing in shallow water, soft boot, close, isolated foley |
| `player/footstep_ice` | needs a hook (walk on ice) | 6 | 0.6 s |  | single light footstep of a woman on hard ice, crisp crunch, soft boot, close, dry, isolated foley |
| `player/jump` | needs a hook (jump) | 4 | 0.7 s |  | young woman jumping, short soft effort exhale, light boot push-off and cloth whoosh, close, dry |
| `player/land_soft` | needs a hook (landing) | 4 | 0.6 s |  | light landing on cave floor, soft boot thud, cloth rustle, close, dry foley |
| `player/land_hard` | needs a hook (landing after a long fall) | 4 | 0.9 s |  | young woman landing hard on rock after a fall, short pained female grunt, boot thud, gear rattle, close, dry |
| `player/hurt` | needs a hook (player damage; today player_hurt.wav) | 5 | 0.8 s |  | young woman getting hit, short sharp female pain grunt, dull impact thud with leather armour rattle, close, dry |
| `player/death` | needs a hook (player death; today player_death.wav) | 2 | 3 s |  | young woman dying, final pained female gasp and fading breath, body collapsing onto rock, gear clattering, dark |
| `player/dig` | needs a hook (dig) | 5 | 1 s |  | magic dig into rock, chunks of stone breaking loose and crumbling, close, dry |
| `player/kick` | needs a hook (kick) | 4 | 0.7 s |  | boot kicking a stone block, solid thump, close, dry foley |
| `player/wall_slide` | needs a hook (wall slide) | 2 | 4 s | loop | continuous scraping slide down a rough rock wall, gloves and boots on stone, steady |
| `player/levitation` | needs a hook (levitation) | 2 | 4 s | loop | soft magical hovering hum, gentle airy whoosh, steady and calm |
| `player/breath_low` | needs a hook (low stamina) | 2 | 2.5 s |  | young woman breathing heavily, exhausted female adventurer catching her breath, close, no words |
| `wand/cast_magic_missile` | AudioEvent.spellCast magic_missile | 4 | 1 s |  | magic wand casting a small arcane bolt, soft bright magical whoosh with a quick rising sparkle chime, clean and soft, gentle volume, fantasy video game spell sound |
| `wand/cast_firebolt` | AudioEvent.spellCast firebolt | 4 | 1.2 s |  | magic wand casting a fire bolt, soft magical whoosh with a warm shimmer and a small flame flicker, clean and soft, gentle volume, fantasy video game spell sound |
| `wand/cast_bomb` | AudioEvent.spellCast bomb | 4 | 1 s |  | magic wand conjuring and tossing a small bomb, soft magical pop and a low airy whoosh, clean and soft, gentle volume, fantasy video game spell sound |
| `wand/cast_dig_bolt` | AudioEvent.spellCast dig_bolt | 4 | 1 s |  | magic wand casting an earth spell, soft deep magical whoosh with a light pebble rattle, clean and soft, gentle volume, fantasy video game spell sound |
| `wand/cast_ice_shard` | AudioEvent.spellCast ice_shard | 4 | 1 s |  | magic wand casting an ice shard, soft magical whoosh with a glassy crystalline chime, clean and soft, gentle volume, fantasy video game spell sound |
| `wand/cast_waterjet` | AudioEvent.spellCast waterjet | 4 | 1.2 s |  | magic wand casting a water spell, soft magical whoosh with a gentle watery bloop, clean and soft, gentle volume, fantasy video game spell sound |
| `wand/cast_acid_spray` | AudioEvent.spellCast acid_spray | 4 | 1.2 s |  | magic wand casting an acid spell, soft magical whoosh with a small wet bubbly gurgle, clean and soft, gentle volume, fantasy video game spell sound |
| `wand/cast_lava_lob` | AudioEvent.spellCast lava_lob | 4 | 1.2 s |  | magic wand casting a lava spell, soft low magical whoosh with a thick slow bubble, clean and soft, gentle volume, fantasy video game spell sound |
| `wand/cast_steam_cloud` | AudioEvent.spellCast steam_cloud | 4 | 1.2 s |  | magic wand casting a steam spell, soft magical whoosh with a light airy puff, clean and soft, gentle volume, fantasy video game spell sound |
| `wand/cast_gunpowder_blast` | AudioEvent.spellCast gunpowder_blast | 4 | 1 s |  | magic wand casting a powder spell, soft magical whoosh ending in a small muffled pop, clean and soft, gentle volume, fantasy video game spell sound |
| `wand/cast_golden_touch` | AudioEvent.spellCast golden_touch | 4 | 1.2 s |  | magic wand casting a golden spell, warm magical shimmer with soft bell-like chimes, clean and soft, gentle volume, fantasy video game spell sound |
| `wand/cast_blood_boil` | AudioEvent.spellCast blood_boil | 4 | 1.2 s |  | magic wand casting dark blood magic, low ominous magical hum with a soft wet pulse, clean and soft, gentle volume, fantasy video game spell sound |
| `wand/fizzle` | needs a hook (cast with empty mana) | 4 | 0.8 s |  | failed spell fizzle, weak sputtering spark and puff, short |
| `wand/recharge` | needs a hook (wand recharged) | 3 | 1.2 s |  | magic wand recharging, rising soft hum ending in a gentle click, short |
| `wand/slot_switch` | needs a hook (wand slot switch) | 4 | 0.4 s |  | quick wooden wand handling click and soft magical tick, very short |
| `wand/spell_hit` | *_impact spells; today spell_hit.wav | 5 | 0.8 s |  | magic projectile impact on rock, sharp burst and debris crackle, short |
| `pickup/gold` | needs a hook (gold pickup) | 6 | 0.6 s |  | picking up a few gold coins, bright metallic clink, short |
| `pickup/flask_collect` | flask pickup; today flask_collect.wav | 4 | 0.8 s |  | picking up a glass potion flask, glass clink and liquid slosh, short |
| `pickup/flask_pour` | flask pour; today flask_pour.wav | 3 | 2 s |  | pouring liquid out of a glass flask, glugging stream, close |
| `pickup/flask_throw` | flask throw; today flask_throw.wav | 4 | 0.8 s |  | throwing a glass flask, quick whoosh with liquid slosh, short |
| `pickup/item` | item pickup; today item_pickup.wav | 4 | 0.8 s |  | picking up a small metal and leather item, short pleasant rustle and clink |
| `pickup/perk` | needs a hook (perk taken) | 2 | 2 s |  | mystical power gained, deep resonant shimmer swelling and settling, magical |
| `material/explosion_small` | AudioEvent.explosion (low power) | 3 | 2 s |  | small explosion in a cave, sharp blast, dirt and pebbles falling |
| `material/explosion_medium` | AudioEvent.explosion (mid power) | 3 | 3 s |  | medium explosion in a cave, punchy blast, rumbling debris |
| `material/explosion_large` | AudioEvent.explosion (high power) | 3 | 4.5 s |  | huge explosion in a cave, deep boom, shockwave, long rumbling collapse |
| `material/ignite` | materialContact fire (new fire) | 4 | 1 s |  | fire igniting, quick whoosh as flames catch, short |
| `material/fire` | materialContact fire (ongoing); today fire_crackle.wav | 2 | 6 s | loop | steady crackling fire, burning wood and oil, flames, close |
| `material/splash` | materialContact water; today water_splash.wav | 5 | 1 s |  | splash into water, falling debris hitting a pool, close |
| `material/water_flow` | materialContact water (flowing); today water_flow.wav | 2 | 6 s | loop | steady trickling water flowing over cave rocks, close |
| `material/lava_bubble` | materialContact lava; today lava_bubble.wav | 4 | 1.5 s |  | thick molten lava bubble popping, deep gloopy burst |
| `material/acid_sizzle` | materialContact acid; today acid_sizzle.wav | 4 | 1.5 s |  | acid eating through rock, harsh fizzing sizzle |
| `material/steam_hiss` | materialContact water+lava/fire; today steam_hiss.wav | 4 | 1.5 s |  | steam bursting from water on hot rock, sharp hiss |
| `material/ice_crack` | needs a hook (ice cracks) | 4 | 1 s |  | ice cracking under stress, sharp creaking snap |
| `material/ice_shatter` | needs a hook (ice breaks) | 4 | 1.5 s |  | block of ice shattering into pieces, crystalline crash and tinkle |
| `material/rock_crumble` | materialContact rock; today rock_crumble.wav | 5 | 1.5 s |  | rocks crumbling and tumbling down, gravel cascade |
| `material/sand_pour` | materialContact sand; today sand_shift.wav | 4 | 2 s |  | loose sand pouring and shifting, soft hiss of grains |
| `material/gunpowder_fizz` | materialContact gunpowder + fire | 3 | 1.5 s |  | gunpowder fuse fizzing and sparking, crackling hiss |
| `material/electric_zap` | materialContact electricity; today electric_zap.wav | 5 | 1 s |  | electric spark zap, crackling discharge, short |
| `material/gas_whoosh` | materialContact gas + fire | 3 | 2 s |  | flammable gas igniting, sudden deep whoosh of fire |
| `material/gas_hiss` | materialContact gas; today gas_hiss.wav | 2 | 3 s | loop | steady gas leaking from a crack, soft continuous hiss |
| `world/cave_in` | needs a hook (world event: cave-in) | 2 | 6 s |  | cave ceiling collapsing, deep rumble, falling boulders, dust |
| `world/flood_pulse` | needs a hook (world event: flood pulse) | 2 | 5 s |  | sudden rush of floodwater through tunnels, roaring surge |
| `world/gas_sweep` | needs a hook (world event: gas sweep) | 2 | 5 s |  | poison gas sweeping through a cave, eerie low hissing rush |
| `world/debris_shower` | needs a hook (world event: debris) | 3 | 4 s |  | shower of small rocks and debris falling from a cave ceiling |
| `world/falling_ice` | BiomeHazard.fallingIce | 4 | 2 s |  | icicle breaking off a cave ceiling and smashing on the ground |
| `world/level_exit` | needs a hook (level exit) | 2 | 3 s |  | magical portal opening and pulling you through, deep whoosh and shimmer |
| `world/sanctuary_enter` | needs a hook (sanctuary enter) | 1 | 4 s |  | heavy stone door opening into a calm sanctuary, warm resonant hum |
| `world/door_open` | door open; today door_open.wav | 2 | 1.5 s |  | heavy wooden door creaking open, iron hinges |
| `world/door_close` | door close; today door_close.wav | 2 | 1.2 s |  | heavy wooden door slamming shut, iron latch |
| `creature/attack_swipe` | needs a hook (melee attack) | 5 | 0.7 s |  | creature claw swipe, fast whoosh, short |
| `creature/spit` | needs a hook (spitling, turretmoth shot) | 4 | 0.8 s |  | creature spitting a glob of slime, wet launch, short |
| `creature/alert` | needs a hook (creature notices player) | 4 | 1 s |  | small cave creature alarmed chitter and hiss, short, no human voice |
| `creature/wings` | needs a hook (emberwing, splitwing flight) | 2 | 3 s | loop | leathery wings flapping steadily, cave creature in flight |
| `creature/burrow` | needs a hook (worms burrowing) | 2 | 5 s | loop | giant worm burrowing through earth, grinding dirt and rock, continuous |
| `creature/boss_roar` | needs a hook (boss appears) | 2 | 4 s |  | monstrous roar of a huge cave beast, deep and terrifying, echoing |
| `creature/boss_phase` | needs a hook (boss phase change) | 2 | 4 s |  | giant monster enraged, deep guttural growl with rumbling ground |
| `creature/boss_slam` | needs a hook (boss slam attack) | 3 | 2.5 s |  | enormous creature slamming the ground, heavy impact, rocks shaking |
| `ui/menu_move` | needs a hook (menu move) | 4 | 0.3 s |  | soft subtle interface tick, short wooden click |
| `ui/confirm` | needs a hook (menu confirm) | 3 | 0.6 s |  | pleasant interface confirm sound, soft magical chime, short |
| `ui/back` | needs a hook (menu back) | 3 | 0.5 s |  | soft interface back sound, low muted wooden tap, short |
| `ui/error` | needs a hook (not allowed) | 3 | 0.6 s |  | interface error buzz, dull low thunk, short |
| `ui/inventory_open` | needs a hook (inventory open) | 2 | 0.8 s |  | opening a leather satchel, buckle and flap, short |
| `ui/inventory_close` | needs a hook (inventory close) | 2 | 0.8 s |  | closing a leather satchel, flap and buckle, short |
| `ui/map_open` | needs a hook (map open) | 2 | 1 s |  | unrolling an old parchment map, paper rustle, short |
| `ui/grid_place` | needs a hook (spell placed in crafting grid) | 4 | 0.6 s |  | placing a small rune stone into a slot, soft stone click and faint shimmer |
| `ambience/surface` | AudioEvent.ambientBed surface | 1 | 40 s | loop | cave entrance ambience, soft wind through the opening, distant water drips, no music |
| `ambience/mine` | AudioEvent.ambientBed mine | 1 | 40 s | loop | abandoned mine ambience, creaking timber supports, settling dust, distant drips, no music |
| `ambience/coal` | AudioEvent.ambientBed coal | 1 | 40 s | loop | underground coal works ambience, low machinery hum, distant clanks, no music |
| `ambience/flooded` | AudioEvent.ambientBed flooded | 1 | 40 s | loop | flooded cave ambience, water gently lapping against rock, echoing drips, no music |
| `ambience/frozen` | AudioEvent.ambientBed frozen | 1 | 40 s | loop | frozen ice cave ambience, cold wind, ice creaking and groaning, no music |
| `ambience/fungal` | AudioEvent.ambientBed fungal | 1 | 40 s | loop | damp fungal cave ambience, soft squelches, spores, slow drips, no music |
| `ambience/ember` | AudioEvent.ambientBed ember | 1 | 40 s | loop | volcanic cave ambience, deep lava rumble, bubbling magma, hot hiss, no music |
| `ambience/crystallab` | AudioEvent.ambientBed crystallab | 1 | 40 s | loop | crystal laboratory cave ambience, faint electric hum, resonant crystal tones, no music |

87 sounds, 284 takes, 730 s of audio.
