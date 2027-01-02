# Cave world and Cave Run

## Cave world generation

`CaveWorldGenerator` (in `Sources/SimulationCore/World/CaveWorldGenerator.swift`) produces a
larger multi-material grid deterministically from a seed and a bounded world size.
It places all 16 materials. Terrain is organic caverns with character-sized clearance
(see [Cavern layout](#cavern-layout)), followed by connectivity repair. Sand
fills depressions, small 3-8 cell pitch/oil pockets are scattered, and open
[liquid basins](#open-liquid-basins) are sunk into level cavern floors. Extents
stay within `Simulation.coordinateBounds`.

**Pipeline.** The generator places all 16 materials. Bands are stated by grid row
(row 0 = lowest world y); the words "deep" and "shallow" are avoided.
Connectivity repair is described as natural-pipeline behavior only.

**Body.** Generated places have room for the character's 7×16 body
(`FixtureCharacter.width`, `FixtureCharacter.height`).

**Pad and shaft contract.** When the template fits (`width >= 34 && height >= 63`),
a fixed pad and shaft are stamped after the material passes and connectivity
repair, and the shaft exit is opened. The safety margin, `sealHazards`,
structures, support removal and the boss arena follow; then the shaft exit is
checked again, round a placed arena, and opened if one of them closed it.
Lava containment (`containLava`) and `AcidContainment` follow; the first
keeps the exit's whole route open and the second adds nothing but rock in place
of acid. The liquid basins go in last. Geometry (grid coordinates, row
increasing upward):

- `padFloorRow = h - 30`.
- Body: cols 19–25, rows `padFloorRow+1...padFloorRow+16`; the spawn is
  its bottom-left cell.
- Support: row `padFloorRow`, cols 19–25 (solid).
- Room interior: cols 8–28, rows `padFloorRow+1...padFloorRow+22`.
- Shaft band: cols 8–16.
- Flank walls: cols 6–7 and 17–18.
- Clearance radius 10: every cell within Chebyshev distance 10 of the room and
  shaft interiors is `.empty` or `.solid` in the final world; the brief's named
  hazardous materials are also absent there.
- Shaft termination (single rule): scan the unmodified grid for a full-width
  two-row opening in the shaft band, from `minBottomRow = padFloorRow - 31`
  down to `capRow = max(padFloorRow - 47, 2)`. The first opening gives an open
  cave end; otherwise a solid cap is placed at `capRow`. Descent is at least 32
  cells at 256×128.
- Shaft exit (`CaveBodyConnector.openShaftExit`): when the body cannot
  get from the spawn to the largest part of the cave it can move in, the way
  that enters the fewest closed positions is carved. The lowest 16 rows of the
  flank walls may open for it; the rest of the shaft, the room, vaults, the
  landing floor, the border, protected cells and the neighbours of dangerous
  materials may not. Without such a way nothing is carved and the world stays
  valid. Structures and the boss arena keep off the carved cells. When the body
  can already get there, the exit's route is a shortest way from the spawn to the
  lowest place of that part.

**Verified sizes.** 256×128, 128×64 and 1024×512, on the five daily seeds of the
slow-tier matrices (`DailyWorld.seeds`).
The 32-cell shaft descent claim is for 256×128 only. No promise for other sizes.

**Stated limits.**
- The contract is static, with no promise after painting or material motion.
- No exit-reachability claim, no shaft-to-exit link. In rare worlds the way to the
  exit band is blocked and the player has to dig, blast or otherwise make one; that
  is accepted (PLAN.md, "A cave exit may rarely be blocked").
- Cave worlds are not saved.
- Old seeds produce different worlds at templated sizes.

**Safety margins.** Hazards stay at least 6 cells from the goal. Around the
published spawn the guarantee is the purge radius 6 on the pad and shaft.

API: `CaveWorldGenerator(seed:width:height:biomeConfig:)`, `.generate() -> CaveWorld`, and
`.stamp(into:tick:)` which enqueues one `SimulationCommand` per non-empty cell
in chunked 512-cell batches (no giant intermediate array). `CaveWorld` exposes
`cells`, `spawn`, `goal`, `extents`, `vaults`, `structures`, and `materialCounts`. Same seed yields an
identical `CaveWorld`. Internal `generateInspected(stampSpawnTemplate:capturePrePass:)`,
`generateStructureInspected()` (the world with the grid before the structure
pass and the structure-excluded cells) and `generateBasinInspected()` (the world
with its basins, the grid before they were placed, the shaft exit report and the
placer that ran) are available for testing. `CaveRun.init(seed:width:height:biomeConfig:)` constructs
a run with optional biome configuration.

## Biome bands

`CaveRun` world generation supports vertical biome bands through the
`CaveBiomeConfig` parameter. Bands are contiguous, non-overlapping, and cover
the full world height `[0, height-1]` in grid rows (row 0 = top/spawn).

### Types

```swift
public struct CaveBiomeDensity: Equatable, Sendable {
    public let multiplier: Double        // > 0, applied to base placement probability
    public let maxPlacements: Int?       // nil = no cap; 0 = never place
    public let edgeMargin: Int           // cells from band edge where placement is skipped
    public init(multiplier: Double = 1.0, maxPlacements: Int? = nil, edgeMargin: Int = 0)
}

public struct CaveBiomeBand: Equatable, Sendable {
    public let name: String
    public let rowRange: ClosedRange<Int>          // inclusive grid rows [min, max]
    public let densities: [Material: CaveBiomeDensity]
    public let carveThreshold: Double              // default 0.42, lower = more empty
    public let carveFrequency: Double              // default 0.07
    public let maxPools: Int                       // band-local budget of pools, and of puddles
    public let maxPockets: Int                     // band-local pitch/oil pocket budget
    public let maxVeins: Int                       // band-local gold vein budget
    /// Canonical biome name for registry lookup (e.g., "Mossy Surface").
    /// Distinct from `name` which is band-specific (e.g., "Mossy Surface deep").
    public let biomeName: String
    /// Ambient color (linear sRGB) resolved at config build time from one of three sources:
    //   1. Roster `BiomeSpec` fields for the eight main-path biomes.
    //   2. `BiomeRegistry.defaultEntry` for synthetic bands (`defaultForHeight`).
    //   3. The Collapsed Mine registry entry for `collapsedMine`.
    public let ambientColor: SIMD3<Float>
    /// Ambient light level (0–1) resolved at config build time from one of three sources:
    //   1. Roster `BiomeSpec` fields for the eight main-path biomes.
    //   2. `BiomeRegistry.defaultEntry` for synthetic bands (`defaultForHeight`).
    //   3. The Collapsed Mine registry entry for `collapsedMine`.
    public let ambientLight: Float
    /// The themed structure generation stamps into this band's rock; nil for none.
    /// Each roster biome sets one (see [Biome structures](#biome-structures)).
    public let structureKind: CaveStructureKind?
    public init(name: String, rowRange: ClosedRange<Int>,
                densities: [Material: CaveBiomeDensity] = [:],
                carveThreshold: Double = 0.42, carveFrequency: Double = 0.07,
                maxPools: Int = 0, maxPockets: Int = 0, maxVeins: Int = 0,
                biomeName: String = "Default",
                ambientColor: SIMD3<Float> = BiomeRegistry.defaultEntry.ambientColor,
                ambientLight: Float = BiomeRegistry.defaultEntry.ambientLight,
                structureKind: CaveStructureKind? = nil)
}

public struct CaveBiomeConfig: Equatable, Sendable {
    public let bands: [CaveBiomeBand]              // bottom-to-top order
    public let transitionRows: Int                  // 1 or 2, clamped in init
    public init(bands: [CaveBiomeBand], transitionRows: Int = 1)

    public static func defaultForHeight(_ height: Int) -> CaveBiomeConfig

    /// Returns the interpolated ambient color and light for the given world row.
    /// - Row 0 = top of world. Bands ordered deep→surface (increasing row): `bands[0]` = deep (highest row indices), `bands[last]` = surface (lowest row indices).
    /// - `transitionRows` (1 or 2) = blend rows on each side of boundary.
    /// - Transition zone for boundary `shallowerBand (above) → deeperBand (below)` is `[shallowerBand.rowRange.upper - transitionRows + 1 … shallowerBand.rowRange.upper + transitionRows - 1]` centered on `boundary = shallowerBand.rowRange.upper`.
    ///   - `transitionRows = 1`: zone = `[boundary, boundary]` (single row). Returns `shallowerBand` ambient (boundary assigned to upper band). No divide-by-zero.
    ///   - `transitionRows = 2`: zone = `[boundary-1, boundary, boundary+1]` (3 rows). Row `boundary-1` (shallower side) → `t=0` → shallower band. Row `boundary+1` (deeper side) → `t=1` → deeper band. Row `boundary` → `t=0.5` → 50/50 blend.
    /// - Interpolation factor `t` (when `transitionRows >= 2`): `t = (r - transitionStart) / (transitionEnd - transitionStart)` where `transitionStart = boundary - transitionRows + 1`, `transitionEnd = boundary + transitionRows - 1`. `t=0` at shallow side → shallower band; `t=1` at deep side → deeper band.
    /// - Blend: `mix(shallower, deeper, t) = shallower * (1-t) + deeper * t` per component for `SIMD3<Float>`, scalar for `Float`.
    /// - Rows outside zones → that band's ambient.
    /// - Single band config → that band's ambient for all rows.
    /// - Out-of-range rows (row < 0 or row >= height) → clamp to nearest band (row < 0 → surface band; row >= height → deep band).
    /// - No registry lookup at query time — ambient stored on bands at `buildConfig` time.
    public func ambientAt(row: Int) -> (SIMD3<Float>, Float)
}
```

### Biome registry

`BiomeRegistry` (in `Sources/SimulationCore/World/BiomeRegistry.swift`) is a unified,
dictionary-backed registry keyed by biome canonical name (displayName). It is a
value type with fail-closed lookups.

```swift
public struct BiomeRegistry: Equatable, Sendable {
    public let entries: [String: BiomeRegistryEntry]
    public init(entries: [BiomeRegistryEntry])
    public func entry(for name: String) -> BiomeRegistryEntry?
    public var allBiomeNames: [String]
    public static let defaultEntry: BiomeRegistryEntry
}
```

```swift
public struct BiomeRegistryEntry: Equatable, Sendable {
    public let displayName: String          // canonical name (e.g., "Mossy Surface")
    public let ambientColor: SIMD3<Float>   // linear sRGB
    public let ambientLight: Float          // 0–1, precondition enforced
    public let ambientCelsius: Int          // temperature of the surroundings
    public let hazards: [BiomeHazardKind]   // currently only .fallingIce
    public let motifs: [String]             // free-form tags for host UI
    public let palette: [Material]          // decorative material set
    public init(displayName: String, ambientColor: SIMD3<Float>, ambientLight: Float, ambientCelsius: Int,
                hazards: [BiomeHazardKind], motifs: [String], palette: [Material])
}
```

- `BiomeRegistryEntry` enforces `ambientLight ∈ [0, 1]` via `precondition`.
- `entry(for:)` returns `nil` for unknown biomes (fail-closed).
- `defaultEntry` is a built-in fallback with `ambientLight = 0.5`,
  `ambientColor = (0.4, 0.4, 0.45)`, empty hazards/motifs/palette.
  It is used directly by `CaveBiomeConfig.defaultForHeight` for all three
  synthetic bands, and as the default for `CaveBiomeBand` initializer params.
- Production registry is built once at module load by
  `CaveBiomeRoster.registry` (internal `static let`) from the eight private
  `BiomeSpec` entries. It is not a public singleton; host code accesses it
  via `CaveBiomeRoster.registry` if needed (internal to the package).
- `CaveBiomeRoster.config(forLevel:height:)` and `collapsedMine(height:)`
  resolve ambient at build time from the registry and store the values on
  `CaveBiomeBand` fields; `ambientAt(row:)` interpolates from those stored
  fields without any registry lookup.

```swift
internal static let registry: BiomeRegistry = {
    var entries = [String: BiomeRegistryEntry]()
    for spec in allSpecs {
        entries[spec.displayName] = BiomeRegistryEntry(
            displayName: spec.displayName,
            ambientColor: spec.ambientColor,
            ambientLight: spec.ambientLight,
            ambientCelsius: spec.ambientCelsius,
            hazards: spec.hazards,
            motifs: spec.motifs,
            palette: spec.palette
        )
    }
    // Collapsed Mine is its own registry entry (distinct from roster main path)
    entries["Collapsed Mine"] = BiomeRegistryEntry(
        displayName: "Collapsed Mine",
        ambientColor: SIMD3<Float>(0.6, 0.3, 0.15),
        ambientLight: 0.55,
        ambientCelsius: 20,
        hazards: [],
        motifs: ["underground", "ruined"],
        palette: [.pitch, .oil, .gunpowder, .gold]
    )
    return BiomeRegistry(entries: Array(entries.values))
}()
```

Three ambient sources exist in the system:
1. **Roster BiomeSpec** — the eight main-path biomes (levels 1–8) provide
   `ambientColor`, `ambientLight`, `ambientCelsius`, `hazards`, `motifs`, `palette` via their
   private spec fields, copied into the registry at init.
2. **Collapsed Mine registry entry** — a dedicated registry entry distinct from
   the roster, used by `CaveBiomeConfig.collapsedMine`.
3. **`BiomeRegistry.defaultEntry`** — fallback used by `defaultForHeight` for
   all three synthetic bands, and as the default for `CaveBiomeBand` init.

```

```

### Default bands (height = 512; bands scale proportionally to height)

At height 512 (default): surface top third ≈ rows 0–170, underground middle ≈ 171–341,
deep bottom third ≈ 342–511. `CaveBiomeRoster.config(forLevel:height:)` scales band
proportions to any fitting height.

| Band | Rows | Key Multipliers |
|------|------|-----------------|
| deep (bottom ~⅓) | 43–127 | lava 2.0×, acid 1.8×, gunpowder 1.5×, magicLiquid 1.5×, gold 1.3×; ice 0.1× (cap 0) |
| underground (middle ~⅓) | 22–42 | slime 1.8×, blood 1.5×, pitch 1.2×, oil 1.2×; lava 0.7×, acid 0.5× |
| surface (top ~⅓) | 0–21 | gold 1.5×, ice 2.0×, slime 1.5×; lava 0.2× (cap 1), acid 0.1× (cap 0) |

Bands are stored bottom-to-top (`bands[0]` = deep/high gy, `bands[last]` = surface/low gy).
Remainder rows from integer division go to surface first, then underground.

### Main-path biome roster (8 biomes)

`CaveBiomeRoster` (in `Sources/SimulationCore/World/CaveBiomeRoster.swift`) defines
eight distinct biome configurations for Cave Run main-path levels. Selection is
deterministic by level: level 1 → biome 1, ..., level 8 → biome 8; levels > 8
clamp to biome 8.

| Level | Biome Name | Deep Band Signature | Mid Band Signature | Surface Band Signature |
|-------|------------|---------------------|--------------------|------------------------|
| 1 | Mossy Surface | slime 2.2×, blood 1.8×, water 1.5× | ice 2.0×, gold 1.5×, slime 1.8× | ice 2.5×, gold 2.0×, slime 1.5× |
| 2 | Collapsed Mine | lava 3.5×, acid 3.0×, gunpowder 2.5× | pitch 3.0×, oil 2.5×, slime 2.0× | ice 2.5×, gold 1.5×, slime 1.0× |
| 3 | Coal Works | pitch 3.5×, oil 3.0×, gunpowder 2.8× | pitch 2.5×, oil 2.2×, slime 1.8× | ice 2.2×, gold 1.5×, pitch 1.0× |
| 4 | Flooded Galleries | water 4.0×, acid 2.5×, slime 2.0× | water 3.0×, slime 2.2×, blood 1.5× | water 2.5×, ice 2.0×, slime 1.5× |
| 5 | Frozen Vault | ice 4.0×, slime 1.5×, blood 1.2× | ice 3.0×, gold 2.0×, slime 1.8× | ice 3.0×, gold 2.5×, water 1.2× |
| 6 | Fungal Hollow | slime 3.5×, blood 2.8×, magicLiquid 2.0× | slime 3.0×, blood 2.2×, pitch 1.8× | slime 2.5×, gold 1.5×, magicLiquid 1.2× |
| 7 | Ember Shafts | lava 4.0×, acid 3.0×, gunpowder 2.5× | lava 3.0×, pitch 2.2×, oil 2.0× | lava 2.0×, gold 1.8×, ice 1.5× |
| 8 | Crystal Lab | magicLiquid 3.5×, acid 2.5×, gunpowder 2.2× | magicLiquid 3.0×, acid 2.2×, gunpowder 2.0× | magicLiquid 2.5×, gold 2.2×, ice 2.0× |

### Per-biome creature rosters

`CaveBiomeRoster` defines eight biome configurations, each with a creature roster.
`CreatureRosterEntry` (in `Sources/SimulationCore/World/CreatureRosterEntry.swift`) specifies:

- `kind: Creature.Kind` — species to spawn
- `countBudget: Int` — target individuals of this kind before scaling
- `depthScaling: Double` — multiplier on `countBudget`
- `spawnRules: [String]` — spatial filters: `validFloor` (any floor the placement
  accepts), `nearLava` (lava or gunpowder within 3 cells of the body), `inSlime` /
  `inWater` (that liquid in the floor row under the body), `onCeiling` (blocking cell
  within 2 rows above the body), `air` (no blocking cell 3 rows above the body's top),
  `inIce` / `inCrystal` (that material within 2 cells of the body)

The generator builds per-kind candidate pools filtered by `spawnRules`, then
selects via round-robin across kinds in roster order up to each kind's
effective budget:

`round(countBudget × depthScaling × bandWeight × levelScale)`

- `bandWeight` is the mean weight of the distinct bands holding the kind's
  candidates: 0.6, 0.8 and 1.0 for the deep, mid and surface entries of
  `CaveBiomeConfig.bands`. Floors above the foot of the spawn descent are
  preferred; lower floors count only for a kind with no preferred one.
- `levelScale` is 1.0 on levels 1-2, 0.75 on 3-4, 1.0 on 5-6 and 1.25 from
  level 7.

A budget that rounds to 0 places nothing, whatever the terrain. Flyers and
swimmers arrive in groups of one or two, so a group can pass the budget by
one. Global cap: 20 creatures per run; budgets summing past it are scaled
down in proportion. [Creatures](creatures.md) lists every species, the levels
that place it and the rows that place nothing.

| Biome | Kind | Count Budget | Depth Scaling | Spawn Rules |
|-------|------|--------------|---------------|-------------|
| 1. Mossy Surface | crawler | 3 | 1.0 | validFloor |
| | scuttler | 2 | 1.0 | validFloor |
| | bounder | 1 | 0.8 | validFloor |
| | slimeskimmer | 1 | 1.0 | validFloor, inSlime |
| | cowardmite | 1 | 1.0 | validFloor |
| | healmender | 1 | 1.0 | validFloor, air |
| 2. Collapsed Mine | basher | 2 | 1.0 | validFloor |
| | crawler | 2 | 1.2 | validFloor, nearLava |
| | skitter | 1 | 0.5 | validFloor |
| | emberwing | 1 | 0.8 | validFloor, nearLava, air |
| | suicidegrub | 1 | 1.0 | validFloor |
| | healmender | 1 | 1.0 | validFloor, air |
| | cowardmite | 1 | 1.0 | validFloor |
| 3. Coal Works | basher | 2 | 1.0 | validFloor |
| | bounder | 2 | 1.0 | validFloor |
| | emberwing | 1 | 0.5 | validFloor, nearLava, air |
| | spitling | 2 | 1.0 | validFloor, air |
| | chargeshade | 2 | 1.0 | validFloor |
| | splitwing | 2 | 1.0 | validFloor, air |
| | skitter | 2 | 1.0 | validFloor |
| 4. Flooded Galleries | crawler | 2 | 1.0 | validFloor |
| | scuttler | 2 | 1.0 | validFloor |
| | slimeskimmer | 2 | 1.2 | validFloor, inSlime |
| | spitling | 2 | 1.0 | validFloor, air |
| | burstback | 2 | 1.0 | validFloor, air |
| | healmender | 2 | 1.0 | validFloor, air |
| | crystalstalker | 2 | 1.0 | validFloor |
| 5. Frozen Vault | basher | 1 | 1.0 | validFloor |
| | crawler | 2 | 1.2 | validFloor |
| | crystalstalker | 1 | 0.8 | validFloor, onCeiling, inIce |
| | spitling | 2 | 1.0 | validFloor, air |
| | burstback | 2 | 1.0 | validFloor, air |
| | turretmoth | 2 | 1.0 | validFloor |
| | suicidegrub | 2 | 1.0 | validFloor |
| | healmender | 1 | 1.0 | validFloor, air |
| 6. Fungal Hollow | scuttler | 3 | 1.0 | validFloor |
| | slimeskimmer | 2 | 1.0 | validFloor, inSlime |
| | spitling | 2 | 1.0 | validFloor, air |
| | burstback | 2 | 1.0 | validFloor, air |
| | turretmoth | 2 | 1.0 | validFloor |
| | broodmaw | 1 | 1.0 | validFloor |
| | cowardmite | 2 | 1.0 | validFloor |
| 7. Ember Shafts | basher | 1 | 1.0 | validFloor |
| | emberwing | 2 | 1.2 | validFloor, nearLava, air |
| | spitling | 2 | 1.0 | validFloor, air |
| | burstback | 2 | 1.0 | validFloor, air |
| | turretmoth | 2 | 1.0 | validFloor |
| | chargeshade | 1 | 1.0 | validFloor |
| | splitwing | 2 | 1.0 | validFloor, air |
| | suicidegrub | 1 | 1.0 | validFloor |
| 8. Crystal Lab | bounder | 1 | 1.0 | validFloor |
| | crystalstalker | 2 | 1.0 | validFloor, onCeiling, inCrystal |
| | spitling | 2 | 1.0 | validFloor, air |
| | burstback | 2 | 1.0 | validFloor, air |
| | turretmoth | 2 | 1.0 | validFloor |
| | healmender | 1 | 1.0 | validFloor, air |
| | cowardmite | 2 | 1.0 | validFloor |

### Splitter species (split-on-death)

Four species form the `brood` faction and split when they die. Biome rosters
hold the two top parents, `splitwing` on levels 3 and 7 and `broodmaw` on
level 6; `broodmite` and `splitling` appear only as children. Brood creatures
are hostile to every `cavern` creature, so these levels hold fights the player
did not start.

| Kind | Splits Into | Child Count | Child Offsets | Terminal |
|------|-------------|-------------|---------------|----------|
| `broodmaw` | `broodmite` | 2 | (-3, 0), (5, 0) | No |
| `broodmite` | `splitling` | 2 | (-2, 0), (3, 0) | No |
| `splitwing` | `splitling` | 2 | (-2, 0), (4, 0) | No |
| `splitling` | — | 0 | — | **Yes** |

**Behavior.** When a splitter creature dies (any death cause: projectile, explosion,
hazard, starvation), `advanceCreatures` spawns one child at each of its
`SplitProfile` offsets from the parent's position, beside the parent's body.
Children receive deterministic IDs from the monotonic `nextCreatureId`
sequence. Children do not act on their spawn tick.

**Cap.** The per-level alive creature cap `maxAliveCreatures` is 10 on levels
1-2, 15 on 3-4, 20 on 5-6 and 25 from level 7 (its own scale, not the spawn
budget's `levelScale`). The cap counts **alive** creatures only (dead creatures
remain in the array, skipped by the alive gate). It is evaluated per split child
and per called minion at placement time; mid-split cap hit may yield fewer
children than configured, and a minion called at the cap is not spawned.
Placement rejects out-of-world coordinates
(via explicit `Simulation.coordinateBounds` check per body rect), character body
overlap, and overlap with any alive creature.

**Digest.** `sessionDigest` folds all creatures by ascending id — children are
auto-included. `digestVersion` is 24. The digest excludes pickups and
`carriedFlask`; `RunSaveState` saves creatures (`CreatureSaveState`) and
pickups (in the run-state tail), and `carriedFlask` is derived on restore.

### Wand caster (hexmage)

The `hexmage` is a ground creature (4 x 6 cells, 6 health, move interval 6,
detection radius 40, lose-interest radius 60, no bite, faction `cavern`,
`LootTable.standard`) that attacks with `AttackMode.caster`. It is in no biome
roster or spawn plan; authoring and tests place it.

**Wand.** `CreatureSpecies.wandConfig` gives each hexmage its own
`Creature.wandController`: four `firebolt` slots, no modifiers, 100 mana
regenerating 1 per tick, cast delay, recharge and spread 0, seeded from the
creature id. The controller ticks exactly once per creature step while the
hexmage lives, whether or not it can cast, so mana and cooldowns run while it
is idle, wandering or frozen.

**Casting.** It can cast while it has a target, is not frozen, the player's
center is within the detection radius (Chebyshev between centers) and a line of
sight joins the two centers. Stun blocks movement only (`StatusSlots.blocks`),
so a stunned hexmage still casts but does not move. It winds up for 8 ticks,
only when the wand can start a cast, then releases one bolt per tick from its
center toward the player's center; each bolt takes `shotHitPoints` = 7. Losing
eligibility cancels the wind-up and the volley, and the next volley starts with
a full wind-up. With line of sight held, volleys start 38 ticks apart (30-tick
firebolt cooldown plus the wind-up).

**Movement.** It neither follows paths nor patrols a territory. While chasing
or touching the player it steps on its move interval: away from a player closer
than `preferredMinimumDistance` = 16, toward one further than that which is out
of detection range or out of sight, otherwise it holds. Each step needs safe
footing (supported, no lava, acid or fire in the body or floor row). It does
not move while winding up, and wanders like other ground creatures.


### API

```swift
public struct CaveBiomeRoster {
    public static func config(forLevel level: Int, height: Int) -> CaveBiomeConfig
    public static func biomeName(forLevel level: Int) -> String
    public static var biomes: [CaveBiomeConfig]  // all 8 configs at height 128
    public static let allSpecsCount: Int = 8
}
```

Selection is a pure function of level + height; no RNG involved. All configs use
the existing `CaveBiomeConfig` / `CaveBiomeBand` / `CaveBiomeDensity` types.

### Transition interpolation

At band boundaries, `transitionRows` (1 or 2) rows linearly interpolate between
neighbouring bands:
- `weight = (R - dist) / (R + 1)` where `R = transitionRows`, `dist = 0` at boundary
- Carve threshold/frequency and density multipliers are interpolated
- Per-band caps apply on transition rows using the current (source) band's cap

### API

```swift
CaveWorldGenerator(seed: UInt64, width: Int, height: Int, biomeConfig: CaveBiomeConfig? = nil)
CaveRun.init(seed: UInt64, width: Int = 1024, height: Int = 512, biomeConfig: CaveBiomeConfig? = nil) throws
```

### Safety guarantees

- Spawn pad/shaft contract: clearance radius 10, descent ≥ 32 at 256×128
- No acid, gunpowder, magic liquid or fire lies within Chebyshev distance 12 of
  the spawn or the goal, and no lava within 7
- A spawn shaft that opens into a cavern has a rock landing floor a body height
  below the opening, as wide as the template footprint (none when the world floor
  is closer, so a short world such as 128×64 may have no landing floor). Fall
  damage kills from a 74-cell drop, so landing on it costs health but not the
  run, and the character can walk away. Every material between the opening and
  the floor turns to rock; vaults keep their cells
- Lava stays in its pool: `containLava`, which runs after the boss arena and which
  only `AcidContainment` (it adds nothing but rock) and the
  [liquid basins](#open-liquid-basins) (each already walled) follow, leaves no lava with
  an open or loose cell beside or below it, or with gunpowder or permafrost that
  touches it or the flames in the open cells around it. Only
  static material that neither burns nor melts holds lava; powders, other
  liquids, pitch, wood and ice do not. A leaking or touched cell becomes rock.
  Beside a cell that must stay open (the spawn and its shaft, the route of the
  shaft exit, vaults, the arena, the goal) the lava becomes rock instead. Where
  the new walls would close the way from the spawn to the goal (open cells or
  the body) or to the arena door, every leaking lava cell of the world
  becomes rock and no wall is added. Fire that lava starts on its surface can
  still reach burnables above or diagonal to the pool, and gunpowder further
  away; acid and magic liquid can open a wall from outside
- A pool that the spawn template removed leaves nothing inside the spawn room
- Band config validated at init: contiguous, full coverage, multiplier > 0

### Open liquid basins

`CaveBasinPlacer` is the last pass over the grid. It adds two kinds of open liquid:
**pools**, sunk into a level floor, and **puddles**, which fill a hollow the cave already
has. Either may hold every material whose phase is liquid. Pools turn rock into liquid
and puddles turn open cells into liquid, so no way through the cave closes. Acid and
magic liquid lie in a glass lining one cell thick, since acid eats rock and magic liquid
transforms it; magic liquid also touches the cells over its rim, so rock there is glass
as well.

- **Depth**: 1-24 rows, the same for every liquid. A basin may close over the witch,
  who is 16 cells tall: she sinks to the bottom, regains her levitation there, and
  climbs out by jumping and levitating.
- **Pools**: 5-28 cells wide.
  The size is drawn first and cut down to what the floor allows. The surface is level
  and as wide as the pool; below it each side falls off over a drawn number of columns,
  from a sheer wall to a slope over half the pool, and the bottom has bumps, so that
  pools of one size still differ. Rock lies 2 cells beside and below the pool's
  bounding box, 16 rows above the surface are open, and neither rim holds powder. The
  witch is as tall as that: a pool under a lower ceiling would take the place of one
  she can get to.
- **Puddles**: a hollow (`CaveHollow`) is every open cell a liquid poured in there
  would fill, up to a level surface, however wide. At least 5 cells above its
  surface are open. The greatest depth is drawn, the surface is the highest level
  of the hollow within it that meets the rules, and larger hollows tend to be taken
  first. A band that would stay short also fills hollows deeper than drawn, up to 24
  rows, with the lowest surface that meets the rules. What borders the liquid, up to
  its surface, is no liquid and stays where it is: ice is a bank only in a biome below
  0 °C, and nothing that rests on melting ice is one; lava, acid and magic liquid lie in
  plain rock only.
- **Distance of pools**: within 8 cells lies no other liquid, flammable material,
  gunpowder, ice, permafrost or fire, no open cell beside lava (its flames burn
  there), no magic liquid or cell that touches it (it turns them into falling
  matter), no cell that acid can enter or dissolve (`AcidContainment.reach`), and no
  loose powder (one with an open, liquid or gas cell under it or diagonally under
  it), which would move into the pool.
- **Distance of puddles**: lava, acid and magic liquid keep the distance of pools. The others keep
  8 cells from what they react with: lava and the open cells beside it, fire, acid and
  the cells it can enter or dissolve, magic liquid and what touches it, and blood and
  slime from each other. Ice, powders and ores may lie beside them.
- **Distance of both**: more than 8 cells between any two, more than 9 where one holds
  lava. Both stay outside the safety radius around the spawn and the goal, lava and acid
  at least 32 cells away.
- **Nothing falls or flows into a pool from the finished cave**: no matter able to move
  when the cave is finished can get to the pool's columns or the one beside each of them,
  in the row above the surface, however far above or aside it starts
  (`CaveMatterReach`). That matter is every liquid, powder, ice and permafrost
  cell with a move open to it, with what rests on it or flows after it, all that
  magic liquid turns loose, and all that melts at the biome's ambient temperature
  (`CaveBiomeConfig.ambientCelsius`), such as ice at 0 °C or more. It falls, and gunpowder also steps two cells down,
  through a floor one cell thick. Where it lies on the ground or on a pile it
  spreads sideways and slides aslant, off a stack it slides aslant, and it passes a
  solid cell beside it as powder does. A pile may be as high as all matter that gets
  there can fill, so what overflows a pocket is followed over its lip. A clump that
  lands as a column may tip over anything lower than it is tall.
- **Only harmless debris falls into a puddle**: a hollow catches what comes down the
  cave, so ice, sand, gold and other matter that the liquid does not react with may land
  in a water, oil, blood or slime puddle. Nothing may come into lava, acid or
  magic liquid. Since
  debris pushes liquid over the rim, the reach is followed once more with the puddles
  filled and their liquid able to spill: a puddle that would then get something it
  reacts with is drained again, its place goes to another hollow or liquid, and pools
  keep away from where the spill can go.
- **What that does not cover**: what first happens while the world runs. Steam
  rises through the cave, condenses anywhere and can rain into a basin later; the
  basin keeps its rock and lining, but takes up the drops as any open liquid does.
  Nor does the rule cover ice and permafrost that lava or fire melts; matter that acid or a
  burnt support sets free; a column made of two clumps that land at the same moment; or
  slow slime that holds faster matter up in mid-air. `CaveBasinWorldTests` lets the
  daily worlds run for 300 ticks with all steam taken away as it forms. Around a pool it
  fails on any other disturbance, steam that forms within the 8 cells included; a puddle
  must stay full, lose no more liquid than debris took the place of, and hold no
  debris but powder, ice and permafrost.
- **Excluded**: connectors (levelled ledges are allowed), shafts, vaults, the
  spawn template, the landing floor, the shaft exit and its route, the arena, and
  every structure with 8 cells around it.
- **Count and liquid**: a band holds at most
  `min(maxPools, max(1, width * rows / 300))` pools and as many puddles again, of any
  liquids. Each site draws its liquid by the biome's `CaveBiomeConfig.basinLiquids`, one
  chance per liquid, among the liquids that fit there. The roster gives each biome a
  table whose chances sum to 100 (`CaveBiomeRoster`). A liquid that a table does not
  list, such as a newly added material, gets `unlistedBasinChance` (5); a chance of 0
  keeps a liquid out of the biome. The densities and `maxPlacements` of a band apply to
  its veins and pockets, not to basins. A band stays short only where no
  further floor or hollow fits; a hollow is not tried again with a liquid that was
  drained from it.

Sites are taken in an order hashed from the seed, so the same seed, size and
biome configuration give the same basins.

### Cavern layout

`CavernGenerator` produces the base layout before any material pass. It replaced
the noise-corridor, rectangular-chamber, walled-shaft, and side-branch passes.

- **Noise**: three value-noise scales (large caverns, medium chambers, wall detail)
  from the world-seed coordinate hash; no new RNG state. A band's `carveThreshold`
  biases how open its rows are. `carveFrequency` no longer affects the layout.
- **Density**: the threshold is a quantile of the field, raised in fixed steps until
  at least 68% of the world is open before materials are placed.
- **Shaping**: two cellular-automata majority passes, removal of free-floating rock
  under 48 cells, then a morphological opening by 9×18. Every open cell therefore lies
  in an empty 9×18 rectangle (7×16 body, 1 cell each side, 2 cells of headroom).
- **Descents**: one (two at width ≥ 512) meandering descents 12–15 cells wide, built from
  segments 32–48 cells tall that share at least 9 columns over 18 rows, without walls. Skipped when no band has ≥ 34 rows, or the
  world is under 40 rows or too narrow. Interiors stay clear of all material passes.
- **Connectivity**: caverns under 240 cells are filled; others join the largest one by
  the shortest route a 9×18 rectangle can take, until one such rectangle can step to
  every position at which it fits.
- **Ledges**: hash-picked 9-wide stretches of floor are levelled with at most 5 cells of
  fill, and 6 rows above them stay clear of material passes, so players and wide creatures
  have flat ground. A ledge is added only with 23 rows of headroom, and only when every open cell around it
  stays in a 9×18 rectangle and no way of that rectangle is cut; this is the one step after
  the opening that adds rock. In a world of at least 20×38 cells the finished layout
  therefore has room for the body everywhere, in one connected part.
- **Supports**: sand, ice, slime, gold, lava, and pockets sit on rock below them (`gy - 1`;
  rows ascend). A later pass removes loose material left over open space and terrain
  tiers cut off from all rock (see [Terrain tiers](materials-reactions.md#terrain-tiers-identifiers-21-29)).
- **Material passes** may narrow local clearance. `repairConnectivity` carves 9×18.

### Sealed vaults

`VaultGenerator` fills up to ten small cavities (one per 12 288 cells) in solid rock
with gold or magic liquid, more than 16 cells from spawn and goal. They are listed in
`CaveWorld.vaults` (which replaced `branches` and `sealedPocket`) and need digging.

### Biome structures

`StructureGenerator` stamps one sealed, biome-themed room per band that carries a
`CaveBiomeBand.structureKind`. Each roster biome sets one `CaveStructureKind`
(`CaveStructureKind.template` holds its interior pattern):

| Biome | Kind | Pattern |
|-------|------|---------|
| Mossy Surface | `mossColumn` | crystal-capped pitch column |
| Collapsed Mine | `timberSupport` | pitch props under a pitch beam |
| Coal Works | `coalSeam` | lens-shaped pitch seam |
| Flooded Galleries | `submergedRuins` | crystal pillars under an ice sheet |
| Frozen Vault | `frostCrystal` | ice diamond around a crystal core |
| Fungal Hollow | `mushroomCap` | pitch cap on a crystal stalk |
| Ember Shafts | `basaltColumn` | crystal columns between solid columns |
| Crystal Lab | `crystalCluster` | crystal diamond cluster |

The motifs use only `solid`, `crystal`, `ice` and `pitch`, the materials that
exist for them. A band without a kind (synthetic and default configs) places
nothing and costs no hash call, so such worlds are unchanged.

`CaveWorld.structures: [CaveStructure]` lists the placed structures in placement
order. A `CaveStructure` holds its `kind`, its `center` (world coordinates),
`wallCells` (the one-cell solid ring, as flat grid keys) and `interiorMaterials`
(every interior key with the material its pattern assigns). `CaveWorld` built
outside the cave generator has no structures.

**Pipeline position.** The pass runs after `sealHazards` and before
`enforceBorders`; the later passes touch only the border, the spawn and goal
cells, cells over open space, the boss arena (which keeps clear of structures)
the neighbours of lava (which a room keeps at a distance) and acid (which becomes
rock, see below), so a stamped footprint survives them. The pass itself writes only
the non-solid interior cells and, where a room replaces hazards, the rock in their
place.

**Placement.** A footprint is the interior plus its one-cell ring. Bands are
visited round-robin from a hashed start (salt `0x57C700`). Per band the search
tries 400 hashed centers inside the band's rows, then scans the rows in raster
order from a hashed offset, and takes the first center that fits; a band where
none fits is searched once more with hazards counted as rock (last rule below), and
a band where that fails too places nothing. A center fits when:

- every footprint cell is `solid` in the grid at that point, and in no earlier
  footprint;
- no footprint cell lies in the shaft, tunnel, vault, spawn-template footprint
  (`maximalFootprint`) or landing cells;
- the footprint keeps at least 6 Chebyshev cells from the final spawn and the
  final goal (the vaults keep 16);
- the footprint grown by one cell (clamped to the grid) holds no material of
  `CaveWorldGenerator.dangerous` (lava, acid, gunpowder, magicLiquid, fire). In the
  second search such cells outside the shaft, tunnel, vault, spawn-template and
  landing cells count as rock, and the pass turns them into rock.

Worlds under 24 cells in either dimension place nothing.

**Sealed rooms.** The ring and every `solid` interior cell are rock, and the room is
reachable only by digging. The solid interior parts stay inert, and the interior
materials stay put. The one-cell hazard margin keeps contact hazards off the ring,
but flowing acid eats through any fixed margin. `AcidContainment` therefore runs on
the finished grid, after the boss arena, and turns the acid bodies it finds able to
reach a structure cell into rock. It makes a breach rare, not impossible: a connected
body can still get in when one of its cells opens column-gated rock and another flows
in from the side, which is accepted. Its bound follows from the acid rule: a cell of acid is
used up by each cell it dissolves, so a body of N cells opens at most N cells of
rock, and acid moves down and sideways, never up. Bodies whose reaches overlap count
as one, and so do bodies of which one can flow into rock the other opens: acid
dissolves column-gated rock only from every fourth column, but runs through the hole
from any. A world without structures is untouched. The
[liquid basins](#open-liquid-basins) keep away from the same reach.
`CaveStructureTemplateTests` checks on the daily seeds, at every roster level, that no
structure cell changes, and `AcidContainmentTests` checks the bound on small grids.

### Digest version

`SimulationSnapshot.digestVersion` is 24; what each version covers is documented in
[snapshots and digest](snapshots-digest.md). `SaveCodec` accepts only a save or replay
whose stored digest version equals the current one and rejects any other, older or
newer, with `SaveError.unsupportedDigestVersion`. Same seed + size + config →
identical digest; changing config → different digest (intentional).

No host features are claimed.

## Cave Session

`CaveRun` is a self-contained, deterministic session type that reuses the cave
spawn template and `FixtureCharacter` physics. It owns the cave world,
simulation, character, and a minimal outcome state machine.

### Public API

```swift
public struct CaveWorldSize: Sendable, Hashable {
    public let width: Int
    public let height: Int
    public init(width: Int, height: Int)
}

public struct CaveRun {
    // Core identity
    public var seed: UInt64
    public let size: CaveWorldSize
    public var world: CaveWorld

    // Session state (persisted in save)
    public internal(set) var character: FixtureCharacter
    public private(set) var outcome: Outcome
    public private(set) var simulation: Simulation

    // Level state
    public private(set) var level: Int = 1
    public let modifiers: RunModifiers
    public private(set) var biomeName: String = "surface"
    public static let completionBandFraction: Int = 16
    internal var exitBandY: Int { world.extents.minY + size.height / Self.completionBandFraction }
    public var cellsToExitBand: Int { character.position.y - exitBandY }
    internal var levelComplete: Bool = false
    public var isLevelComplete: Bool { levelComplete }
    public var exitBoundaryRow: Int? { get }              // exitBandY, or nil (see "Exit boundary marker")
    internal private(set) var fallLimit: Int
    public var schedule: SimulationSchedule { simulation.schedule }

    // Run-scoped state (carried to the next level, see "CaveRun integration")
    public static let baseMaxHealth = 100
    public static let maxHealthPerkBonus = 30
    public static let maxHealthCeiling = baseMaxHealth + maxHealthPerkBonus
    public internal(set) var healthThousandths: Int       // thousandths of a hit point
    public var health: Int { get }                        // whole hit points, rounded up
    public let maxHealth: Int
    public private(set) var runGold: Int = 0
    public internal(set) var runKills: Int = 0
    // Play-time origin in the current level's tick frame. Every new level and the
    // sanctuary restart the tick, so it is rebased and may lie "before" tick 0:
    // compare with wrapping arithmetic only.
    public private(set) var runStartTick: UInt64 = 0
    public static func playTimeTicks(tick: UInt64, runStartTick: UInt64) -> UInt64  // tick &- runStartTick
    public var playTimeTicks: UInt64 { get }             // at the current tick, across all levels
    public private(set) var causeOfDeath: DamageCause? = nil
    public private(set) var lastDamageCause: DamageCause? = nil
    public var flask: Flask = Flask()
    public private(set) var materialPalette: [Material: Int] = [:]  // collected cells per material
    public static let paletteMaxDistinctMaterials = 8
    public static let paletteMaxCellsPerMaterial = 99
    public func paletteCount(for material: Material) -> Int   // 0 when not held
    public var paletteMaterials: [Material] { get }          // ascending rawValue
    public private(set) var pickups: [PickupEntity]      // loot in the world, id order
    public static let maxLivePickups = 24
    public private(set) var carriedParts: [WandPart]     // collected wand parts, collection order
    public static let maxCarriedParts = 24

    // Sanctuary state
    public var sanctuaryState: SanctuaryState = .notInSanctuary

    // Per-level state (cleared on sanctuary entry)
    public internal(set) var creatures: [Creature] = []
    internal var biomeHazards: [BiomeHazard] = []

    // Initialization
    public init(seed: UInt64, width: Int = 1024, height: Int = 512, level: Int = 1,
                biomeConfig: CaveBiomeConfig? = nil, modifiers: RunModifiers = .none,
                progressCallback: (@Sendable (SimulationProgress) -> Void)? = nil,
                schedule: SimulationSchedule = .singleWorker) throws

    // Authored run (sandbox)
    public static func authored(seed: UInt64, width: Int, height: Int,
                                cells: [CellPosition: Material],
                                playerPosition: CellPosition) throws -> CaveRun

    public enum Outcome: Equatable, Sendable {
        case playing
        case died
    }

    /// Host-callable: latches completion when playing and not in sanctuary.
    /// Returns true if the request was accepted (levelComplete becomes true).
    @discardableResult
    public mutating func requestLevelComplete() -> Bool

    /// Requires levelComplete; returns nil otherwise or when already in sanctuary.
    /// - `.noSanctuary` modifier: builds the next level's run directly.
    /// - Otherwise: turns this run into the sanctuary (level unchanged,
    ///   biome "sanctuary") and returns a copy of it.
    public mutating func nextLevel(unlockedSpellIds: [String]) -> CaveRun?

    /// Builds the next level's run (sanctuary level, new biome) with the carried
    /// run state. Returns nil when not in sanctuary or generation fails.
    /// Purchases happen before, through `purchaseSanctuaryOffer(_:)`.
    public mutating func exitSanctuary() -> CaveRun?

    /// Core-owned shop purchase while in sanctuary.
    public mutating func purchaseSanctuaryOffer(_ id: String) -> SanctuaryPurchaseResult

    /// Takes the visit's free perk (one offer, once) and applies it through `selectPerk`.
    @discardableResult
    public mutating func takeSanctuaryPerk(_ perk: PerkType) -> SanctuaryPerkTakeResult

    /// Rerolls the visit's unsold shop offers once for `SanctuaryVisit.rerollPrice` gold.
    @discardableResult
    public mutating func rerollSanctuaryShop(unlockedSpellIds: [String]) -> SanctuaryRerollResult

    /// Assembles carried parts into `wands[0]` while in sanctuary; anything but
    /// `.assembled` leaves the run unchanged.
    public mutating func assembleWand(coreId: String, gripId: String,
                                      emitterId: String) -> WandAssemblyResult

    /// Adds gold, saturating at `Int.max`; `amount` must be positive. Headless
    /// tooling only: no player path grants gold.
    public mutating func grantGold(_ amount: Int)

    // Gameplay advance
    /// Advances one tick. See "Tick order and outcome checks" for step-by-step order.
    /// The creature pass gives the player bite, then explosion, then
    /// creature-shot damage (see "Health and damage").
    /// Latch guard: if levelComplete is true, returns immediately (no damage, no death).
    public mutating func advance(input: CharacterInput, activeChunks: ChunkRegion? = nil) throws

    /// Equivalent to advance(input: CharacterInput(horizontal:jump:heldJump:), activeChunks:).
    public mutating func advance(horizontal: Int, jump: Bool, heldJump: Bool = false,
                                 activeChunks: ChunkRegion? = nil) throws

    /// Paints a material at the next simulation tick.
    /// Disabled after terminal outcome; cannot paint blocking material into character body.
    public mutating func paint(_ material: Material, at position: CellPosition) throws

    /// Spends one palette cell of `material` to paint it on the next tick.
    /// See "Paint rules".
    @discardableResult
    public mutating func paintFromPalette(material: Material, at position: CellPosition) -> Bool

    /// Removes the cell at `position` on the next tick. See "Paint rules".
    @discardableResult
    public mutating func dig(at position: CellPosition) -> Bool

    /// Kicks the rigid bodies in front of the character on the next tick. See "Kick".
    @discardableResult
    public mutating func kick(facing: Int) -> Bool

    /// Impulse magnitude of a kick along its facing axis, Q8 (512 = 2 cells/tick).
    public static let kickImpulseMagnitude: Int32 = 512
    /// Ticks after an accepted kick before the next one is accepted.
    public static let kickCooldownTicks: UInt64 = 15

    /// Brush strokes and painted blasts for the next tick. See "Paint rules".
    public mutating func enqueuePaintStroke(from: CellPosition, to: CellPosition, radius: Int,
                                            material: Material, clip: ChunkRegion? = nil) throws
    @discardableResult
    public mutating func enqueuePaintedBlast(center: CellPosition, radius: Int) throws -> Bool
}
```

### Character input

```swift
public struct CharacterInput: Equatable, Sendable {
    public let horizontal: Int
    public let jump: Bool
    public let heldJump: Bool
    public init(horizontal: Int = 0, jump: Bool = false, heldJump: Bool = false)
}
```

`CharacterInput` is the character's movement input for one tick, the values
`FixtureCharacter.advance` reads. The initializer clamps `horizontal` to
-1...1 (-1 left, 0 none, 1 right); the properties are immutable, so no
assignment bypasses the clamp. `jump` is a one-tick press (buffered, see
[character](character.md)); `heldJump` is the
held state that drives levitation. The core defines the type because host
input types (`InputSnapshot` in `InputAdapters`) depend on `SimulationCore`;
`InputSnapshot.characterInput` bridges to it (see
[Host and input](host-and-input.md)).

### World and spawn

- `CaveRun.init` creates a `CaveWorldGenerator(seed: width: height:)` for the
  given dimensions, generates the world with `stampSpawnTemplate: true`, and
  enqueues all cells at tick 1 in y-then-x order, then calls
  `simulation.advance()` once.
- `CaveRun.init(..., schedule:)` builds its simulation with that
  [material pass schedule](core-grid-commands.md#material-pass-schedule)
  (default `.singleWorker`) before the world-stamping tick, and `schedule` reports it.
  `nextLevel`, the sanctuary and `exitSanctuary` carry it into the runs they
  build; a host restarting a run passes the old run's `schedule` to the new
  one, and `restore(from:schedule:)` takes it because saves do not store it.
  The app host builds every run with `.phased(workers: N)` where N = 2 on machines with 2+ active cores, otherwise 1.
- The `CaveWorld` contains the stamped pad, room, shaft, and termination
  (open cave or cap). The `spawn` position is the lower-left of the character
  body on the pad floor. The `goal` field is an empty cell outside the maximal
  footprint (used by generator connectivity fallback, not the depth goal).
- `termination.descent` (cells from body bottom to shaft end) is computed from
  the pre-pass grid by `CaveSpawnTemplate.termination` and stored.
- `fallLimit = world.extents.minY - 4` (four-cell safety margin below the
  world's lowest non-empty cell).
- On a level that needs a boss arena the generator also stamps one
  (`CaveWorld.arena`), `CaveRun.boss` starts dormant, and no creature of the
  level's roster is placed inside the arena's outer rect. `init` throws
  `SimulationError.bossArenaPlacementFailed` when the world has no place for it
  (see [Boss arena and encounter](#boss-arena-and-encounter)).

### Starting run cache

`StartingRunCache(capacity: 10)` returns the run `CaveRun.init` creates and
keeps the most recently used ones, so a repeated request copies a stored run
instead of generating it. `run(seed:width:height:level:biomeConfig:modifiers:schedule:skipCache:progressCallback:)`
has the defaults of `CaveRun.init`. It is safe to call from several threads.

- **What is stored.** The finished new `CaveRun`, at tick 1 (after the
  world-stamping tick), not the `CaveWorld`: generation is only about half the
  cost of a new run. `nextLevel`, `exitSanctuary` and `restore` do not use it.
- **Key.** Every input that affects the run: seed, width, height, level,
  resolved biome config, modifiers and schedule (worker count). A nil config and
  the level's roster config passed explicitly share an entry. A new parameter of
  `CaveRun.init` that affects the run goes into `StartingRunCache.Inputs` too.
- **Use order.** A hit and a store both count as a use. Storing one more than
  `capacity` drops the least recently used run. A thrown error is not stored.
- **Detachment.** `Simulation` copies share chunk storage and a snapshot cache
  that reads write to. A run is therefore stored and served as a detached copy
  (`Simulation.detachStorage()`), made under the lock: its own chunks, an empty
  snapshot cache, no phased scratch, and cell buffers shared only until a
  write. No returned run can change the stored one or another returned one. A
  detached copy adds nothing to `storageCopyCount`, and its `phasedDiagnostics`
  are empty until its first tick.
- **Generating.** A miss generates outside the lock. Two callers missing the
  same inputs at once both generate, and the first stored run stays.
- **Progress.** An entry keeps the events its generation sent; a hit sends them
  again, in order.
- **Skipping.** `skipCache: true` generates and neither reads nor changes the
  cache. A caller that builds the same inputs twice to compare the results must
  pass it or use no cache: otherwise it compares a run with a copy of itself,
  which also shares the original's Dictionary iteration order.
- **Injected arena failures.** `forcesArenaPlacementFailure` is an argument of
  `CaveRun`'s internal initializer only, so no request with it reaches the cache.
- **Who uses it.** It is opt-in and meant for the hosted tests. The game does
  not use it: every run a player starts is generated.

### Boss arena and encounter

Level `CaveRun.bossLevel` (8) holds one boss, the Facet Regent, unless the run
has the `.pacifist` modifier or the world is smaller than 1024 x 512. Any other
level or run has `boss == nil`, no arena and an open exit.

**Arena** (`BossArena`: `originX`, `originY`, `mirrored`). The origin is the
bottom-left world cell of a 104 x 56 outer rect, and all geometry derives from
it. In template cells (`u` right, `v` up, mirroring flips `u`):

| Part | Cells |
|---|---|
| Wall ring | 3 thick, `.sanctuaryWall` |
| Door, the only opening | `u 0..<3, v 9..<28` |
| Main floor | feet row `v = 9` for `u < 83` |
| Step | feet row `v = 6` for `u 83..<89` |
| Exit well | feet row `v = 3` for `u 89..<101` |
| Boss home | 17 x 13 body, bottom-left `(43, 25)`, right above the head of a character on the main floor |
| Add spots | `u` = 20, 76, 36, 60 at `v = 9` |
| Reward | `(52, 9)` |

`originY = exitBandY - 3`, so the well floor is on the exit band and the player
leaves by stepping into the well once the boss is defeated.

**Placement.** `CaveWorldGenerator(includesBossArena: true)` stamps the arena
into the finished cave. Candidate columns are 64 hashed ones, then a scan of
every column with both mirrors. A candidate keeps clear of vaults, structure
rooms, the spawn pad's room, the spawn shaft and its walls, the landing cells,
the carved shaft exit and the goal. When no place is left, the shaft exit alone
is given up, and the last exit pass carves around the placed arena. When the
body cannot reach the door from the spawn, or the goal is no longer
connected to the spawn, the placer carves a connector that avoids protected cells
and the neighbours of dangerous materials. When those seal the spawn off from
every candidate, those over the shaft exit included, the ones around the space the
body can reach become rock first, so that a level does not fail to start over a
pool beside the landing. The world's bottom border row becomes
`.sanctuaryWall`, so the floor of the exit band cannot be dug out. Extents and
spawn are those of the same level without an arena, and with the flag off the
output does not depend on the feature.

**Encounter** (`BossEncounter`, no RNG). The boss has 240 health and is
`dormant` until a whole character body is inside the arena. On that tick it is
`engaged`, creatures touching the door are removed, and the door is walled with
`.sanctuaryWall` for good. It has no contact damage, takes no status effects and
ignores terrain. Phase 1 lasts above two thirds of its health, phase 2 above one
third, then phase 3.

| Phase | Attack pattern | Recovery between attacks |
|---|---|---|
| 1 | shard burst | 60 ticks |
| 2 | prism beam, shard burst, summon | 45 ticks |
| 3 | floor eruption, prism beam, summon, shard burst | 30 ticks |

| Attack | Windup / strike (ticks) | Player damage | Danger area, clipped to the interior |
|---|---|---|---|
| shard burst | 36 / 6 | 12 | 17 x 17 centred on the target |
| prism beam | 48 / 8 | 16 | full width, 7 rows from the target's feet row |
| floor eruption | 60 / 10 | 20 | 12-wide, 20-high columns every 24, one centred on the target |
| summon | 40 / 0 | none | the add spots |

The target is the player's body position when the windup starts. Damage lands
once, on the first strike tick, if a danger rect touches the body, with the
`.creatureProjectile` cause. The fight opens with 60 ticks of recovery, and a
phase change cancels the current attack, restarts the pattern and recovers for
60 ticks. While recovering the boss drifts one cell every 2 ticks toward the
player's column at a fixed height.

A projectile path crossing the boss body hits once per projectile, for 8 plus
the damage bonus, doubled for the player's shots under glass cannon; creature
shots are ignored. A blast that reaches the body deals its `power`. Nothing
hurts a dormant or defeated boss.

**Adds** are bounders: at most 2 per summon and 3 alive, placed on the first add
spots free of blocking cells, on top of the level's creature cap. They die like
any creature but give no loot and no `runKills` credit. The boss's defeat
removes the living ones without remains.

**Defeat and reward.** The reward is 150 gold and a tier 2 core wand part
(`facet-core`), dropped at the reward cell. These pickups do not age and are not
evicted by the live-pickup cap. When the player already stands on the exit band
on the killing tick, the level completes on that tick, so what the player can
carry is collected directly and only the rest drops.

`exitIsOpen` is true with no boss or a defeated one. While it is false,
`exitBoundaryRow` is nil, the band rule does not complete the level and
`requestLevelComplete()` returns false. A player death ends the run and with it
the encounter; entering the sanctuary sets `boss = nil`.
`placeCharacterInBossArena()` puts the character on the main floor inside the
door and serves headless tooling only.

### Authored runs

```swift
public static func authored(seed: UInt64, width: Int, height: Int,
                            cells: [CellPosition: Material],
                            playerPosition: CellPosition) throws -> CaveRun
```

Builds a run on a hand-authored world instead of a generated one; sandbox
showcase scenarios (`SandboxRunner`) use it.

- The world spans x `0..<width`, y `0..<height`; `world.extents` is exactly
  that rectangle. Non-`.empty` entries of `cells` are enqueued at tick 1 in
  y-then-x order and `simulation.advance()` runs once, as on the generated path,
  so `currentTick == runStartTick == 1` (tick 1 also runs material physics).
- No creatures, biome hazards, vaults, or spawn template; one empty `Wand()`;
  `world.spawn == playerPosition`; `world.goal` is `(-1, -1)`, outside the
  world. **The exit-band completion rule still applies**: `exitBandY = extents.minY + height / 16`,
  so a character whose bottom row (`character.position.y`) is at or below
  `exitBandY` will complete the level (y grows upward; the band is at the bottom). `fallLimit` is `-4`.
  `exitBoundaryRow` publishes that row (4 in a 72-row world) until completion latches.
- Fail-closed: width or height outside 8...1024 throws
  `SimulationError.worldGenerationFailed` (never clamped); a non-empty cell
  outside the world, or a player body (7 × 16 from `playerPosition`) that does
  not fit inside it, throws `SimulationError.positionOutOfBounds`.
- `attachBoss(arena:)` adds a dormant boss to an authored run whose `cells`
  already hold the arena, and throws `SimulationError.bossArenaPlacementFailed`
  unless `canAttachBoss(arena:width:height:)` accepts it: wholly inside the
  world, with the exit well's feet row on the exit band.
- Not resumable: `makeSaveState` encodes an authored run, but
  `restore(from:)` regenerates the world from the seed and size and rejects
  it with `SaveError.worldMetadataMismatch`.
- Existing digests are unaffected: the function adds no simulation rule and
  `SimulationSnapshot.digestVersion` is unchanged.

### Tick order and outcome checks

Each `advance(input:activeChunks:)` call (and its
`advance(horizontal:jump:heldJump:activeChunks:)` forwarder) returns at once
when `outcome != .playing` and otherwise executes in this exact order (steps 4
and 5 run only when `sanctuaryState == .notInSanctuary`; in the sanctuary the
tick ends after step 7):

1. **Latch guard**: if `levelComplete == true` (band rule latched), return
   immediately — no gold, no simulation, no damage, no death — until
   `nextLevel` or `exitSanctuary` is called.
2. **Gold collection**: gold touched by the character body on the current
   snapshot is collected before material physics can move it.
3. **Material tick**: `simulation.advance(activeChunks:)` processes one full
   deterministic physics tick on the active region (default: all chunks). It
   applies the body splash queued by the previous tick before its material pass.
4. **Biome hazard advance**: biome hazards (e.g., falling ice) advance on the
   post-material snapshot; hazards that landed are removed.
5. **Biome hazard damage**: every hazard that hit the body this tick damages
   the player, summed into one `.fallingIce` loss; death returns here.
6. **Character advance**: `character.advance(snapshot: horizontal: jump: heldJump:)`
   with the `input` fields on
   the completed snapshot, then the character contact impulse is enqueued for
   rigid bodies. `FixtureCharacter.advance` emits one landing event
   per landing: `landedThisTick` is true on the tick whose stored `grounded`
   was false at the start and true at the end (vertical collision, a sideways
   move onto a surface, or material under the character), with
   `lastLandingFallDistance` measured from `fallStartY`. The origin follows
   the character on every airborne tick with
   `verticalVelocity >= -FixtureCharacter.safeLandingSpeed` (4 quarter-cells
   per tick), so the distance accumulates only while the fall is too fast to
   land, and braking to that speed (for example by levitating) resets it.
   It is also set at takeoff for walking off a ledge. While
   `playerMovementBlocked` (a frozen or stunned status present when the call
   begins), `horizontal`, `jump` and `heldJump` are passed as `0`/`false`.
   Gravity, the liquid current push (see [character](character.md)), landing,
   the landing event and the contact impulse still run. The material the move
   throws up ([body splash](character.md#body-splash)) is worked out here, on the
   snapshot the move read, and queued in step 7 or 12b.
   A `kick(facing:)` call, like `dig(at:)` and the paint calls, is made by the
   host between ticks, not by `advance`; it queues its impulses for the next
   tick, beside the contact impulse (see "Kick").
7. **Sanctuary early return**: in the sanctuary the body splash is queued and the
   tick ends; the creature
   pass, pickups, material damage, player statuses, fall damage, fall limit and
   completion steps below do not run.

    7b. **Boss encounter** (`advanceBoss()`, only with a boss): the encounter
    reads this tick's projectile paths and blasts before the creature pass
    consumes them, and the body position after the character's move, so the door
    closes behind a body that is wholly inside. It engages, takes hits, moves
    and attacks, then the run seals the door, drops the reward, spawns adds and
    applies attack damage (see
    [Boss arena and encounter](#boss-arena-and-encounter)). Death returns here.

8. **Creature pass** (`advanceCreatures()`): path search (see
   [Chase pathing in a Cave Run](#chase-pathing-in-a-cave-run)), spawns, AI,
   movement, hazards, and projectile, explosion and bite damage. The creature step itself is
   `CreatureTick.advance`, which reads cells through `CaveCreatureCells`;
   `CaveRun` adds loot, kills and the player's damage. It runs with no creatures too,
   because a blast or a shot can outlive every creature. Deaths of this tick
   leave their remains and loot after the projectile and explosion spawns (see
   [Creature death outputs](#creature-death-outputs)). The player's damage
   follows: bites, then explosions, then creature shots (see
   [Health and damage](#health-and-damage)); a blast that reached the body
   then also stuns it, if the run survived the tick's damage. Death returns
   here.
9. **Pickups** (`advancePickups()`): pickups fall, are collected, and age.
10. **Material contact**: lava, acid and fire cells in the body damage the
    player, in that order; the fire-immunity perk blocks all three. Death
    returns here. A player who survives the damage is then burning (fire or
    lava) or poisoned (acid) when the same cells touch the body. Next, a
    `.water` cell in the 7x16 body (cells outside `Simulation.coordinateBounds`
    are skipped) removes burning and applies wet through
    `StatusSlots.applyWaterContact()`, the same step creatures use. Then a wet
    player with ice in the row under the body is frozen. Water and ice apply
    whatever the fire-immunity perk (see
    [Health and damage](#health-and-damage)).

    10b. **Player statuses** (`advancePlayerStatuses()`): every status duration
    counts down by one tick, then burning and poisoned damage the player (see
    [Health and damage](#health-and-damage)); the fire-immunity perk blocks the
    burning loss, not its countdown. Death returns here.

11. **Fall damage**: if `character.landedThisTick`, apply
    `CaveRun.fallDamage(fallDistanceCells: character.lastLandingFallDistance)`
    hit points:
    `max(0, distance - safeFallCells) / fallCellsPerHitPoint +
    max(0, distance - veryHighFallCells) * veryHighFallHitPointsPerCell` with
    `safeFallCells = 24` (a flat jump rises 19.5 cells),
    `fallCellsPerHitPoint = 5`, `veryHighFallCells = 200` and
    `veryHighFallHitPointsPerCell = 1`. Ordinary falls cost little; the steeper
    part makes a very high fall lethal within a 512-cell level (254 cells of
    accumulated distance kill from 100 HP). Death returns here.
12. **Fall-limit check**: `character.position.y <= fallLimit` → outcome = `.died`.
    `fallLimit = world.extents.minY - 4` (four-cell safety margin below the
    world's lowest non-empty cell).

    12b. **Body splash**: the throws of step 6 are queued for the next material
    tick. A player who died in this tick has returned before and throws nothing.
    Entering the sanctuary or the next level builds a new `Simulation`, so a
    throw queued on the tick before is dropped with the old world.

13. **Level completion (band rule)**: if `outcome == .playing &&
    sanctuaryState == .notInSanctuary && exitIsOpen`, then `character.position.y <= exitBandY`
    → `levelComplete = true`. The exit band is at `exitBandY = extents.minY +
    size.height / completionBandFraction` (default fraction = 16). Death on the
    same tick takes precedence: death from damage in steps 5, 7b, 8, 10, 10b and 11
    returns early, and the fall-limit step (12) sets `.died` and returns before
    this step.

Once `outcome != .playing`, further `advance` calls are no-ops (input frozen,
paint disabled by host); pickups stop moving and ageing. Insufficient descent (grounded mid-shaft) is detected
by the test harness as `insufficientDescent`, not as a `CaveRun.Outcome`.

### Exit boundary marker

`exitBoundaryRow` publishes `exitBandY` for hosts that mark the level exit.
It is nil in a sanctuary (no exit band), while a boss keeps the exit shut and
once completion has latched; a dead run still publishes it. The simulation never reads it back.
`RenderFrameBuilder.make(..., exitBoundaryRow:)` copies it into
`RenderFrame.exitBoundaryRow`, and `ExitBandMarker` draws that row as a
dotted line one cell high across the visible columns: dash cells take the
fixed bright `ExitBandMarker.color`, gap cells keep the scene underneath.
The dash phase is keyed to world x (`isDash(worldX:tick:)`: `dashLength` 2
of every `period` 4 cells), so the line scrolls with the camera, and it
steps one cell every `stepTicks` = 8 simulation ticks, so it animates only
with the tick. It is drawn after lighting and under the UI, adds no light
source, and projects its row with the same camera as the chunk raster
(`screenRow(boundaryRow:cameraY:rows:)`). `RenderGraph.composite` draws it
with its camera and `frame.tick`; `ScenarioRender.frameCells` draws it over
a Cave Run's lit cells in showcase videos, with the viewport's camera and the
snapshot tick.

### Creature death outputs

Every creature that dies in the creature pass is processed exactly once, in
ascending creature id: `CreatureTick.advance` lays its remains, then
`CaveRun.spawnDeathLoot` its loot. Each death leaves remains cells
and spawns loot pickups, except that boss adds and creatures dead of age
([summons](creatures.md)) give no `runKills` credit and no loot.

**Remains.** `CreatureRemains.layout(species:origin:isPlaceable:)` lists the
species' `deathFluid` × `bloodCellCount`, then `.corpse` × `corpseCellCount`,
then `.bone` × `boneGibCount`, truncated to `CreatureRemains.maxCellsPerDeath`
= 24. It scans `rows = height + ceil(count / w)` rows of `w = max(1, width)`
cells from the creature's `position` (y ascending, then x) and gives the next
material to each placeable cell: inside `world.extents`, empty or
pass-through, outside the character's body, not inside an alive creature, and
not already claimed by an earlier death of the same tick. Fewer placeable
cells give fewer remains, never more. The remains are queued as ordinary
`SimulationCommand`s for the next tick, so they share the per-tick command
cap (`Simulation.maxSpellCommandsPerTick` = 148) with spell paint and worm
excavation; the remains then settle and burn as materials (see
[Remains materials](materials-reactions.md#remains-materials-18-20)).

**Loot.** `LootTable.drops(for:carriedFlask:seed:)` returns, in order, the
creature's carried flask if any, the species' guaranteed gold
(`.gold(amount: goldDropCount)`) if `goldDropCount > 0`, then `rolls` weighted
picks from `lootTable`, stopping at `LootTable.maxDropsPerDeath` = 4; once a
flask is listed, flask entries leave the candidates, so one death drops at
most one flask. The picks use a local `SplitMix64` seeded by
`LootTable.seed(runSeed:creatureId:deathTick:)` and never draw from the
simulation's random stream. `LootTable.standard` (most species) rolls once:
nothing (weight 6), 3 gold (3) or a 6-cell water flask (1); the emberwing's
table drops an oil flask instead; worms and splitter species use
`LootTable.none`. The healmender carries an 8-cell water flask
(`CreatureSpecies.carriedFlask`); the death clears `Creature.carriedFlask`.

**Wand parts.** `LootTable.deathDrops(for:partLoot:carriedFlask:seed:level:creatureId:)`
is what a death spawns: the `drops` list above, unchanged, followed by
`.wandPart(WandPart)` entries up to `maxDropsPerDeath` = 4 in total, so gold and
flask keep their positions and a full list leaves less room for parts.
`WandPartDropTable.loot(for: Creature.Kind)` is an exhaustive switch over the
kinds. Crawler and basher roll core, grip and emitter independently (10% and
20% each; tiers 0, 1, 2 weighted 70, 25, 5). Spitling, burstback and turretmoth
carry a loadout of one core, grip and emitter and drop one to three of those,
none twice (spitling all tier 0, burstback a tier-1 grip, turretmoth a tier-1
core and emitter). Every other kind drops no part, the hexmage included:
casting from a wand does not make it a part source. `WandPartLoot.parts` rolls at
most `maxPartsPerDeath` = 3 from a `SplitMix64` seeded by the same loot seed
xor `WandPartLoot.streamSalt`, so parts neither shift the `LootTable` picks nor
draw from the simulation's random stream, and a smaller limit cuts the tail of
the same roll. A dropped part's `partId` is `part-L<level>-C<creatureId>-<index>`,
unique within a run.

**Pickups.** Drop `k` spawns a `PickupEntity` at
`x = center.x + [0, 1, -1, 2][k]`, `y = position.y + height`, clamped to the
world extents. At most `CaveRun.maxLivePickups` = 24 are alive; spawning past
it evicts the oldest. `advancePickups()` (tick step 9) processes pickups in id
order: a pickup falls one cell when the cell below is inside the world and
does not block the character; it is collected when within Chebyshev
`goldCollectRadius` (1, widened by the gold magnet perk) of the character's
body rect, gold adding to `runGold`, a flask filling the player's flask
through `Flask.collect` (overflow is lost) and a wand part appending to
`carriedParts`; a part met while `carriedParts` holds `maxCarriedParts` = 24
stays in the world. A pickup that is not collected ages and is removed after
`PickupEntity.lifetimeTicks` = 1800 ticks. Pickups and `carriedParts` are not
part of the simulation snapshot, its digest or `sessionDigest`; run saves carry
both. `carriedParts` is carried across levels and starts empty in a new run.
`enterSanctuary` clears the pickups.
Presentation copies them into `RenderFrame.pickups`
(`[RenderPickup]`, ascending id: `id`, `kind` gold, a flask tinted by its
liquid or a violet wand part, `position`, and a small opaque cell `glyph`);
renderers draw them after the creatures and never write back.

Tests spawn a pickup through the same path with the internal
`testAppendPickup(_:at:remainingTicks:)` seam.

### Creature relations and pack alerts

`CreatureRelations.shipped` answers `relation(kindA, kindB)` (`.hostile`,
`.neutral` or `.allied`, the same in both directions) and
`playerRelation(kind)` from the species data: `faction` (`cavern` or `brood`)
and `neutralToPlayer`. Equal factions are allied, `cavern` against `brood` is
hostile and a species without a faction is hostile to every other kind and
allied to its own. The `skitter` is the only species neutral to the player;
it turns hostile (`Creature.provoked`) once the player hurts it. Rosters mix
the factions on levels 3, 6 and 7, where `splitwing` or `broodmaw` share the
cave with `cavern` species; their fights with each other and with everything
else are intended.
A pure function of species data, it holds no state and uses no RNG.

**Tick order inside `CreatureTick.advance`.** Each creature aims at the
player or at one creature hostile to it:

1. Target selection for every living creature, from the positions at the end
   of the previous tick. A living lock that is still hostile and within the
   holder's lose-interest radius (Chebyshev between centers) wins; otherwise
   the nearest candidate within the detection radius wins (the player if it is
   a candidate, and every living creature hostile to the holder), with a tie
   going to the player, then the lower id; a creature winner becomes the lock.
   Only melee biters aim at creatures; the rest aim at the player or at
   nothing. Every distance check against a creature candidate adds one to
   `Outcome.targetCandidateEvaluations`, at most the melee count times the
   live count minus one per tick.
2. Movement, hazards, projectile and blast damage, charge dashes and ally
   healing, in ascending id order; a bite on a creature is collected, not
   applied. A creature that reaches its lifetime
   ([summons](creatures.md)) dies before it moves or attacks.
3. Bites on creatures, once every creature has moved, ordered by victim id,
   then attacker id, through `Creature.applyDamage` (the player's damage
   path); a victim that dies is processed as any death.
4. Summons, in ascending summoner id order: each summoner due this tick that is
   still alive after the bites calls its minion, under the living creature cap
   ([summons](creatures.md)). The minion neither acts nor is bitten this tick.
5. Excavation caps, creature shots and queued blasts. Unless
   `CaveRun.creatureFriendlyFire` is on (default off, not saved), a shot or
   blast hurts only creatures hostile to its shooter.
6. Remains of the dead.
7. Provocation: a neutral creature the player hurt this tick is `provoked`.
8. Pack alerts (`alertPackMates`): a creature with a `packId` that a hostile
   source hurt this tick alerts every living mate of its pack, other than
   itself, within `Creature.packAlertRadius` = 32 (Chebyshev, center to
   center). The attacker is the player if a player projectile or blast hurt
   the victim, otherwise the lowest-id creature that bit it, shot it or
   blasted it and is still alive when the alerts run (a creature that died
   the same tick is passed over for a higher-id living attacker); no living
   attacker means no alert. A creature attacker becomes the `lockedTargetId`
   of each mate hostile to it that is a melee biter (`attackMode == .melee`
   and `biteHitPoints > 0`; no other mate reads a lock, so none is set); a
   player attacker provokes each mate that is neutral to the player. An idle or wandering mate then chases. The alert
   lands at the end of the hit tick, so a mate acts on it from the next tick,
   and alerts are never relayed.
9. Stale locks: a lock on a dead or missing creature, or held by a dead one,
   is cleared.

`Creature.packId` is the id of the creature that leads the pack, set by the
spawn plan's `packLeader` or by authoring (`SandboxCreature(pack:)` takes a
label; the first creature added with that label leads). It is not in the
digest.

**Digest.** `CreatureTick.appendCreatures` appends the relation words
after a creature's other fields only when `provoked || lockedTargetId != nil`:
the tag `0x5245_4C54` ("RELT"), `provoked ? 1 : 0` and `lockedTargetId ?? 0`.
A creature with neither adds nothing, so a population without relation state
digests as before. `packId` is not hashed. Saves carry `packId`, `provoked`
and `lockedTargetId` in the creature relations block
([save format](save-format.md#creature-relations-block)).

### Health and damage

- Health is stored as `healthThousandths`, in thousandths of a hit point, so
  damage below 1 HP accumulates exactly. `health` is
  `(healthThousandths + 999) / 1000`, so a living player never shows 0, and the
  run ends exactly when `healthThousandths` reaches 0.
- A run starts with `maxHealth` (`CaveRun.baseMaxHealth` = 100 HP; 1 HP in
  hardcore). The full maximum is `effectiveMaxHealth` =
  `maxHealth + perkMaxHealthBonus`, where the bonus is the max-health perk's
  grant (`maxHealthPerkBonus` = 30 HP) minus the blood-money penalty (30 HP);
  holding both cancels out. Selecting max health heals 30 HP once, keeping the
  fraction, capped at the effective maximum. The sanctuary heals to
  `effectiveMaxHealth`.
- There is no protection window: every source applies on each tick it is
  present, and the losses of one tick add up. Every loss goes through
  `damagePlayer(thousandths:cause:)`, which does nothing for a zero amount or
  after the run has ended, clamps at 0, records `lastDamageCause`, and on 0
  sets `causeOfDeath` and `.died`. The first cause of death is final.

| Source | Loss | Cause |
|---|---|---|
| Falling ice | 10 HP per damage unit of each hazard that hits | `.fallingIce` |
| Creature bite | species `biteHitPoints`, doubled while berserk | `.contact` |
| Explosion | `min(45, 6 * radius)` HP per blast that reaches the body | `.explosion` |
| Creature shot | species `shotHitPoints`, once per projectile | `.creatureProjectile` |
| Lava | 0.142 HP per lava cell per tick | `.lava` |
| Acid | 0.236 HP per acid cell per tick | `.acid` |
| Fire | 0.033 HP per tick, however many cells | `.fire` |
| Burning status | potency HP per second | `.fire` |
| Poisoned status | potency HP per second | `.poison` |
| Fall | `fallDamage` hit points (tick step 11) | `.fallDamage` |

- **Bites.** `biteHitPoints`, `bitePauseTicks` and `shotHitPoints` are per
  species (`CreatureSpecies`; `CreatureSpeciesTests.testDamageTableMatchesGoal`
  pins them). A living creature that touches the body (any segment counts), is
  not blocked from attacking, and has `bitePauseRemaining == 0` bites once and
  starts its pause. The pause runs down every tick, touching or not, so the
  next bite of a creature with pause 20 is 20 ticks later. A species with
  `biteHitPoints == 0` never bites, and a creature that dies in a tick does not
  bite in it. Each creature has its own pause.
- **Explosions.** Every event in `Simulation.explosionDamageEvents` reaches the
  player when some body cell is within the disk `dx*dx + dy*dy <= radius*radius`
  around the event center; all events of a tick add up, and the explosion
  immunity perk blocks them. The amount is flat inside the disk. A reaching
  blast also applies stunned for 60 ticks (potency 0, source `.explosion`),
  including a radius-0 blast that removes nothing, unless the tick's damage
  ended the run. A creature
  takes the `power` of each event, in list order, when its center is
  within Chebyshev 4 of the event center, or inside the blast disk of the
  event's radius; along an axis the reach is
  `explosionDamageReach(radius:)` = `max(radius, 4)`. The events of one tick
  add up, and a creature killed by an earlier event takes no later one.
- **Creature shots.** A creature-owned projectile whose path crosses the body
  cells of the tick's start hits once, however many ticks it spends passing
  through. The species is captured at spawn, so a shot counts after its shooter
  dies. The shot's `damageBonus` does not apply to the player, and a creature
  never takes damage from its own shot. Generated Cave Run rosters contain
  ranged creatures from level 3 (spitling from level 3, burstback from level 4,
  turretmoth from level 5), so these shots occur in generated runs there and
  wherever a ranged creature is placed explicitly.
- **Materials.** `hazardCellCounts` counts the lava, acid and fire cells in the
  7 x 16 body rectangle. Lava and acid hurt when lava, acid and fire cells
  together number at least `minDamagingCells` = 2; fire hurts from one cell.
  Lava, acid and fire are applied in that order, so the cause of death of the
  raw step is the one that crosses 0; a player who survives the raw hit and
  dies of the burning or poison it started is attributed `.fire` or `.poison`.
- **Falls.** The distance is the landing event's apex-to-landing distance.
- **Statuses.** `playerStatuses` is a `StatusSlots`, empty at the start of a
  run. `applyPlayerStatus(_:)` stores a `StatusEffect` and returns `true`; a
  second application keeps the longer duration, the higher potency and the
  first source. It returns `false` and changes nothing when the run has ended,
  the level is complete, the run is in the sanctuary, `remainingTicks` is
  outside `1...Int32.max` or `potency` is outside `0...Int32.max`. A status of N
  ticks is gone after exactly N advances. The player's potency is in HP per
  second: burning and poisoned cost `potency * 1000 / 60` thousandths per tick,
  truncated (`statusDamageThousandths(potency:)` over
  `statusTicksPerSecond = 60`). Frozen and stunned block through
  `StatusSlots.blocks(_:)`, the table creatures use.
  `CaveRun.playerMovementBlocked` / `playerAttackBlocked` report it. Frozen
  blocks movement, `throwFlask` and wand casts (the host through
  `HeldCastRule.shouldAttempt(castHeld:castPressed:isCasting:attackBlocked:)`,
  and `SandboxRunner`). Stunned blocks movement only. A status present when an
  advance begins blocks that advance. One applied during a tick blocks the next
  D-1 advances. One applied between ticks blocks the next D. Ticks apply
  statuses through `applyPlayerStatus(_:)`, except that water contact calls
  `applyWaterContact()` on the slots directly (it also removes burning). Water
  contact runs only in a playing tick outside the sanctuary, so none is applied
  once the run has ended, including in the tick whose damage ends it:

  | Contact | Status | Ticks | Potency | Source |
  |---|---|---|---|---|
  | fire cell in the body | burning | 180 | 5 | `.materialFire` |
  | lava cell, damaging (see Materials) | burning | 180 | 5 | `.materialLava` |
  | acid cell, damaging | poisoned | 240 | 3 | `.materialAcid` |
  | water cell in the body (removes burning) | wet | 120 | 0 | `.materialWater` |
  | wet, and ice in the row under the body | frozen | 120 | 0 | `.materialIce` |
  | blast reaching the body | stunned | 60 | 0 | `.explosion` |

  The material statuses are applied in step 10 in the order fire, lava, acid,
  water, then ice, and the fire-immunity perk blocks the first three but not
  wet, frozen or stunned. The row under the body is `y = position.y - 1` over
  the body's seven columns. Wet applied in a tick reads 119 after it, because
  the countdown follows. A creature's wet reads 120, because creatures count
  down first. A wet player touching fire starts burning and stays wet (the
  creature rule in `Creature.applyDamage`).
- **Damage type.** Every `DamageCause` has a `DamageType`
  (`DamageCause.damageType`, an exhaustive switch over every `DamageCause`).
  It names the hit and changes no amount; statuses come from the contacts above,
  not from this type:

  | `DamageCause` | `DamageType` |
  |---|---|
  | `fire`, `lava` | `.fire` (lava burns) |
  | `acid` | `.acid` |
  | `explosion` | `.explosive` |
  | `poison` | `.poison` |
  | `contact`, `creatureProjectile`, `fallDamage`, `fellBelowLimit`, `fallingIce` | `.physical` |

  `lastDamageType` is `lastDamageCause?.damageType`, nil before the first
  applied loss. A zero amount and a loss after the run has ended are not
  recorded, and a loss an immunity perk blocks is never applied, so none of them
  changes it. A burning loss reports `.fire` and a poisoned loss
  `.poison`; a damaging acid contact that does not end the run is followed by
  the poisoned loss of the same tick, so the material and status steps end on
  `.poison` (a damaging landing in the same tick then records `.fallDamage`). A fall-limit
  death records `.fellBelowLimit`, so `.physical`. It is derived, not stored: it
  is not in `sessionDigest`, and the save holds `lastDamageCause`, from which a
  restored run derives it. Entering the sanctuary heals but keeps it, and
  `nextLevel` (with or without a sanctuary) and `exitSanctuary()` carry
  `lastDamageCause` and `causeOfDeath` into the new level's run with the
  health.
- **Sound.** A hurt sound plays when the shown health dropped in the tick, at
  most once per 20 ticks ([host and input](host-and-input.md)).

### Perks

A run holds each perk at most once in `activePerks`. `selectPerk(_:)` adds one
and returns `false` for a perk already held; `reapplyActivePerks()` rebuilds
the perk state from the set without stacking. `PerkGenerator` offers three
perks from a seed, level and pool, never `craftAnywhere`. Saves encode perks by
case index, so new cases go at the end.

| Perk | Rule |
|---|---|
| `fireImmunity` | Fire, lava and acid do no damage and apply no status. |
| `extraLevitation` | Maximum levitation energy x1.5 ([character](character.md#levitation-energy)). |
| `maxHealth` | Maximum health +30 HP, healed once on selection. |
| `fasterManaRegen` | Each wand's `manaRegenPerTick` x1.5, rounded up. |
| `explosionImmunity` | Explosions do no damage to the player. |
| `goldMagnet` | Gold pickup radius x2. |
| `craftAnywhere` | Crafting during play ([spells and crafting](spells-crafting.md)); never offered. |
| `meleeImmunity` | Creature bites (`.contact`) do no damage. Creatures still bite and pause; shots, blasts and hazards are unchanged. |
| `spellEfficiency` | A spell costs `cost - cost / 4` mana (10 -> 8, 1 -> 1), for the affordability check and the spend, trigger and timer payloads included. |
| `quickHands` | Wand recharge takes `ticks - ticks / 4` ticks (20 -> 15). Cast delay and spell cooldown are unchanged. |
| `levitationMaster` | Maximum levitation energy x1.5, on top of `extraLevitation`. |
| `bloodMoney` | A gold pickup of `n` pays `n + n / 2 + n % 2`; mined gold cells are unchanged. Maximum health -30 HP. Selecting it caps health at the new maximum; reverting it does not heal. |
| `glassCannon` | A player-owned projectile hit on a creature counts twice, its damage bonus included. Every loss through `damagePlayer` is raised by half, rounded up to the thousandth, after the immunity checks. |

`glassCannon` doubles projectile hits only: explosion damage to creatures,
spell explosions included, is not doubled. When player and creature projectiles
hit one creature in the same tick, the extra damage is
`(projectileDamage + player bonus) * player hits`.

`spellEfficiency` and `quickHands` act in the wand: `CaveRun.wandPerkValues`
is `WandPerkValues(activePerks:)` of `activePerks`, and the owner of a
`WandController` assigns it to `WandController.perkValues`. It is not part of
the saved wand state. The host's worker assigns it each time it installs a run
(run start, load, level change, sanctuary exit, perk take and purchase), and
the sandbox runner assigns it once, so the app's Cave Run controller carries
the run's perks.

`fasterManaRegen` acts on the run's wands: `baseWandManaRegen` holds each
wand's un-boosted `manaRegenPerTick`, captured at the first perk selection.
`reapplyActivePerks()` resets every wand to its baseline and then boosts it
once, so reapplying never stacks. A restore rebuilds the wands from the save
(written without the boost, `wandsWithoutPerkRegen()`) before it reapplies, so
a load followed by a reapply never boosts twice. A wand that enters the run
(a sanctuary purchase, an assembled wand) replaces `wands[0]` and becomes the
baseline `baseWandManaRegen[0]` once a baseline exists, and is then boosted
once while the perk is active.

### Determinism and replay

- Same seed + same per-tick `horizontal`/`jump` inputs + same `activeChunks`
  sequence → identical `outcome`, `character.position`, `healthThousandths`,
  `lastLandingImpactVelocity`, creatures, and simulation digest at every tick.
- Both `advance` entry points give the same state for the same per-tick
  `horizontal`, `jump` and `heldJump`: the forwarder builds the
  `CharacterInput` and calls `advance(input:activeChunks:)`, and the clamp
  changes no outcome because the character reads only the sign of
  `horizontal`. Recorded replays and saves stay valid with no migration or
  digest version bump.
- The `simulation` field exposes the full `Simulation` for snapshot and digest
  access. `sessionDigest` is the replay digest of the session: FNV-1a 64 over
  the snapshot digest, `healthThousandths` and the creature count, then per
  creature in ascending id: id, kind index, state index, position x and y,
  direction, health, armor, `damageCooldown`, `stateTicks`, `phase`,
  `movementPhase`, `bitePauseRemaining`, status count, and per active status
  (raw value order) raw value, remaining ticks, source and potency. While the
  player has a status, the player's status count and the same four values per
  active status follow the creatures. The live debris comes next, also when
  there is none, with any queued body splash
  ([debris words](snapshots-digest.md#debris-words)). Only with a boss, a block tagged `0x424F_5353` comes next and covers every saved boss
  value: arena, status, health, position, stage and attack, stage ticks, pattern
  index, target, flash ticks, add ids and reward pickup ids.
  While a wand holds an installed-part record, the records come last
  ([session digest](snapshots-digest.md#cave-run-session-digest-creatures-and-debris)).
- Character state (`healthThousandths`, `lastLandingImpactVelocity`) is outside
  the simulation snapshot and its digest; health is part of `sessionDigest`.
- No wall-clock or platform input is read; the host supplies ticks.

### Save/Resume

`CaveRun` is persisted through `RunSaveState` in the v11 save format
([save format](save-format.md#version-11-canonical-run-format)).
`makeSaveState(wandRuntime:)` assembles the simulation (chunks, queued
commands, random state, liquid flow field, live debris, queued body
splash), character, health, gold, kills, level, perks, flask,
wands and their runtimes, creatures, biome hazards, modifiers, player
statuses, live pickups, the next pickup id, the carried wand parts and each
wand's installed-part record
([wand parts block](save-format.md#wand-parts-block)) and, in the sanctuary,
the open shop and the tick the run entered it (the sanctuary block);
`SaveCodec.encodeRun`/`decodeRun` write and read it, and
`CaveRun.restore(from:schedule:)` rebuilds the run, regenerating the world from
the seed and size and rejecting a metadata mismatch. A run in the sanctuary is
saveable: `makeSaveState` returns the block, `restore` regenerates the sanctuary
world and returns a run that is `.inSanctuary` with the shop as saved
([sanctuary block](save-format.md#sanctuary-block)); `makeSaveState` throws
`SaveError.invalidGameplayField(.sanctuaryOfferId)` for a shop offer whose id
does not derive from its content. Hardcore runs return `nil`.

Remains cells are ordinary material cells and round-trip with the chunks.
Pickups round-trip with their ids, drops, positions and `remainingTicks`, and
`restore` keeps their id order. A creature's carried flask is not saved:
`restore` re-derives `carriedFlask` from the species for living creatures and
leaves it `nil` for dead ones, so a restored creature cannot drop a second
flask. The material palette is not saved: a restored run starts with an empty
one.

Creature path state is not saved either: a restored run starts with an empty
pathfinder and no creature holding a path or goal (see
[Chase pathing in a Cave Run](#chase-pathing-in-a-cave-run)).

A boss encounter round-trips through the
[boss encounter block](save-format.md#boss-encounter-block). The saved arena
governs, not the one the generator places today, and `restore` asks the
generator for an arena only when the block is present: a save without one loads
with no boss, no arena and an open exit. Projectiles in flight, and which of
them already hit the boss, are not saved.

### Sanctuary (Safe Zone Between Levels)

After completing a cave level, the run enters a **sanctuary** — a safe zone
between levels where the character is fully healed, indestructible walls prevent
damage, and a gold shop offers spells and a wand for purchase.

#### Types

```swift
public enum SanctuaryState: Equatable, Sendable {
    case notInSanctuary
    case inSanctuary(SanctuaryVisit)
}

public struct SanctuaryVisit: Equatable, Sendable {
    public static let rerollPrice = 10             // gold one shop reroll costs
    public static let maximumRerollIndex = 1       // one reroll per visit
    public let level: Int                          // the level the run enters on exit
    public internal(set) var shopInventory: SanctuaryShopInventory
    public let enteredAtTick: UInt64
    public internal(set) var perkChoice: SanctuaryPerkChoice
    public internal(set) var rerollIndex: Int      // 0 as generated on entry, 1 once rerolled
    public var isRerollUsed: Bool                  // rerollIndex > 0
}

public enum SanctuaryRerollResult: Sendable, Equatable {
    case rerolled
    case notInSanctuary
    case alreadyUsed
    case insufficientGold
}

/// The free perks one visit offers (0...3) and the one the player took.
public struct SanctuaryPerkChoice: Equatable, Sendable {
    public let offers: [PerkType]
    public internal(set) var taken: PerkType?
    public var isOpen: Bool                        // nothing taken and offers non-empty
}

public enum SanctuaryPerkTakeResult: Equatable, Sendable {
    case taken(PerkType)
    case notInSanctuary
    case alreadyTaken
    case notOffered
    case alreadyActive
}

public struct SanctuaryShopInventory: Equatable, Sendable {
    public var offers: [SanctuaryShopOffer]       // grouped in Kind order, at most 13
    public let generationSeed: UInt64
    public static let maximumOffers: Int          // 13: every kind's generator count
}

public struct SanctuaryShopOffer: Equatable, Sendable {
    public let id: String                   // "spell:<blueprintId>", "wand:<n>", "flask:<n>", "perk:<perk>"
    public let item: SanctuaryShopItem
    public let price: Int                   // gold cost
    public var kind: SanctuaryShopItem.Kind
}

public enum SanctuaryShopItem: Equatable, Sendable {
    case spell(Spell)
    case wand(Wand)
    case flaskFill(FlaskFill)
    case perk(PerkType)

    public enum Kind: UInt8, CaseIterable, Comparable, Sendable {
        case spell = 0, wand = 1, flaskFill = 2, perk = 3
    }
}
```

One visit's shop is one ordered offer list. `SanctuaryShopGenerator` gives each
kind its own SplitMix64 stream from the per-level base seed
`seed &+ 0x9e3779b97f4a7c15 &* level`:

| Kind | Stream | Offers | Payload | Price (gold) |
|---|---|---|---|---|
| spell | base | 3-5 of the unlocked spells (shuffle, count, then one price per pick) | the blueprint's `Spell` | 10-100 |
| wand | base + `0x57414E44` | 3 | capacity 3-5, cast delay 2-7, mana 80-179, firebolt in slot 0 | 50-200 |
| flask fill | base + `0x464C534B` | 2 distinct collectible liquids | 1-16 cells, capped at `Flask.defaultCapacity` | 30-100 |
| perk | base + `0x5350524B` | up to 3 | a perk neither active, nor in this visit's free choice, nor `craftAnywhere` | 100-300 |

Ordinals in the ids count from 0 within a kind and survive purchases, so the
ids of the remaining offers never change. A selected spell id without a
blueprint still draws its price and is then dropped, so later prices never
shift. An empty spell pool gives no spells and the other kinds as usual.

A reroll draws the same streams moved by the reroll salt
(`base &+ 0x52524F4C &* rerollIndex`), each kind at its maximum length (5
spells, 3 wands, 2 flask fills, 3 perks, no count draw), and
`SanctuaryShopGenerator.rerolled(_:seed:level:rerollIndex:...)` keeps the
first n candidates of each kind, n being the offers of that kind still in the
shop. The generator is a pure function of its arguments.

#### `CaveRun` Integration

- **`sanctuaryState: SanctuaryState`** — attached to `CaveRun`. While
  `.inSanctuary`, `advance()` skips biome hazards, the creature pass, damage,
  the fall limit and the exit-band completion (see "Tick order and outcome
  checks"); `requestLevelComplete()` returns `false`.

- **`nextLevel(unlockedSpellIds:)`** — requires `levelComplete`; returns `nil`
  if it is false or the run is already in the sanctuary. With the
  `.noSanctuary` modifier it builds the next level's `CaveRun` through the
  carried-state helper below and returns it. Otherwise it calls
  `enterSanctuary(unlockedSpellIds:)` on itself, clears `levelComplete`, and
  returns a copy of the run in the sanctuary (level unchanged, not the next
  level).

- **`enterSanctuary(unlockedSpellIds:)`** (internal) — generates the sanctuary
  `CaveWorld` via `SanctuaryWorldGenerator` **first**, then clears per-level
  state (`creatures`, `biomeHazards`, `wormExcavationTotals`,
  `globalExcavatedCells`, `nextCreatureId`, `nextHazardId`), recomputes
  `maxGlobalExcavations` for the sanctuary world, applies full
  heal (`healthThousandths = effectiveMaxHealth * 1000`), clears
  `playerStatuses`, replaces `world`,
  `simulation` and `character`, sets `biomeName = "sanctuary"`, reapplies the
  active perks, generates the free perk choice, then builds the shop inventory via
  `SanctuaryShopGenerator.generate(seed:level:rerollIndex:unlockedSpellIds:activePerks:freeChoicePerks:)`
  (`rerollIndex` 0)
  with the perks held and the free choice's offers, and sets
  `sanctuaryState = .inSanctuary(...)`. It does not capture carried state: the
  run is the same value, so its run-scoped fields (gold, kills, wands, flask,
  material palette, perks, causes) stay as they are. The new simulation restarts
  the tick, so after stamping the world it rebases `runStartTick` to
  `currentTick &- elapsed` (the `playTimeTicks` read on entry).

- **`exitSanctuary()`** — takes no purchase; shop purchases happen before it
  through `purchaseSanctuaryOffer(_:)`. Builds a new `CaveRun` for the
  sanctuary's next level index (new biome, the run's `modifiers` and
  `schedule`), then `applyCarriedState(captureCarriedState())`, and clears
  `sanctuaryState` on the new run. Returns `nil` if not in sanctuary or the
  generation throws. The receiver is not mutated.

- **`purchaseSanctuaryOffer(_ id:)`** — looks the offer up by id in the shop
  inventory. It returns `.invalidOffer` outside the sanctuary or for an unknown
  id, then `.insufficientGold` when `runGold < price`, then `.invalidOffer` for
  a perk the run already holds; a refusal changes nothing. Otherwise it deducts
  the gold, removes the offer (no restock; the rest keep their order and ids)
  and applies it by kind:
  - spell: into `wands[0].slotIndexForNewSpell` (the first empty slot, or the
    active slot of a full wand);
  - wand: replaces `wands[0]`; its regen becomes `baseWandManaRegen[0]` (once a
    base is captured), and `wands[0]` is boosted once while faster mana regen
    is active;
  - flask fill: empties the flask, then collects the fill's cells, capped at
    the flask's capacity;
  - perk: activates it with `selectPerk`. The free perk choice is unaffected.

  It returns `.success(offer:)`. The host action `buySanctuaryOffer`
  ([hud.md](hud.md)) calls it with the id of the offer at the tag's index.

- **`takeSanctuaryPerk(_ perk:)`** — the free perk of the visit. Entry
  generates `perkChoice` with `SanctuaryPerkChoice.generate(seed:level:activePerks:)`:
  the generator's offers (up to 3, never `craftAnywhere`) from the run seed, the
  run level at entry (the level just completed, which is the visit's `level`
  minus one) and the perks the run already holds, which are never offered. An
  empty pool gives an empty choice. The call checks, in this order, `.notInSanctuary`,
  `.alreadyTaken` (one take per visit), `.notOffered` and `.alreadyActive`;
  every check runs before anything changes, so a refusal leaves the run as it
  was. Otherwise it applies the perk with `selectPerk`, stores it in
  `perkChoice.taken` and returns `.taken(perk)`. Exit keeps the perk; a visit
  left without taking keeps nothing, and the next sanctuary generates a fresh
  choice. Purchases leave `perkChoice` alone. A save in the sanctuary persists
  it ([save-format.md](save-format.md#sanctuary-block)).

- **`rerollSanctuaryShop(unlockedSpellIds:)`** — the visit's one paid reroll of
  the shop. The call checks, in this order, `.notInSanctuary`, `.alreadyUsed`
  (`rerollIndex` is above 0) and `.insufficientGold` (`runGold` below
  `SanctuaryVisit.rerollPrice`, 10); every check runs before anything changes,
  so a refusal leaves the run as it was, and exactly 10 gold pays. Otherwise it
  deducts the price, replaces every unsold offer with a fresh one of the same
  kind through `SanctuaryShopGenerator.rerolled` (reroll index 1 and the perks
  held now), sets `rerollIndex` to 1 and returns `.rerolled`. The counts per
  kind are kept and a sold slot is not restocked; the free perk choice is
  untouched. A shop with nothing left to sell is rerolled for the price all the
  same and stays empty. Spell, wand and flask-fill offers depend only on the
  seed, the level and the reroll index; perk offers also on the perks held at
  the reroll, which never include one already held or in the free choice. A
  shorter `unlockedSpellIds` gives fewer spells, still a valid shop. Wand and
  flask-fill ids are numbered from 0 within the rerolled kind again, so a sold
  offer's id can come back as a new offer: counts per kind are preserved, ids
  are renumbered from 0 by prefix, and a bought item lives in the run, so a
  reused id is a new offer, never the sold one. Exit and a save in the
  sanctuary keep the reroll state ([save-format.md](save-format.md#sanctuary-block));
  the next visit starts at `rerollIndex` 0.

- **`assembleWand(coreId:gripId:emitterId:)`** — plans with
  `WandAssembly.plan` from the carried parts, `wands[0]`, the sanctuary run's
  seed and the faster-mana-regen perk. On success it replaces `wands[0]`,
  which records the three parts as `installedParts`, and
  removes them from `carriedParts`, only the first carried part
  with each consumed id. Returns `.assembled` or
  `.refused(WandAssemblyRefusal)`; outside a sanctuary that is
  `.refused(.notInSanctuary)`. The assembly panel
  ([hud.md](hud.md#wand-assembly-panel)) previews with the same planner.

- **Carried state helper** (private) — `CarriedRunState` with
  `captureCarriedState()` / `applyCarriedState(_:)` copies the run-scoped
  state into the new level's run: `wands`, `runGold`, `flask`,
  `materialPalette`, `runKills`, `activePerks`, `perkFasterManaRegenMultiplier`,
  `baseWandManaRegen`, `healthThousandths`, `playTimeTicks` (applied as
  `runStartTick = currentTick &- playTimeTicks` in the new run's tick frame),
  `causeOfDeath` and `lastDamageCause`, then reapplies the perks (which derives
  the max-health bonus and caps health at the effective maximum). The new
  character starts with full effective levitation energy. Per-level state (creatures,
  biome hazards, excavation totals, id counters) is not carried: a new run
  starts it fresh. Used by `exitSanctuary()` and by the `.noSanctuary` branch
  of `nextLevel`.

#### Indestructible Sanctuary Walls

- **`Material.sanctuaryWall`** (raw value 16) — material of sanctuary room
  borders, the boss arena's walls, floors and closed door, and the bottom border
  row of a level with a boss arena.
- **`isIndestructible: Bool`** property on `Material` — `true` only for
  `sanctuaryWall`.
- Simulation paint/dig/explosion paths check `isIndestructible` and no-op on
  these cells.
- `blocksCharacter = true` for sanctuary walls.

#### Deterministic Generation Order

1. `SanctuaryWorldGenerator.generate()` — sanctuary world (room + walls)
2. `SanctuaryPerkChoice.generate()` — the free perk choice
3. `SanctuaryShopGenerator.generate()` — shop inventory (3-5 spells, 3 wands,
   2 flask fills, up to 3 perks, each kind on its own stream)
4. `CaveWorldGenerator.generate()` — actual next level (only on `exitSanctuary`)

Same `(seed, level)` and the same perks held → identical sanctuary world,
free choice and shop inventory.

The sanctuary world is one 32x24 cell room (`SanctuaryWorldGenerator.roomWidth`,
`roomHeight`) and its extents are that room, so the camera centres on it and
the HUD relies on that to keep the sanctuary panel clear of the player.

### Verified configurations

- `standard` (256 × 128): seeds 1, 2, 3, 4, 42, 64 complete without falling
  the canonical 60-idle / 7-walk-left / fall script; descent ≥ 32 cells.
- `small` (128 × 64): seeds 1, 2, 3, 4, 42, 64 complete without falling
  the same script.
- `medium` (512 × 256): seeds 1, 2, 3, 4, 42, 64 complete without falling
  the same script.
- `large` (1024 × 512): seeds 1, 2, 3, 4, 42, 64 complete without falling
  the same script.

## Release benchmark table

Measured on the development Mac (Apple M3, 8 cores, macOS 27.2.1, Xcode 27.2),
Release build (`swift run -c release SimBenchmark`), 600 measured ticks per scene,
camera following character through active chunks, p95 tick ≤ 8 ms budget.

| Scene | Size | p95 tick (µs) | peak memory (MiB) | snapshot bytes (MiB) | gen time (ms) |
|-------|------|---------------|-------------------|----------------------|---------------|
| idle_cave_256x128 | 256 × 128 | 1,276 | 49 | 0.06 | 0 |
| cave_run_256x128 | 256 × 128 | 1,167 | 49 | 0.06 | 0 |
| idle_cave_512x256 | 512 × 256 | 4,556 | 52 | 0.25 | 0 |
| cave_run_512x256 | 512 × 256 | 5,147 | 52 | 0.25 | 0 |
| idle_cave_1024x512 | 1024 × 512 | 13,113 | 63 | 1.00 | 0 |
| cave_run_1024x512 | 1024 × 512 | 12,682 | 68 | 1.00 | 0 |

**Budget note:** The 8 ms p95 tick budget is met at 256×128 and 512×256.
At 1024×512 the p95 tick is ~12.7 ms (exceeds budget). The largest size that
holds the budget is **512×256**; its measured ceiling is 5.1 ms p95 tick.

Screenshots from the macOS app at 1024×512 show the player at the spawn pad,
descending the shaft, and exploring horizontally several screens away from
spawn. (Attach: `spawn.png`, `shaft.png`, `exploration.png`.)

### Shaft edge cases (test harness)

- Plug at `padFloorRow-10` → test harness `insufficientDescent(10)`.
- Narrow shaft (cols 8–10 solid) → test harness `insufficientDescent(0)`.
- Embedded solid block at spawn body → test harness `bodyOverlap` at tick 1 postPhysics.
- MagicLiquid at spawn body → test harness `harmfulBody` at tick 1 postPhysics.

### Paint rules

- Disabled after any terminal outcome (`outcome != .playing`).
- Cannot paint blocking material into the character body (silently rejected).
- Enqueued at `snapshot.tick + 1`.

**Brush strokes and painted blasts** (`enqueuePaintStroke`,
`enqueuePaintedBlast`, see
[brush work](core-grid-commands.md#brush-work)): both do nothing after a
terminal outcome or while the level is complete (the blast returns `false`),
and a blocking stroke skips the character body as it stands when the stroke is
queued. A painted blast hurts like any explosion: a player with a body cell
inside its radius `r` disk loses `min(45, 6 * r)` HP, so at most 45 HP (see
[Health and damage](#health-and-damage)). Creatures take its power `280 + r`
when their center is within Chebyshev 4 of the blast center or inside the
radius `r` disk (along an axis, `max(r, 4)` cells).

**Palette paint** (`paintFromPalette`):

- `collectFluid` adds each collected cell to both the flask and the palette, so
  during normal play every collect, pour back and collect again adds one more
  palette cell, up to 99. Only latched level completion stops collects from
  adding to the palette.
- A material holds at most 99 cells and the palette at most 8 materials. A
  collect past either cap still fills the flask and returns `true`; the palette
  does not change. A material that reaches 0 loses its slot.
- Painting needs `outcome == .playing`, completion not latched, a material that
  is neither `.empty` nor indestructible, a palette cell of it, a target in
  flask reach and coordinate bounds, an empty target and a target outside the
  character body. Otherwise it returns `false` and changes nothing.
- The cell is enqueued at `snapshot.tick + 1` and spent only if the enqueue
  succeeds. It emits no audio.
- A palette paint is an ordinary paint command, like a `pourFluid` one: on a
  tick after 1 with more than `Simulation.maxSpellCommandsPerTick` (148)
  commands, spell commands are kept first and the excess is dropped, so the cell
  can be lost after it was spent.
- Guards read the pre-tick snapshot, so repeated calls on one target within a
  tick each spend a cell.

**Dig** (`dig(at:)`):

- Digging needs `outcome == .playing`, completion not latched, a target in
  coordinate bounds and flask reach, a target outside the character body, and a
  non-empty, destructible target. Otherwise it returns `false` and changes
  nothing. Like the other cell actions it works in a sanctuary, while frozen and
  while attacks are blocked.
- A dig enqueues `.empty` at `simulation.currentTick + 1` as an ordinary
  (non-spell) command, so on a tick after 1 with more than
  `Simulation.maxSpellCommandsPerTick` (148) commands it can be dropped. `true`
  means enqueued, not that the cell is gone.
- A dig touches no flask, palette, gold or audio. A dug gold cell is removed and
  not credited.
- Guards read the pre-tick snapshot, so repeated calls on one target within a
  tick each return `true` and enqueue; they all write `.empty`.

**Kick** (`kick(facing:)`):

- A kick needs `outcome == .playing`, completion not latched, `facing != 0` and
  no tick-counter overflow, and the current tick must be at least `kickReadyTick`.
  Otherwise it returns `false`, changes nothing and starts no cooldown. Like the
  other actions it works in a sanctuary. It does not read the status effects:
  a frozen player can kick (the planned `player-kick` goal adds the
  `playerAttackBlocked` gate).
- The kick rectangle is `FixtureCharacter.width` by `FixtureCharacter.height`
  cells directly in front of the character: the character's rectangle shifted
  by plus or minus its width in x (the sign of `facing`), same y. A rigid body is
  hit when its cell box overlaps the rectangle, edges included.
- Each hit body, in id order, gets one `RigidBodyCommand.applyImpulse` at its
  center of mass for tick `currentTick + 1`; the body's velocity gains the
  impulse (mass is ignored). The x component is `sign(facing) *
  kickImpulseMagnitude`. The y component is 0 while the character is grounded.
  While airborne it is the vertical part of the direction from the character
  center to the body center, scaled so the larger axis has magnitude
  `kickImpulseMagnitude` and rounded: straight up gives +512, straight down
  gives -511, and 0 when the centers coincide. It never exceeds +/-512; there is
  no clamp.
- The ordinary character contact impulse still runs, so a body that touches both
  the character and the kick rectangle gets both impulses.
- The commands are queued whatever the chunk activity of the tick. On a tick
  already holding `Simulation.maxEntityCommandsPerTick` (256) entity commands the
  excess is silently dropped, so `true` means issued, not that a body moved, and
  a partly queued kick is not rolled back.
- An accepted call returns `true` even when no body is hit (a whiff) and sets
  `kickReadyTick = currentTick + kickCooldownTicks` (an absolute tick).
- A kick queues no cell command and touches no flask, palette, gold or audio.
  It moves rigid bodies only; an impulse on sand, water or oil is not
  implemented (see the `character-kick-material-impulse` goal).
- `kickReadyTick` is session state: it is in no snapshot, `sessionDigest` or
  save (`digestVersion` is unchanged), and it is 0 in every new `CaveRun`, after
  `CaveRun.restore` or a save load, and on sanctuary entry. A restored run can
  therefore kick up to 14 ticks earlier than the original.

### Witch body

`CaveRun.witchBody` is the witch's ragdoll, stepped once per tick right after
the character has moved. It is cosmetic session state like `kickReadyTick`
([What of her moves material](ragdoll.md#what-of-her-moves-material)): it is in
no snapshot, `sessionDigest` or save, and it is placed anew in every new or
restored `CaveRun`, on sanctuary entry, on loading a level and in the boss
arena. A blast that reaches her takes off her hat, which is as cosmetic and,
while she lives, returns with each of these, when she touches it, or after 1800
ticks.

`advance` of a dead run changes nothing but `witchBody`, which collapses for at
most 180 ticks and to which it applies no blast or current. `advanceCollapse()`
is that step alone; a host calls one of the two per tick, not both.
`isCollapseFinished` says that she has stopped moving. See
[Witch body of a run](ragdoll.md#witch-body-of-a-run),
[Hat off her head](ragdoll.md#hat-off-her-head) and
[Death](ragdoll.md#death).

### Creature floors

`generateCandidatesForKind` requires a standable floor for every kind, swimmers included,
because swimmers still use the ground stepper and die on a liquid floor. Slimeskimmers
therefore do not spawn until a swim stepper exists. Floors within the spawn descent are
preferred; deeper floors are used only when those run out.

### Creature pathfinding

`Pathfinder` (`Sources/SimulationCore/Session/`) is a capped, resumable,
deterministic A* over a coarse tile grid. It reads terrain only through
`materialAt: (CellPosition) -> Material`, never writes it, and uses no
randomness or clock. A `CaveRun` uses it to lead chasing ground walkers (see
[Chase pathing in a Cave Run](#chase-pathing-in-a-cave-run)); streamed runs do
not.

#### Grid and classification

- A node is a tile of 8 x 8 cells. The caller supplies the region (origin and
  size in cells, all multiples of 8), so it can cover a Cave Run world or a
  window of a streamed one. Cells outside the region are never read.
- A tile with fewer than 24 cells that do not `blocksCharacter` is a wall.
  Otherwise its class is the worst class among those open cells: open (empty,
  steam), liquid (water, oil, blood, slime, magic liquid), damaging (lava,
  acid, fire). `PathTerrainClass` maps every material through one exhaustive
  switch. Why: one stray blocking cell must neither close nor price a tile.
- A straight tunnel at least 5 cells wide always stays passable (3 when tile
  aligned). A wall at least 11 cells thick always reads as a wall; a thinner or
  misaligned one may read as passable.
- Tiles are classified when a search first touches them and cached for 64 to
  127 ticks (about 1 to 2 s at 60 ticks per second), 64 plus the low six bits
  of the tile index. Lifetimes come from those bits (the column, on a
  128-tile-wide grid), so they differ by column.
  Why: the closure offers no change feed, and world reads dominate a step's
  cost. With 50 requesters on the 1024 x 512 cave at the default cap, this
  lifetime reads about 2,300 cells per tick after warm-up, against about
  13,700 at 8 to 15 ticks. A tile that is dug open, filled, or flooded by
  liquid, lava, acid or fire keeps its old class for up to 127 ticks, so a path
  can run into a new wall or hazard for that long. A follower must treat a path
  as advice and fall back to stepping when the next cell is solid or harmful.
  For a new tunnel, searches read it within about 2 s; a requester's path shows
  it once its next search finishes, which takes longer with a full queue.

#### Costs and search

- Eight neighbours, orthogonal 1000 and diagonal 1414, times the cost of the
  tile entered: open 1, liquid 3, damaging 10. A diagonal step needs both
  orthogonal tiles passable. The movement mode selects the cost table; every
  mode shares one table.
- The start tile is always the origin, and the goal tile is entered even when
  it is a wall (cost 1), so a target standing on a floor that fills most of its
  tile is still reachable. A goal enclosed by wall tiles is unreachable.
- A route costing more than the request's cost limit is no path.
- Ties go to the lower tile index; the first tile to reach a node keeps it.

#### Request, result and ticks

- Call `step(tick:requests:materialAt:)` once per tick with every live
  requester. Ticks increase and requester ids are unique within a batch.
  Results come back ascending by requester id; submission order has no effect.
- `PathResult.status` is `searching`, `found` or `unreachable`. The path is
  tile centers, start tile first. While `searching` it runs to the expanded
  tile nearest the goal, and is nil when nothing is expanded yet. A start or
  goal outside the region is `unreachable` with no expansion.
- A step expands at most `maxSearchNodesPerTick` nodes (default 250) over all
  requesters. Unfinished searches are served in the order the requester started
  waiting, then by id, and continue on later ticks. The default is small because
  first reads of a tile dominate the slowest ticks: while searches spread into
  unread tiles, each expansion classifies new tiles at 64 cell reads of about
  36 ns through `Simulation`, a cost that grows with the cap and that the
  cache lifetime does not touch. Measured on a loaded Mac (not iPhone
  evidence), 50 requesters on the 1024 x 512 cave over 200 ticks: p95 640-806
  us at load averages 10-32 and 823-908 us at 30-39, p50 110-165 us, worst
  tick 1.0-1.6 ms. Cap 300 measures p95 745-910 us and cap
  1024 about 1.3 ms. Within the 200 ticks 42 of the 50 requesters find a path
  at 250, 28 at 200 and all 50 at 300. The cap can rise once a first read is
  cheaper (a faster cell read or a per-tile read contract) or counts against
  the step's budget.
- An unfinished search continues while the goal tile is unchanged, even if the
  start cell moves. A changed goal tile restarts it, keeping the requester's
  place in the queue.
- A finished result is returned unchanged, including its old start tile, for
  the same goal tile for 8 ticks from the tick it finished; then it is searched
  again.
- Cost limit and movement mode are those of the request that started the
  search. A caller wanting new ones must change the goal tile or wait out the
  window.
- A requester missing from a batch loses its search and cached result.

#### Persistence and limits

- Unfinished searches, cached results, tile classes and their ticks, and
  waiting ticks are in no save, snapshot or digest. Replay from tick 0 rebuilds
  them identically; a save resumed mid-run starts with an empty pathfinder. A
  caller that moves creatures from these results must either save the state or
  tolerate a cold pathfinder, and state which, to stay deterministic across
  save and resume. `CaveRun` tolerates a cold pathfinder.
- Starvation risk: if the goal tile of the search at the head of the queue
  changes every k ticks and that search needs more than k times the node budget,
  it restarts before it finishes, forever, and those behind it wait. At the
  default, 8 ticks cover 2000 nodes of the 8192 tiles in a 1024 x 512 region, so
  a follower that moves goals must keep each goal tile fixed long enough for its
  longest search, or raise the budget.
- A passable tile's center may be solid and a body may not fit the tile, so a
  follower needs a fallback when it cannot follow a path.

#### Chase pathing in a Cave Run

A living creature in state `chase` whose species has movement mode `.ground`
and is not a stationary turret follows waypoint paths, so it gets around a wall
by a tunnel, a flooded one included. Every other creature, state and run moves
by its movement stepper alone, and so does a path follower without a usable
path.

- **Path search.** The run owns one pathfinder over the world extents rounded
  outward to tiles; cells outside the extents read as `.sanctuaryWall`. It is
  stepped once per tick in the creature pass, after the tick's projectile and
  explosion hits are gathered and before any creature moves, from the positions
  and states at the end of the previous tick. It reads terrain through the same
  cell reader as the creature pass and never writes it.
- **Request.** The goal is the player's centre column at the foot row, with
  `.ground` costs and a cost limit of 24,000. The follower holds its goal: the
  player's position replaces it only after a finished search, and then every 8
  ticks, or at once when it is more than 16 cells (Chebyshev) away. A goal that
  changed under a running search would restart it.
- **Adopting a result.** Only a `found` path is followed. The search has no
  gravity, so a path with a waypoint more than 12 rows from its start row is
  treated as `unreachable`, which drops the current path.
- **Following.** `Creature.currentPath` holds the tile centers and the held
  goal. The follower starts at the second waypoint, walks to the tile column of
  each intermediate one and then to the goal itself, and hands over to its
  stepper when it is in the goal's tile column on the goal's row. It moves only
  on its movement ticks, one cell along the floor, or by a hop onto a floor one
  row higher or lower, up to its body width in columns. A hop crosses only
  clear cells, and no move puts the body or the floor row on a damaging cell.
- **Stall.** With no legal move toward its target, including a target directly
  above or below, the follower drops the path, moves by its stepper and sends no
  request for 16 ticks, which drops any running search; the first request after
  the pause takes the player's position as a new goal. This covers walls and
  hazards that appear after a tile
  was classified, and climbs higher than one row.
- **Session only.** The pathfinder, `currentPath` and `pathGoal` are in no
  save, snapshot, digest or `Creature` equality. `CaveRun.restore`,
  `loadCaveRun(from:)` and entering the sanctuary start them cold, as
  `resetCreaturePathing()` does: a cold pathfinder is tolerated, not saved. A
  restored run therefore matches an unsaved run that reset its pathing at the
  save tick; see [save format](save-format.md).
