# Creatures

The species catalog (`speciesCatalog` in
`Sources/SimulationCore/Session/CreatureSpecies.swift`) is the source of truth
for what a creature is, and `CaveBiomeRoster` for where one appears. This page
reads both at a glance; `CreatureDocumentationTests` holds the two tables below
to the catalog, the rosters and the pinned placement gaps. The rules that run
a creature are in [Cave World and Cave Run](cave-world-and-cave-run.md), the
streamed spawn plan in [World Streaming](world-streaming.md).

## Species

Size is the body in cells, width by height. `segments` counts a segmented
body's trailing segments. `gold` is the amount every death drops. `loot` names
the weighted table rolled once on top of it, and any flask the creature
carries. `detection` is the radius in cells at which it notices a target.

| id | size | segments | health | movement | attack | resistance, armor | faction | gold | loot | detection | spawn tags | status |
|----|------|----------|--------|----------|--------|-------------------|---------|------|------|-----------|------------|--------|
| `crawler` | 4x3 | 0 | 3 | ground | melee | fleshy, 0 | cavern | 5 | standard | 30 | ground | rostered |
| `basher` | 5x4 | 0 | 6 | ground | melee | armored, 4 | cavern | 8 | standard | 25 | ground | rostered |
| `scuttler` | 3x2 | 0 | 2 | ground | melee | fleshy, 0 | cavern | 3 | standard | 35 | ground | rostered |
| `bounder` | 3x3 | 0 | 3 | hopper | melee | fleshy, 0 | cavern | 5 | standard | 30 | ground | rostered |
| `skitter` | 2x2 | 0 | 2 | hopper | melee | fleshy, 0 | cavern | 4 | standard | 28 | ground | rostered |
| `emberwing` | 3x3 | 0 | 4 | flyer | melee | elemental, 0 | cavern | 4 | emberwing (oil flask) | 40 | air, fire | rostered |
| `slimeskimmer` | 3x2 | 0 | 2 | swimmer | melee | fleshy, 0 | cavern | 3 | standard | 25 | liquid, slime | rostered |
| `crystalstalker` | 4x3 | 0 | 5 | climber | melee | mechanical, 2 | cavern | 6 | standard | 35 | solid, crystal | rostered |
| `spitling` | 4x4 | 0 | 4 | flyer | aimedBolt | soft, 0 | cavern | 5 | standard | 40 | air, fire | rostered |
| `chargeshade` | 4x4 | 0 | 5 | ground | chargeDash | soft, 0 | cavern | 6 | standard | 45 | ground | rostered |
| `burstback` | 5x4 | 0 | 6 | flyer | burst | soft, 0 | cavern | 6 | standard | 40 | air | rostered |
| `turretmoth` | 4x4 | 0 | 8 | ground | stationaryTurret | armored, 4 | cavern | 6 | standard | 50 | solid | rostered |
| `healmender` | 4x4 | 0 | 3 | flyer | allyHealer | soft, 0 | cavern | 3 | standard, carries 8 water | 40 | air | rostered |
| `cowardmite` | 2x2 | 0 | 2 | ground | cowardFlee | soft, 0 | cavern | 2 | standard | 30 | ground | rostered |
| `suicidegrub` | 3x3 | 0 | 3 | ground | suicideBlast | soft, 0 | cavern | 3 | standard | 25 | ground | rostered |
| `smallworm` | 1x1 | 8 | 20 | burrower | melee | soft, 0 | cavern | 0 | none | 128 | burrower, soft | not spawned: no roster row |
| `largeworm` | 1x1 | 20 | 60 | burrower | melee | soft, 0 | cavern | 0 | none | 160 | burrower, hard | not spawned: no roster row |
| `broodmaw` | 5x4 | 0 | 8 | ground | melee | standard, 0 | brood | 6 | none | 25 | splitter, ground | rostered |
| `broodmite` | 3x3 | 0 | 4 | ground | melee | standard, 0 | brood | 4 | none | 20 | splitter, ground | split child |
| `splitwing` | 4x3 | 0 | 5 | flyer | melee | standard, 0 | brood | 5 | none | 30 | splitter, air | rostered |
| `splitling` | 2x2 | 0 | 2 | ground | cowardFlee | soft, 0 | brood | 2 | none | 15 | splitter, ground | split child |
| `hexmage` | 4x6 | 0 | 6 | ground | caster | soft, 0 | cavern | 6 | standard | 40 | none | not spawned: no roster row |
| `summoner` | 4x4 | 0 | 8 | ground | cowardFlee | soft, 0 | cavern | 6 | standard | 40 | none | not spawned: no roster row |
| `minion` | 3x2 | 0 | 2 | ground | melee | soft, 0 | cavern | 0 | none | 35 | none | not spawned: no roster row |

- **Movement.** `MovementStepperFactory` gives `ground` the ground walker,
  `hopper` the hopper stepper and `burrower` the burrower stepper. `flyer`,
  `swimmer` and `climber` have no stepper of their own: they move with the
  ground walker's rules, so they fall, stand and walk like ground creatures.
  The mode still sets Cave Run group size (flyers and swimmers arrive one or
  two at a time).
- **Resistance.** `DefenseProfiles` defines `fleshy`, `armored`, `mechanical`
  and `elemental`. `soft` and `standard` are not defined there and resolve to
  `fleshy`.
- **Loot.** Species with no table still drop their gold.
- **Neutrality.** The `skitter` is neutral to the player until hurt.
- **Splits.** `broodmaw` splits into two `broodmite`; a `broodmite` and a
  `splitwing` each split into two `splitling`.
- **Summons.** A living `summoner` attempts to call one `minion` every 180 ticks
  (`CreatureSpecies.summonProfile`), the first time 180 ticks after it starts
  living. It needs no sight of the player and keeps calling while it wanders or
  flees; the schedule uses no RNG. The minion takes the first of the offsets
  (4,0), (4,-1), (-3,-1), (-3,0), (-3,1) and (4,1) from the summoner's
  lower-left cell (y up) where its whole body is inside the world, stands as a
  ground walker does, touches no blocking or damaging cell and overlaps neither
  the player nor a living creature. An attempt is lost, with nothing banked,
  when the summoner is attack-blocked (frozen) or dead, the living creature cap
  is full, or no offset is valid; the next one comes a full interval later. The
  minion neither acts nor is hurt on the tick it appears. The interval is read
  from `Creature.phase`, so the timer survives Save and Continue in Cave Run; a
  streamed save holds no creatures ([streamed run](world-streaming.md)), so
  there it restarts after a load. A `minion` appears only through a `summoner`,
  and neither is in any roster. A `minion` lives 600 creature ticks
  (`CreatureSpecies.lifetimeTicks`), frozen and stunned ones included: called on
  tick S, it dies on tick S+600 without moving or attacking. The death leaves its
  normal remains and frees its place under the living creature cap, but gives no
  kill credit and no loot, even if it is hit on that tick.

## Biome matrix

Columns are biome levels 1 to 8, which are the streamed world's bands 0 to 7.

- `R` rostered and placed in both Cave Run and the streamed world.
- `C` placed by Cave Run only.
- `B` placed by the streamed world only.
- `0` rostered but placed in neither.
- `S` not rostered; appears only as a split child.
- `-` not rostered.

"Placed" refers to the fixed-seed samples of `CreatureRosterBreadthTests` (Cave
Run) and `StreamedCreatureSpawnPlanTests` (streamed).

| id | L1 | L2 | L3 | L4 | L5 | L6 | L7 | L8 |
|----|----|----|----|----|----|----|----|----|
| `crawler` | R | C | - | R | R | - | - | - |
| `basher` | - | R | R | - | R | - | R | - |
| `scuttler` | R | - | - | R | - | R | - | - |
| `bounder` | B | - | R | - | - | - | - | R |
| `skitter` | - | B | R | - | - | - | - | - |
| `emberwing` | - | R | 0 | - | - | - | R | - |
| `slimeskimmer` | 0 | - | - | 0 | - | 0 | - | - |
| `crystalstalker` | - | - | - | R | 0 | - | - | 0 |
| `spitling` | - | - | R | R | R | R | R | R |
| `chargeshade` | - | - | R | - | - | - | R | - |
| `burstback` | - | - | - | R | R | R | R | R |
| `turretmoth` | - | - | - | - | R | R | R | R |
| `healmender` | R | R | - | R | R | - | - | R |
| `cowardmite` | R | R | - | - | - | R | - | R |
| `suicidegrub` | - | R | - | - | R | - | R | - |
| `smallworm` | - | - | - | - | - | - | - | - |
| `largeworm` | - | - | - | - | - | - | - | - |
| `broodmaw` | - | - | - | - | - | R | - | - |
| `broodmite` | - | - | - | - | - | S | - | - |
| `splitwing` | - | - | R | - | - | - | R | - |
| `splitling` | - | - | S | - | - | S | S | - |
| `hexmage` | - | - | - | - | - | - | - | - |
| `summoner` | - | - | - | - | - | - | - | - |
| `minion` | - | - | - | - | - | - | - | - |

## Placement gaps

A gap is a rostered row that places nothing in one mode: over Cave Run seeds
42 and 1 to 8 (the breadth test), or in the streamed sweep's sample of 4,096
chunks per band (the sweep test). Three causes recur:

- **Rounding.** The Cave Run budget
  `round(countBudget × depthScaling × bandWeight × levelScale)` comes to 0
  ([budget formula](cave-world-and-cave-run.md)). The streamed plan rounds no
  per-kind budget.
- **No site.** No body position satisfies the floor requirement and all the
  kind's spawn rules together. For the rows below this is a count over every
  open floor position in those nine Cave Run worlds, or over 256 chunks of the
  streamed band; it does not prove that no seed or chunk holds one.
- **Rare site.** That count finds a few sites, but the sweep's sample places
  the kind on none.

| Mode | Rows | Cause |
|------|------|-------|
| Cave Run | `slimeskimmer` L1, L4, L6 | No site, by construction: `inSlime` needs slime in the floor row, every floor cell must block a body, and slime does not. |
| Streamed | `slimeskimmer` b0, b3, b5 | The same contradiction. |
| Cave Run | `skitter` L2 | Rounding: 1 × 0.5 × 0.6 = 0.3. It reaches 1 only if every candidate lies in the surface band. |
| Cave Run | `emberwing` L3 | Rounding: 1 × 0.5 × 0.75 is at most 0.375 at any band weight. |
| Cave Run | `bounder` L1 | Rounding: 1 × 0.8 × 0.6 = 0.48, the weight of the deep band just below the spawn. |
| Cave Run | `crystalstalker` L5 | No site: few floors have a ceiling within 2 rows above the body, and none of those has ice within 2 cells (`onCeiling`, `inIce`). The budget, 1 × 0.8 × 0.6 = 0.48, would also round to 0 in the deep band. |
| Cave Run | `crystalstalker` L8 | No site: none satisfies both `onCeiling` and `inCrystal`; crystal comes only from crystal clusters. |
| Streamed | `crawler` b1 | Rare site: 5 of 5,249 floor positions have lava or gunpowder within 3 cells of the body (`nearLava`). |
| Streamed | `emberwing` b2 | No site: the sample holds neither lava nor gunpowder (`nearLava`). |
| Streamed | `crystalstalker` b4 | Rare site: 4 of 5,227 floor positions satisfy both `onCeiling` and `inIce`. |
| Streamed | `crystalstalker` b7 | No site: the sample holds no crystal (`inCrystal`). |

## Axis coverage

"Spawned" means rostered or produced by a split, whether or not the row places.

| Axis | Spawned in generated worlds | Catalog only |
|------|-----------------------------|--------------|
| Movement | ground, hopper, flyer, swimmer (rostered, never places), climber | burrower |
| Attack | melee, aimedBolt, chargeDash, burst, stationaryTurret, allyHealer, cowardFlee, suicideBlast | caster |
| Defense | fleshy (also named `soft` and `standard`), armored, mechanical, elemental | none |
| Faction | cavern, brood; one species neutral to the player | none |
| Body footprint | 2x2, 3x2, 3x3, 4x3, 4x4, 5x4 | 1x1 segmented, 4x6 |
| Loot | standard, emberwing, none, one carried flask (healmender) | none |

The catalog holds 24 species: 17 are rostered, 2 appear only as split children
and 5 are not spawned.
