# Materials and reactions

## Material catalog

Every per-material constant lives in one row:
`MaterialCatalog.properties(of:)` in
`Sources/SimulationCore/Materials/MaterialCatalog.swift` is one exhaustive
switch over `Material` (no `default`) returning a plain-value
`MaterialProperties`, read as `material.properties`. Keeping the constants in
one table means a material's numbers are reviewed in one place and a new
material cannot compile without a full row. Behavior stays in the steppers
(`MaterialBehavior` subclasses, one file each); a row only names its stepper.

Fields and their consumers:

- `stepper` (`MaterialStepper`): picks the shared behavior instance through
  `MaterialCatalog.withBehavior(stepper:_:)`, the only material-to-behavior
  factory; `MaterialBehavior.forMaterial(_:)` and the static dispatch helpers
  (`acts(for:)`, `usesDirection(for:)`, `destinations`, `secondaryDestinations`,
  `resolve`) go through it.
- `phase` (`MaterialPhase`): `Material.isPowder` and `MaterialBehavior.isPowder`
  are `phase == .powder`. The other phases are declared.
- `hardness`: `Material.hardness` and `MaterialBehavior.hardness`; read by both
  schedulers' explosions, digging and burrowing creatures.
- `density`: declared. Sinking rules live in the steppers; the catalog test
  keeps the values ordered the way those rules act (powders and ice sink in
  water and oil, water and acid sink in oil, steam is lightest).
- `tags`: `blocksCharacter` (`Material.blocksCharacter`), `passThrough`
  (`Material.isPassThrough`), `indestructible` (`Material.isIndestructible`),
  `contactActor` (`MaterialContact.isActor`), `canBurn`
  (`MaterialContact.canBurn`).
- `assetName`: `Material.assetName` (audio keys).
- `combustion` (ignition threshold, burnout age): `MaterialBehavior.ignitionThreshold`
  and `FlammableBehavior.burnoutAge`; a flammable stepper whose row has no
  combustion traps.
- `motion` (gravity direction, terminal speed, step cap): non-nil exactly for
  materials that carry vertical velocity; read by `MaterialVelocityResolver`
  and `SaveCodec.isValidMotion`.
- `corrodibility`: how acid dissolves a neighbor, one of the
  `MaterialProperties.Corrodibility` values. 0, acid-proof: metal, glass, bone
  and every row not named under 1 or 2. 1, column-gated: solid, sand and corpse
  dissolve with certainty when the acid's `x` is a multiple of 4 and never
  otherwise. 2, hardness-scaled: in any column, with a chance of
  `max(1, 100 - hardness)` in 256 per acid turn (topsoil 85, coal 80,
  permafrost 70, wood 65, sandstone 30, volcanic rock 15, dense rock 5). A turn
  draws one 8-bit roll from eight `rng` calls at its first value-2 neighbor and
  holds every value-2 neighbor against it; a turn without one draws nothing
  extra.
- `viscosity`: slime moves on processed turns where its phase counter is a
  multiple of this value (3); every other row is 1.
- `blastFireChance`, `blastSteamChance`: percent chances a cell destroyed by an
  explosion becomes fire or, when the fire roll misses, steam; the same roll is
  compared to both. Read by both schedulers.
- `thermal`: heat capacity, conductivity, ambient loss, start temperature and
  the changes on warming and cooling (`ThermalProperties`). The heat exchange
  pass and the contact reactions read it.
- `solubility`, `stainEffect`: declared, read by no rule.

Derived values: `Material.isDiggable` keeps its guard chain over the row
(not empty, not pass-through, blocks characters, not indestructible, hardness
in `1...digPower`). A material is flammable exactly when its row has
`combustion` (`isFlammable`); fire spread, lava, gunpowder and burning checks
use that.

Stepper sharing: a stepper reads its home row (`MaterialBehavior.material`). A
row may name another material's stepper only when phase, hardness,
combustion, viscosity and thermal properties equal the home row's;
`crystal` steps with `sanctuaryWall`'s stepper and differs only in tags and
density. Steppers never decide a cell's fate from their own row's tags,
density, asset name, blast chances or hardness; cell decisions read the cell's
own row.

In `SimulationCore`, adding a material takes a `Material` case, its row in
`properties(of:)` (the compiler reports the missing case there), and either an
existing stepper that meets the sharing rule or a new `MaterialBehavior`
subclass with a `MaterialStepper` case, a static instance and its line in
`withBehavior(stepper:_:)`.

`GamePresentation` needs one row in `MaterialPresentation`
(`MaterialPresentation.swift`; its switch has no `default`, so the compiler
reports a missing case): overlay colour, cell palette and optional burning
palette, shimmer, emissive light, optics, light category, wand name and
accessibility name. Every other presentation reader derives from that table.

A material that carries velocity (sand, water and steam do) also takes a
`motion` value in its row and a place in the material checks in `PhasedWorker`
that call the resolver. Without the row value it gets the fallback action, and
`SaveCodec.isValidMotion` rejects a save holding non-zero motion for it. The
resolver and those checks have branches specific to sand or steam to check as
well.

## Material expansion (identifiers 8-15)

Digest version bumped from 4 to 5 and rules version from 2 to 3 for this change.
`slime` and `magicLiquid` count their turns in `turnCount`. Temperatures and
energies are explained in [Heat](#heat).

- `lava` (8): hot viscous liquid. Moves like a liquid but only one destination
  per tick, with no diagonal movement unless straight down is blocked. It
  starts at 1100 °C and hardens to solid at 700 °C once it has given its latent
  heat, 30,100 energy units in all. It cools in the heat exchange pass, through
  its surface and into what it touches. Ignites flammable
  neighbors (pitch/oil/blood) and creates fire in adjacent empty cells. Lava
  moves into fire cells (down, diagonal, sideways) as it does into empty cells:
  the fire is consumed and the destination takes the lava's thermal state.
  On a processed turn with a cardinal water neighbour (checked below, left,
  right, above), lava boils the first one into steam and pays that cell's boil
  price, 3,010 units for water at 20 °C. That turn it does not ignite or flow.
  Lava that passes its hardening point on a boil becomes solid that much cooler
  than 700 °C; one left with 256 units or less gives them to the same steam and
  hardens. A fresh cell boils 10 cells of water at 20 °C. Heating a flammable
  costs lava 1,600 units, or the boil price when that flammable touches water.
  The fire it starts in empty neighbours is free and boils water from its own
  heat, so an open scene boils more water than the lava's own count.
  Treated as a thermal hazard on body overlap in the host.
- `acid` (9): liquid like water. On its turn it checks the neighbor below, left,
  right and above, in that order, and dissolves the first one its
  `corrodibility` rule allows: both the acid cell and that cell become empty.
  With none it moves like water. It does not dissolve liquids, pitch or other
  acid. Solid in a gated column goes with certainty, so it dissolves faster than
  any hardness-scaled tier; this is deliberate, and bone stays immune.
- `blood` (10): liquid like water (same movement and displacement as water).
  Flammable with ignition threshold 60 and burnout 24. Otherwise standard
  flammable reactions.
- `slime` (11): viscous liquid that moves only every third processed turn
  (`turnCount` runs up to its viscosity, 3, and starts over at 0; it may move on
  the turn that starts over). No diagonal movement; moves straight
  down then spreads sideways. Does not displace other materials.
- `ice` (12): solid powder falling like sand (displaces water/oil). Starts at
  -20 °C, or at the temperature of its surroundings where those are colder than
  0 °C but above -20 °C. It melts to water at 0 °C, in the heat exchange pass or
  at once on its own turn beside fire or lava, which pays for it. Water beside
  ice freezes at 0 °C, any other water at -10 °C. Ice that did not move on its
  turn starts the freezing of one cardinal water cell at rest below 0 °C, in the
  order down, left, right, up; the energy stays the same and the heat exchange
  pass does the rest. The pass does not look at cells at rest, so without that
  turn a pool at rest at -5 °C would never freeze.
- `gunpowder` (13): fine powder falling like sand, with a slightly faster fall.
  Explodes on contact with fire/lava or a burning flammable: the gunpowder cell is
  consumed and an explosion request is queued (radius 3, power 100). Explosions are
  processed after the material pass by the rules in [Explosions](#explosions).
  Hardness values: empty/fire/steam=0,
  water/oil/gunpowder/blood=5, pitch/magicLiquid=10, acid/slime=15, lava=20,
  sand=30, ice=40, gold=60, solid=90.
- `gold` (14): dense inert powder falling like sand, displacing water and oil
  (not lava). No reactions.
- `magicLiquid` (15): non-flowing liquid. Each turn transforms one adjacent
  non-empty, non-magic-liquid cell along the cycle solid->sand->water->oil->
  pitch->fire->steam->empty. Consumed (becomes empty) after 8 transformations,
  counted in `turnCount`.

## Heat

Every cell but an empty one has a temperature in 1/16 °C relative to 20 °C and,
while it changes phase, latent heat. One energy unit is one temperature step of
a cell with heat capacity 1. `ThermalPhase` is the only place that turns energy
into temperature, latent heat and phase changes, so every reaction below keeps
the books: what one cell gives, another takes.

**Surroundings.** Each level has an ambient temperature, stated in its biome's
entry (`ambientCelsius`): 12 °C in Flooded Galleries (level 4), -5 °C in
Frozen Vault (level 5), 35 °C in Ember Shafts (level 7) and 20 °C in the others,
in sanctuaries, in Beacon Runs and, unless a scenario says otherwise, in sandbox
worlds. A streamed world takes the values of its depth bands. The value belongs
to a tile of 32 x 32 cells and is that of the tile's centre cell, so a band
border follows the tiles. `AmbientField` holds the rule; each chunk keeps the
values of its four tiles, because a band lookup costs noise. The field follows
from the level or the seed, so it is neither saved nor in a digest.

**Start state.** A cell that is placed, generated or created by a reaction
without a state of its own starts at its material's start temperature, else at
the ambient temperature of the tile it lands in. A material that would start
colder than its surroundings although it is stable at their temperature starts
at that temperature: ice is at rest in Frozen Vault. Cells in their start state
at the ambient temperature are at rest and cost the heat exchange pass nothing.

**Heat exchange pass.** It runs in every tick after the material pass and before
the explosions, without random numbers. Every cell in an active chunk gets a
turn every fourth tick: it exchanges energy with its cardinal neighbours, by the
smaller of the two conductivities, and gives to or takes from the surroundings
at its tile's ambient temperature. Steam conducts badly, with one exception:
once it has begun to condense, a neighbour hotter than 100 °C that is not steam
gives it back the latent heat it lost, up to 64 units a turn. So steam trapped
beside lava stays steam instead of turning into water that the lava boils again
at once. Phase changes by temperature happen here: ice
and permafrost melt, water freezes and boils, steam condenses, lava hardens.
Permafrost conducts like ice and has no loss of its own, so rock at 700 °C all
around it or hot water melts it; a single hot rock cell beside it does not.
Rock passes on at most 2 units a turn and gives far more to its surroundings while
hot, so hot rock, or lava behind a rock floor, does not melt ice noticeably faster
than cold rock; lava or fire touching the ice melts it at once. A
missing or inactive neighbour chunk insulates. A tile of 32 x 32 cells at rest
costs nothing until a cell in it or beside it is off its ambient temperature. A
change of temperature alone wakes no chunk; a phase change does.

**Contact reactions.** They run on a cell's material turn:

| Giver | Taker | The giver pays |
| --- | --- | --- |
| lava | cardinal water, boiled at once | the boil price, 3,010 at 20 °C |
| lava | flammable, one of 8 neighbours | 1,600, or the boil price of the water that flammable touches |
| lava, fire | ice or permafrost, on the frozen cell's own turn | the melting price |
| fire | cardinal water, boiled at once | the boil price; below 170 °C (about four boils) the flame is gone |
| fire, burning pitch, oil, blood or corpse | one flammable of 8 neighbours | nothing: a flame is a source |
| burning fuel | cardinal water, boiled at once; the fuel goes out | what it has above the ambient temperature, combustion adds the rest |
| hot unlit fuel | cardinal water | the boil price, only when its heat above the ambient temperature covers it |

A flammable burns once it holds its ignition point: blood and corpse 170 °C, oil
and coal 220 °C, pitch 270 °C, wood 320 °C. `Combustion.ignitionThreshold` gives
it in units of 40 energy units (2.5 °C) above 20 °C. A burning cell and a flame
lose nothing by conduction or to the surroundings. Unlit oil, blood, pitch and
corpse cool by 2.5 °C on each of their turns down to the ambient temperature; coal and wood cool
only by conduction. Burning coal and wood light a cardinal neighbour at once when
their own temperature reaches its ignition point. Explosions are a source as well.

## Terrain tiers (identifiers 21-29)

Nine terrain materials give the ground different strengths. `solid` stays the
base rock: the tiers fill open cells next to it and never replace it.

| ID | Material | Movement | Hardness | Acid | Heat | Default band |
| --- | --- | --- | --- | --- | --- | --- |
| 21 | `topsoil` | powder, sinks in water and oil | 15 | 85 | none | surface |
| 22 | `sandstone` | static | 70 | 30 | none | underground |
| 23 | `denseRock` | static | 95 | 5 | none | deep |
| 24 | `volcanicRock` | static | 85 | 15 | none | deep, beside lava |
| 25 | `permafrost` | falls and slides like ice, sinks in water and oil | 30 | 70 | melts to water at 60 °C, at once beside fire or lava | surface |
| 26 | `coal` | powder, sinks in water and oil | 20 | 80 | ignites at 220 °C, burns 80 ticks | underground |
| 27 | `wood` | static, burns in place | 35 | 65 | ignites at 320 °C, burns 100 ticks | surface |
| 28 | `metal` | static | 255 | proof | none | deep |
| 29 | `glass` | static, semi-transparent | 200 | proof | none | deep |

Acid is the chance in 256 per acid turn (see `corrodibility` above). Hardness
decides digging and blasts as for any material: a digger of power 60 breaks
topsoil, coal, permafrost and wood; one of power 90 also breaks sandstone,
volcanic rock and `solid`. `permafrost` is declared `static` in its row and
moves through its stepper, as `ice` does.

### Placement

`CaveWorldGenerator` places a tier only in a band whose `densities` list it.
`CaveBiomeConfig.defaultForHeight` lists all nine, in the bands of the table.
The level biomes of `CaveBiomeRoster` list none, so their terrain is `solid`
alone. One row per tier in `CaveWorldGenerator.terrainTiers` holds its cluster
size, spacing and support:

- Falling tiers (topsoil, permafrost, coal) lie on the cave floor. Rock or the
  same cluster fills all three cells below each cell, so nothing drops or slides
  when the simulation starts.
- Static tiers start at a cell with rock above, below or beside it, and
  volcanic rock also needs lava within one cell. A piece that later carving cuts
  off from all rock is removed, or turns into `solid` where it borders a liquid.
- Clusters keep to the rows of their band and stay out of connectors, shafts and
  vaults.

### `solid` as the fallback

Code that names no tier keeps working with `solid`, and needs no change:

- A band without tier densities generates `solid`, as every band does for its
  cave rock, world border, ledges and hazard walls.
- Structures and vaults fit only into `solid`, and only `solid` crumbles to sand
  at the edge of a blast.
- A digging projectile stops at `solid` and at indestructible cells. It passes
  through the tiers, as it does through every other material it cannot dig.

A check for "is this rock" that must hold for the tiers reads
`Material.properties` (`phase`, `hardness`, `blocksCharacter`) instead of
comparing with `.solid`.

### Moving a call site to the tiers

1. For a cave band, add the material to the band's `densities`:
   `.sandstone: CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1)`.
   The multiplier scales how often a cluster starts, `maxPlacements` caps the
   clusters in the band. The generator needs no change.
2. For a hand-built shape (scenario, template), write the tier where it wrote
   `.solid`. Give falling tiers a floor.
3. Generation changes for the seeds that use the band, so record the pinned
   checksums, replay digests and fingerprints that cover it again.

A new tier also needs its `MaterialCatalog` row, a `terrainTiers` row and an
entry in the generator's global caps.

## Explosions

These rules are `Simulation.applyExplosion` and belong to
`SaveCodec.rulesVersion` 26.

The `bomb` and `gunpowder_blast` recipes share radius 4 and power 140. Summed
over 20 blasts (tick keys 1-20), each into a filled area of one material, that
destroys 742 cells of sand, or destroys 124 cells of rock and crumbles 528 more
to sand (`BombBlastStrengthTests`). The `suicidegrub` death blast has radius 4
and power 130.

- **Shape.** A blast covers the round disk `dx*dx + dy*dy <= radius*radius`
  around `ExplosionInput.blastOrigin`.
- **Falloff.** The power at squared distance `d2` is
  `power - (power * d2 * 50) / (radius*radius * 100)` in integer arithmetic:
  the full `power` at the origin and 50% of it on the rim
  (`blastRimPowerPercent`).
- **Shadowing.** Each cell is reached along the integer line from the origin
  (`blastLineMinor`: 8-connected, rounded half up). The cells strictly between
  the origin and the target take their absorption out of the target's falloff
  power; what is left, never below zero, is the received power. A cell that
  survives absorbs 50% of its hardness (`blastAbsorptionPercent`, rounded
  down), a destroyed cell and a cell of hardness 0 absorb nothing, and an
  indestructible cell stops the blast. A blast whose origin is indestructible
  reaches only that cell and changes no cell.
- **Destruction.** A reached cell that is not empty, indestructible or of
  hardness 0 is destroyed when a hash-derived roll (position × tick × salt,
  0-99) is below `clamp(received - hardness, 0, 100)`.
- **Crumbling.** A `solid` cell that is not destroyed but receives at least
  half its hardness turns to `sand`.
- **Outcome.** A destroyed cell becomes empty, fire or steam by a second roll;
  destroyed gunpowder queues a chained blast (radius 3, power 100).
- **Order and limits.** Powers and outcomes are planned from the grid as it was
  before the blast, then written in global y-then-x order. Queued blasts are
  processed FIFO, at most 8 per pass (`maxChainDepth`). A destroyed or
  crumbled cell is claimed for the pass, so no later blast in it changes that
  cell again; a cell a blast reaches but spares is not claimed, so a later,
  stronger blast in the same pass may still destroy or crumble it. At most 512 cells are destroyed per pass (`maxBlastCellsPerTick`);
  once the cap is reached, the rest of the disk in y-then-x order is neither
  destroyed, crumbled nor claimed. The material pass and the projectile pass each have
  their own claims and cap. Cells outside the world or the active region are
  not written.
- **Painted blast.** The paint tool's blast
  ([brush work](core-grid-commands.md#brush-work)) has the brush radius (1-128)
  and power `paintedBlastPower(radius:)` = 280 + radius. It is processed first
  in the material pass and shares that pass's claims, but has no cell cap: it
  covers its whole disk. The blasts it chains from gunpowder keep the 512 cap
  and the depth of 8, and when the tick has a painted blast its damage event is
  the first of the tick's list.
- **Damage events.** Every explosion of a tick, chained and painted ones
  included, appends an `ExplosionDamageEvent` (center, power, radius, tick,
  damage type) to `Simulation.explosionDamageEvents`, in order: the painted
  blast, then the queued and chained explosions, then projectile blasts. In a
  Cave Run the player loses `min(45, 6 * radius)` HP for each event whose disk
  of that radius around the center holds a body cell. A creature takes each
  event's power, in list order, when its center is within Chebyshev 4 of the
  event center, or inside the blast disk; along an axis the reach is
  `explosionDamageReach(radius:)` = `max(radius, 4)`. The events of one tick
  add up, and a creature killed by an earlier event takes no later one
  ([health and damage](cave-world-and-cave-run.md#health-and-damage)).
- **Blocked impact.** An explosive projectile that hits an indestructible cell
  takes as `blastOrigin` the last free cell of its path (the impact cell if the
  path holds no other), so the blast craters the near side. The event stays at
  the impact cell (`ExplosionInput.center`): character damage, audio, flash and
  rigid-body impulse. Otherwise `blastOrigin` equals `center`.
- **Distances outside the disk.** Neighbor heating and debris velocity (both
  from `blastOrigin`) and the rigid-body impulse (from `center`) use Chebyshev
  distance.

## Remains materials (18-20)

Creature deaths leave remains cells (see
[Cave world and Cave Run](cave-world-and-cave-run.md#creature-death-outputs)).
All three are powders that block the character and settle like sand. These
rules belong to `SaveCodec.rulesVersion` 26.

- `corpse` (18): `CorpseBehavior` is a `FlammableBehavior` (hardness 20,
  ignition threshold 60, burnout age 40) that moves through a private
  `SandBehavior` mover, so it falls, slides diagonally and sinks through
  liquids exactly like sand; its flammable reaction runs first and a reaction
  that moves or quenches the cell consumes the turn. Ignition is
  threshold-driven like the other flammables: adjacent fire, lava or burning
  cells heat it, and lava and gunpowder treat it as flammable because
  they test `ignitionThreshold != nil`, not a material list. On burnout the
  cell becomes cold `ash` and, when the cell above is empty, fresh `fire`
  appears there. Acid dissolves corpse (with solid and sand), and an explosion
  that destroys a corpse cell may turn it into fire like the other flammables
  and organics.
- `bone` (19): `BoneBehavior`, hardness 50, an inert powder that falls like
  sand and displaces water and oil. It does not ignite, acid does not dissolve
  it, and an explosion that destroys it leaves empty space.
- `ash` (20): `AshBehavior`, hardness 5, a light powder that falls and slides
  like sand but never displaces another material, so it rests on top of
  liquids. It does not ignite, acid does not dissolve it, and an explosion
  that destroys it leaves empty space.

A species' `deathFluid` is any cell material (crawlers bleed `blood`, the
emberwing bleeds `oil`, the slimeskimmer bleeds `slime`); it is not limited to
`Flask.collectibleLiquids`. Only a `FlaskFill` (a carried or dropped flask)
must hold a collectible liquid. `LootTableTests.testCatalogInvariants` pins
the allowed death fluids.

## Blood + slime mixing

- Trigger: a `.blood` cell with a cardinal-adjacent `.slime` cell (up, down, left, right).
- Probability: seeded RNG via the per-cell direction draw plus coordinate hash — `direction == 1 && ((source.x & 3) == 0)`, roughly 12.5% per processed tick when adjacent.
- Products: both cells become `.empty` (mutual consumption, 2 cells → 2 empty cells; cell count conserved).
- Heat: both cells' thermal state set to `.zero`.
- Conservation: no material created or destroyed beyond the 2→2 conversion; no digest drift.
- Ordering: both positions are added to the `moved` set so neither cell acts again this tick; the source blood cell is the active consumer (checked at the start of `BloodBehavior.resolve()`).
- No new material IDs; no renderer changes.

## Enemy material reactions

`ChimeWarden` reacts to surrounding materials across its 5x6 area and feet:
- Water: quenches burning state, halves patrol step rate.
- Oil / Ice: makes ground slippery, doubling step distance (up to 2 cells).
- Hazards (`fire`, `lava`, `acid`): deals shield damage with 30-tick damage cooldown.
  - Fire / burning flammables: 1 shield damage, ignites warden.
  - Lava: 2 shield damage, ignites warden.
  - Acid: 2 shield damage, does not ignite.
  - Burning warden remains on fire until quenched by water.
  - Taking damage spawns 3 blood cells at warden's feet.
  - Shield zero removes warden from run.

## Burning terrain spread

### Consumption timing
- A burning flammable cell consumes itself once its burn age reaches `burnoutAge`
  processed burning turns: pitch 64, oil 48, blood 24. Pitch is consumed like
  oil and blood: while it burns it stays pitch (ID 5, blocking); on its 64th
  burning turn it becomes empty with zero thermal state, leaving open space
  behind it.
- The final burning turn still transfers heat to its selected target before the
  cell is consumed, so a burnt-out cell can still ignite a neighbour.
- A cell that is quenched by water keeps its burn age and its material; it is
  not consumed on that turn.
- Fire expires to empty after 32 processed turns (unchanged).

### Digest and rules version
- `SimulationSnapshot.digestVersion` bumped from 6 to 7.
- `SaveCodec.rulesVersion` bumped from 5 to 6 (gunpowder behavior change).
- Replay/save compatibility changes: removing charring eliminates solid->pitch
  writes from fire and burning flammables, so old digests and old saves are not
  compatible.

## Steam velocity rule

`Simulation` gives Steam per-tick upward Q8 acceleration and terminal velocity.
Steam cools and condenses in the heat exchange pass, after the material pass has
moved it. The first blocked upward liquid
uses the push-up-or-swap behavior. Steam movement does not gate on
`steamDragPhase`; this motion rule neither reads nor changes that thermal field.

## Contact-event contract (audio-material-contact)

Reactions, burning material, and sand or water falling into a liquid emit
`AudioEvent.materialContact` through the simulation's `audioPlayback` sink. The
events are derived from the actions the material pass already computes. Detection draws no random
numbers, writes no simulation state, and keeps no saved or digested state: grid,
snapshot, digest, replay, save format, rules version and golden digests are
unaffected by it.

### Emitter

`Simulation.audioPlayback` is a public settable property; `CaveRun.setAudioPlayback` assigns it. With no sink attached
the material pass does no contact work (at most two Bool tests per acting cell),
holds no candidate buffer and reserves no worker buffer, splash buffers included.

### Detection point

Detection runs inside `Simulation.advance()`, in each material pass worker's
`processCell`, for each acting cell after its empty-action check
and before any of that action's writes apply, so `materialAt` returns pre-write
materials. Two kinds of cell are examined: actor materials
(`MaterialContact.isActor`: lava, acid, blood, fire, pitch, oil, magicLiquid and
corpse) for reactions and burning, and sand and water
(`SplashDetection.isFaller`) for splashes (see "Splashes"). The candidates are held in
a buffer of at most 16 and played by `play()` once, after the material pass
finishes and before explosions are processed. Each worker
keeps its own best 16 and the tick buffer receives them after every phase (see
"Phased merge"); `play()` still runs once, after the pass. A tick's contact
events therefore precede its explosion and creature events, and `play()` never
runs inside the pass.

### Events (exhaustive)

| Event | `material` | `secondaryMaterial` | Position | Intensity |
|-------|------------|---------------------|----------|-----------|
| lava + water | `lava` | `water` | the water cell | 200 |
| acid dissolves a cell | `acid` | the dissolved cell's pre-write material | the dissolved cell | 180 |
| blood + slime | `blood` | `slime` | the slime cell | 160 |
| quench | `fire`, `pitch`, `oil`, `blood` or `corpse` | `water` | the water cell | 150 |
| magicLiquid transform | `magicLiquid` | the target's pre-write material | the target cell | 140 |
| splash | `sand` or `water` | the liquid hit | the cell where the fall stopped | stored speed / 4 (128 at the threshold, 192 for water at terminal speed) |
| burning `.fire` | `fire` | nil | first burning cell visited in the bucket | 96 |
| burning flammable | `pitch`, `oil`, `blood` or `corpse` | `fire` | first burning cell visited in the bucket | 96 |

A burning flammable carries `fire` as its secondary material because the host
falls back to the `impact-fire` sound (`material/ignite` takes) only for pairs
that contain fire.

### Classification

`MaterialContact.classify` is a pure function of the actor, the source cell,
whether the source is burning, the action's writes and a pre-write `materialAt`.
It walks the writes once. A write to the source cell only records whether the
source is cleared; a write of the actor's own material elsewhere records that
the actor moved. Any other write is matched by actor, and the first match
returns, reading `pre = materialAt(position)` only at that point:

| Actor | Write | Pre-write cell | Event (secondary, intensity) |
|-------|-------|----------------|------------------------------|
| lava | `steam` | `water` | water, 200 |
| acid | `empty` | not `empty` | pre, 180 |
| blood | `empty` | `slime` | slime, 160 |
| blood | `steam`, source burning | `water` | water, 150 |
| fire | `steam` | `water` | water, 150 |
| pitch, oil, corpse | `steam`, source burning | `water` | water, 150 |
| magicLiquid | any material different from `pre` | any | pre, 140 |

When no write matches, the outcome is burning if the actor is fire or the source
is burning, unless the source was cleared and the actor was not placed
elsewhere; otherwise it is none. A burning flammable is pitch, oil, blood or
corpse whose thermal state is burning, read from the chunk already in hand.

The quench rows require a burning source: the flammable behaviour also steams
adjacent water when its unlit cell is hot enough to pay for it, and that stays silent. A cell that
quenched does not also count as burning.

Silent cases: sand, water, steam, ice, slime, bone and ash are never actors, so
apart from splashes their falls, swaps (diagonal and sideways too), liquid flow,
condensation and freezing are silent. Lava hardening without water and lava spawning fire are
silent. Fire expiry and flammable burnout (source cleared, nothing placed
elsewhere) are silent, while burning oil that flows still counts as burning.
Corpse burnout leaves ash in place and, when the cell above is empty, a fire
above it: the burnout tick still counts as burning, the ash is silent, and the
fire plays as burning fire until it expires.

### Splashes

A sand or water cell that falls into a liquid emits one splash candidate when all
five conditions hold:

1. It stops this tick, and the fall speed stored before its action is at least
   `SplashDetection.impactSpeedThresholdQ8` = 512, in Q8 cells per tick (2 cells
   per tick). From rest that takes a drop of at least 5 empty cells.
2. The cell it hit holds a liquid. That is the cell below its stop, where the stop
   is the end of a vertical move, or the cell's own position when it is blocked
   in place or is water that spreads sideways from there. When a cell blocked by
   the liquid swaps down into it, as sand does, the hit cell is the one it swaps
   into, and that is also its stop.
3. That liquid has zero stored motion and is not stamped moved this tick.
4. That liquid did not itself stop in place this tick.
5. That liquid is supported: walking down its column at the end of the pass meets
   static material, a frozen chunk or the coordinate bound before an empty, gas or
   fire cell. The walk covers `SplashDetection.supportDepthLimit` = 64 cells, and
   a column without a gap in them counts as supported.

Conditions 1 to 3 are read in the cell's own turn, within `maximumReach`. A
worker appends the candidate and every in-place stop to its own arrays.
Conditions 4 and 5 need the whole pass, so `Simulation.offerSupportedSplashes`
checks them once, serially, after the last phase, and offers what holds to the
tick buffer just before the drain. They keep falling water from splashing on
itself in mid-air. Where the upper tile acts first (the seams at `y` = 0, 64, 128
and every 64th row), a falling cell above the seam is stopped by water still
waiting for its turn, and the cell above that one would then hit water at rest.

The intensity is the stored speed divided by 4: 128 at the threshold and at
sand's terminal speed (512), 192 at water's (768).

What plays and what does not:

- A body landing over several ticks plays once per tick, faller, liquid and
  bucket. Cells that follow in the same tick stop on material that has just
  stopped, and are silent.
- Water that lands later on a resting, supported puddle at the threshold speed or
  above plays (water, water), a puddle left by the same pour included.
- A continuous pour keeps splashing intermittently rather than on every cell,
  because a landing on a surface that is still moving is silent. Streams 1 and 3
  cells wide, falling about 30 cells into a 40-deep pool for 10 seconds, measure
  3 to 16 splashes per second for sand and water, never more than one in a tick.
- A frozen chunk is a floor: landing on its edge is silent, and water resting on
  it is supported.
- Fast sand that leaves its stop diagonally is silent. Slime, for example, holds
  sand up without giving way, so sand slides off a single slime cell and splashes
  only where nothing lets it slide.
- A real impact is silent when the surface cell moved, was heated or reacted that
  tick (acid eating the wall beside it, for example), or when the column below it
  has a gap or a gas cell at the end of the tick. A gap more than 64 cells down is
  not seen.
- Water poured onto open lava usually does not splash: lava fills the empty cells
  around it with fire, and the lava + water reaction plays instead.
- Sand on acid splashes where the acid lies still. Acid eats sand, solid and
  corpse only in columns whose `x` is a multiple of 4: there it leaves a gap in
  its own floor, or eats sand resting on it before the sand's turn, and only the
  acid reaction plays.

### Cap and ranking

At most 16 contact events play per tick, one per group. A group is
`(actor, other, bucket)` for a reaction, `(faller, liquid, bucket)` for a splash
and the bucket alone for burning, where
a bucket is a 16 x 16 cell area (the shift floors negative coordinates). The
candidate of a group with the smallest key wins; keys are (phase,
`unit.ordinal`, per-unit index). The buffer holds the best 16 by
`ContactCandidate.ranksBefore`, a strict total order over distinct groups, and
plays in that order:

1. Reactions, then splashes, then burning events, regardless of distance.
2. Smaller Chebyshev bucket distance to the character's bucket (0 for every
   candidate when there is no character position).
3. Bucket `y`, then bucket `x`, ascending.
4. `material.rawValue`, then `(secondaryMaterial ?? material).rawValue`.

A candidate offered to a full buffer replaces the last entry only if it ranks
before it. An evicted group offered again ranks the same and loses again. The
buffer's capacity is reserved once and never grows.

### Burning cadence

The due test for a burning bucket is read-only and runs when the candidate is
offered: a bucket is due if it has no cadence entry or the entry is at least 10
ticks old. The cadence entry (`fireCadence`, the tick of the bucket's last
played burning event) is written only when the event plays, at the drain after
the material pass; nothing is forced out. Buckets that are not due never hold a
slot, so a bucket plays at most once per 10 ticks. Ranking is static, so the
guarantee is at least once per 30 ticks for N <= 160 burning buckets when no
reactions or splashes compete for slots. With
more buckets the lowest-ranked can starve, and a flood of reactions or splashes
defers burning events, since both rank first. Consecutive acting cells of one
bucket are tested once per run within one unit (the de-duplication resets per
unit). Every 10th tick the drain drops cadence entries
that are 10 or more ticks old (they act as absent), which allocates a new
dictionary.

The cadence is not saved. After a load, or after a sink is attached mid-run, a
bucket's first burning event may come less than 10 ticks after its last one
before the load. An entry that lies in the future (an older save loaded into the
same instance) counts as absent.

### Character position input

`Simulation.advance(activeChunks:characterPosition:)` receives the character's
cell position as a side input. It only ranks contact events: it is converted to
a bucket for the tick, not stored, digested, saved or replayed. `CaveRun`
passes the character's position; every other caller passes nil.

### Known limitations

- Acid has no hiss of its own: only the cell it dissolves emits, so acid
  dissolving sand emits (acid, sand) like any other dissolved cell.
- Ice is silent: freezing and melting have no event.
- Reactions have no cadence. Fire on a water shore writes steam over water
  every tick it has a cardinal water neighbour, until about four boils have used
  it up, so it emits one (fire, water)
  event per bucket per tick, capped at 16, which outranks sustained fire.
  Lava with a cardinal water neighbour steams one water cell every turn until
  it hardens, so it emits one (lava, water) event per bucket per tick
  (`MaterialContact.offer` keeps one candidate per group), at most `eventCap`
  (16) events per tick, so one isolated fresh cell yields up to 10 events over
  10 ticks.
- Heat spread counts: lava or fire heating a flammable next to water steams the
  water, and the event (lava or fire, water) is emitted at the water cell.

### Phased merge

The material pass merges per-worker contact candidates so that the worker
count changes only which cells a worker visits, not which events play:

- The total order and the cap are the ones above: reactions, splashes, burning,
  then character distance, bucket `y`, bucket `x`, material raw values; at most 16
  per tick, one per group.
- The due test runs at insertion, against the cadence as it stood at the start
  of the tick; the cadence write happens once, at the drain.
- A candidate carries the key (phase, `unit.ordinal`, per-unit index), which
  decides which candidate of a group wins. The per-unit index resets in
  `PhasedWorker.process()`, as the explosion sequence does.
- Each worker keeps its own best 16 in rank order. After every phase
  `MaterialContact.fold` offers each worker's buffer into the tick buffer, where
  a held group is replaced only by a candidate with a smaller key. Rank depends
  only on the group and an earlier phase has a smaller key, so the result is the
  same for every worker count and fold order. The tick buffer drains once,
  after the phase loop, so `play()` still runs after the material pass.
- Splash candidates and in-place stops are merged from the workers after every
  phase and checked once, after the last one. A candidate's key decides which of
  a group wins, and the in-place stops are used as a set, so the merge order does
  not matter.
- Workers receive the phase, `collectsContacts`, the character bucket and the
  cadence through `PhaseContext`, and drop the cadence at the end of
  `runPhase`, so the drain's cadence write does not copy the dictionary.
- The representative of a group (its position within the bucket) is the same at
  every worker count.
