# Materials and reactions

## Material expansion (identifiers 8-15)

Digest version bumped from 4 to 5 and rules version from 2 to 3 for this change.
The eight new materials reuse the existing single `heat` field (plus `isBurning`,
`burnElapsed`, `fireElapsed`) as documented below; no new storage fields were
added.

- `lava` (8): hot viscous liquid. Moves like a liquid but only one destination
  per tick, with no diagonal movement unless straight down is blocked. Heat
  starts at 30000 in both seed modes and cools by 1 per 4 processed turns (the
  cooling phase is stored in `burnElapsed` and travels with the cell); at heat 0
  it becomes solid, so heat-1 lava hardens within 4 turns. Ignites flammable
  neighbors (pitch/oil/blood) and creates fire in adjacent empty cells. Lava
  moves into fire cells (down, diagonal, sideways) as it does into empty cells:
  the fire is consumed and the destination takes the lava's thermal state.
  Water adjacency converts lava to solid and that water to steam.
  Treated as a thermal hazard on body overlap in the host.
  Rule change (rulesVersion 15→16): lava seeds at heat 30000, cools one heat per
  4 processed turns instead of 1 per turn, and flows into fire.
- `acid` (9): liquid like water. Each tick, with small deterministic probability
  (direction draw plus coordinate hash), dissolves one adjacent solid/sand cell:
  both the acid cell and the dissolved cell become empty. Does not dissolve pitch
  or other liquids — including acid itself. Acid does not dissolve acid.
  Rule change (rulesVersion 12→13): acid no longer dissolves adjacent acid; it
  dissolves only solid/sand cells.
- `blood` (10): liquid like water (same movement and displacement as water).
  Flammable with ignition threshold 60 and burnout 24. Otherwise standard
  flammable reactions.
- `slime` (11): viscous liquid that moves only every third processed turn
  (phase counter stored in the heat field: heat increments each turn, movement
  occurs when the value is divisible by 3). No diagonal movement; moves straight
  down then spreads sideways. Does not displace other materials.
- `ice` (12): solid powder falling like sand (displaces water/oil). Melts to
  water when an adjacent cell has heat > 50 or is fire/lava. Freezes adjacent
  water with small deterministic probability when its heat is 0 and no heat source
  is adjacent.
- `gunpowder` (13): fine powder falling like sand, with a slightly faster fall.
  Explodes on contact with fire/lava or a burning flammable: the gunpowder cell is
  consumed and an explosion request is queued (radius 3, power 100). Explosions are
  processed after the material pass: cells within Chebyshev radius are considered in
  global y-then-x order. Each non-empty cell is destroyed when a hash-derived roll
  (position × tick × salt) falls below the destruction chance `max(0, power - hardness)`.
  Destroyed cells become empty; destroyed gunpowder chains with radius 3, power 100.
  Chained explosions are processed FIFO up to depth 8, with a per-tick cap of 512 blast cells.
  Each cell detonates at most once per tick. Hardness values: empty/fire/steam=0,
  water/oil/gunpowder/blood=5, pitch/magicLiquid=10, acid/slime=15, lava=20,
  sand=30, ice=40, gold=60, solid=90.
- `gold` (14): dense inert powder falling like sand, displacing water and oil
  (not lava). No reactions.
- `magicLiquid` (15): non-flowing liquid. Each turn transforms one adjacent
  non-empty, non-magic-liquid cell along the cycle solid->sand->water->oil->
  pitch->fire->steam->empty. Consumed (becomes empty) after 8 transformations,
  counted in the heat field.

## Remains materials (18-20)

Creature deaths leave remains cells (see
[Cave world and Cave Run](cave-world-and-cave-run.md#creature-death-outputs)).
All three are powders that block the character and settle like sand. These
rules belong to `SaveCodec.rulesVersion` 17.

- `corpse` (18): `CorpseBehavior` is a `FlammableBehavior` (hardness 20,
  ignition threshold 60, burnout age 40) that moves through a private
  `SandBehavior` mover, so it falls, slides diagonally and sinks through
  liquids exactly like sand; its flammable reaction runs first and a reaction
  that moves or quenches the cell consumes the turn. Ignition is
  threshold-driven like the other flammables: adjacent fire, lava or burning
  cells raise its heat, and lava and gunpowder treat it as flammable because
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

## Deterministic Steam velocity rule

Deterministic `Simulation` now gives Steam per-tick upward Q8 acceleration and
terminal velocity. Cooling and condensation retain precedence, and the first
blocked upward liquid still uses the established push-up-or-swap behavior.
Deterministic Steam no longer gates movement on `steamDragPhase`; that thermal
field is neither read nor changed by this motion rule. This changes deterministic
Steam replay outcomes and requires save format v5/rules version 14. The
`ResidentSimulation` path still uses the shared phase-gated Steam resolver, so
its cadence is unchanged.

## Contact-event contract (audio-material-contact)

The simulation core emits material contact audio events at a single deterministic
commit point: after the material pass completes and before explosions are
processed. The events are derived from the simulation state; no RNG draws are
used for audio.

### Detection point

- **Scan schedule**: inside `Simulation.advance()`, after the global y-then-x scan
  loop finishes and `isRunningMaterialPass` is set to `false`, before
  `processPendingExplosions` is called.
- **Phased schedule**: inside `Simulation.advancePhasedMaterialPass()` (via
  `mergePhasedWorkers`), after all workers have merged their per-worker
  candidates and fire cadence maps, before `pendingExplosions` are appended.

### Event storage

- Pre-allocated capacity of 16 contact candidates per tick.
- 16×16 cell buckets for spatial aggregation (`Bucket16` matches `SimulationGrid.locate` flooring).
- Per-tick monotonic sequence counter for stable tie-breaking.
- One-off events (reactions) and sustained events (fire burn cadence) share the
  same pool, deduplicated by `(primaryMaterial, secondaryMaterial, bucket)`.
- When the cap is exceeded, the lowest-priority candidate is dropped.

### Priority order (highest first)

1. **One-off > sustained fire**: all one-off reaction events are played before
   any sustained fire event, regardless of distance.
2. **Character Chebyshev distance** to bucket center (closest first).
3. **Bucket order**: `(bucketY, bucketX)` — matches global y-then-x scan order.
4. **Pair rawValue order**: `(primary.rawValue, secondary.rawValue)`.
5. **Sequence number**: earlier per-tick sequence wins.

### Contact classes (exhaustive)

| Class | Primary | Secondary | Intensity | One-off | Trigger |
|-------|---------|-----------|-----------|---------|---------|
| `lava + water → steam` | `lava` | `water` | 200 | yes | A `.lava` write turns adjacent `.water` into `.steam` |
| `lava → solid (cooling)` | `lava` | `solid` | — | no | `.lava` write where pre-material was `.lava` and post is `.solid` (no water→steam in same action) |
| `lava → fire spawn` | `lava` | `fire` | — | no | `.lava` writes `.fire` into an `.empty` cell |
| `acid + solid/sand → empty` | `acid` | `solid` or `sand` | 180 | yes | `.acid` action writes `.empty` over pre-material `.solid` or `.sand` |
| `blood + slime → empty` | `blood` | `slime` | 160 | yes | `.blood` action writes `.empty` over pre-material `.slime` |
| `fire/pitch/oil/blood quench by water` | `fire`/`pitch`/`oil`/`blood` | `water` | 150 | yes | Burning material action writes `.steam` over `.water` AND thermal write lowers heat |
| `fire decay` | `fire` | `fire` | — | no | `.fire` action writes `.empty` over `.fire` (no quench) |
| `pitch/oil/blood decay` | `pitch`/`oil`/`blood` | same | — | no | Self→empty with no quench |
| `steam → water (condensation)` | `steam` | `water` | — | no | `.steam` action writes `.water` over `.steam` |
| `magicLiquid transform` | `magicLiquid` | any non-empty, non-magic | 140 | yes | `.magicLiquid` writes to a non-empty, non-magic cell |
| `sustained fire burn` | `fire` | `fire` | 50–255 | no | Visiting a `.fire` cell or burning cell; rate-limited: min 10 ticks, max 30 ticks between emits per bucket |
| `sustained smolder` | `pitch`/`oil`/`blood` (burning) | same | 80–255 | no | Visiting a burning flammable cell; same rate limit |

### Intensity formulas

- **One-off reactions**: fixed per class (200, 180, 160, 150, 140).
- **Sustained fire** (primary `.fire`): `min(255, 50 + heat / 200)`.
- **Sustained smolder** (burning flammable): `min(255, 80 + heat / 100)`.

### Sustained fire rate limiting

Per 16×16 bucket, track `lastEmitTick` in a map (`fireCadence`) that resets on
simulation init and load. Emit only when `tick - lastEmitTick >= 10`. If
`tick - lastEmitTick >= 30`, force emit even if a one-off from the same bucket
already played this tick (the global best-16 selection handles the cap).

### Phased schedule merge

- Each worker builds its own cap-16 candidate list and `fireCadence` map during
  its phase.
- At `mergePhasedWorkers`, all worker candidates are collected with a global
  sequence key `(unitOrdinal << 32) | perUnitOrdinal`, sorted by `unitOrdinal`
  then sequence (matching explosion merge order).
- The global best-16 selection runs with the same priority order.
- `fireCadence` maps are merged by `max(lastEmitTick)` per bucket.
- Worker scratch is reset after merge.

### Character position input

`Simulation.advance(activeChunks:, characterPosition:)` receives the character's
cell position as a side input (not saved, not digested, not replayed). It is
used only for audio priority. When `nil`, the character is treated as
infinitely distant.

### Test injection

`Simulation._injectMaterialContactAudio(material:secondaryMaterial:position:intensity:)` is `@testable` for unit tests to verify the playback pipeline without triggering detection logic.
