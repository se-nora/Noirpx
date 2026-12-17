---
id: world-biome-registry
title: Unified biome registry with ambient and motifs
status: inprogress
priority: 41
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [world]
runner: claude, opencode
group: world-biome-variety
---

## Why

Biome data (densities, carve params, creature rosters) is scattered across `CaveBiomeRoster`, `CaveBiomeConfig`, and `CaveBiomeBand`. There is no single registry keyed by biome that holds ambient light/color, preferred hazards, preferred structures, and material palette. Audio already reads biome for crossfade, but no canonical ambient value exists per biome. A registry makes biome data queryable by simulation and tests, and enables consistent ambient across the world.

## Scope

Add `BiomeRegistry` keyed by biome canonical name:

- Per-biome entry: ambient color (`SIMD3<Float>` linear sRGB), ambient light level (`Float` 0–1, precondition), hazard types (`[BiomeHazard.Kind]`), structure motif types (`[String]`), material palette (`[Material]` ordered by dominance), display name (`String`)
- Populated from `CaveBiomeRoster` 8 `BiomeSpec` entries at init (deterministic, no RNG). `BiomeSpec` gains 5 fields (`ambientColor`, `ambientLight`, `hazards`, `motifs`, `palette`); `BiomeSpec` and `allSpecs` remain `private` (file-scoped) — `CaveBiomeRoster` maps specs → entries and passes them to `BiomeRegistry(entries:)`. `BiomeRegistry` does not read `allSpecs` directly.
- O(1) lookup via static dictionary: `BiomeRegistry.entry(for name:)` and `entry(for band:)` key on `band.biomeName`. Fail-closed: returns `nil` for unknown (no silent defaults). `BiomeRegistry.defaultEntry` defined as fallback for synthetic bands (`defaultForHeight`).
- Wire ambient into `CaveBiomeBand` so it travels with generation: bands store resolved `biomeName`, `ambientColor`, `ambientLight`. `CaveBiomeConfig.ambientAt(row:)` interpolates from band fields (no registry at query time).
- Blend zones between bands use existing `transitionRows`. `CaveBiomeConfig.ambientAt(row:)` interpolates per the pinned formula in §2.8.
- Static registration of the 8 roster biomes via `allSpecs`; adding a biome requires editing `allSpecs` (no runtime auto-registration).
- Registry entries are level/height-independent constants (pure function of `allSpecs`). Determinism: two `BiomeRegistry` constructions from same specs → `==` entries; two `config(forLevel:height:)` calls with same args → bit-identical configs including band `biomeName`/`ambientColor`/`ambientLight`.
- Production registry accessed via `CaveBiomeRoster.registry` (static let built from `allSpecs`). `BiomeRegistry` is a value type (`struct`) with `init(entries:)` for test isolation; conforms to `Equatable` and `Sendable`; no `shared` or mutable global state. Lookup is instance method (`entry(for:)` backed by `[String: BiomeRegistryEntry]` dictionary). `BiomeRegistryEntry` also conforms to `Equatable` and `Sendable`.
- `buildConfig` reads ambient directly from `BiomeSpec` fields (authoring source); registry is query-only for simulation/tests, avoiding circularity. **All 8 `BiomeSpec(...)` initializers in CaveBiomeRoster.swift (`spec1` through `spec8`) must pass the 5 new fields (`ambientColor`, `ambientLight`, `hazards`, `motifs`, `palette`) using the exact values from §2.9 table.**
- `collapsedMine(height:)` explicitly passes `biomeName: "Collapsed Mine"` and ambient from the Collapsed Mine registry entry per band; `defaultForHeight(height:)` passes `biomeName: "Default"` and relies on `defaultEntry` defaults.

Out of scope: audio crossfade implementation (audio goals), material behavior reactions (`biome-material-behaviors`), continuous-descent stitching logic (`world-continuous-descent`), new biome content, rendering changes.

## Acceptance

- [ ] `BiomeRegistry.shared` not used; production registry via `CaveBiomeRoster.registry` (internal static let built at init)
- [ ] `BiomeRegistry.defaultEntry` defined as fallback for synthetic bands (`defaultForHeight`)
- [ ] `entry(for:)` returns ambient color/light, hazards, motifs, palette per biome
- [ ] All 8 roster biomes registered; lookup is O(1) (instance method on value type, `[String: BiomeRegistryEntry]` dictionary backing) and deterministic
- [ ] Ambient differs per biome; full brightness order: Crystal Lab (0.80) > Ember Shafts (0.70) > Mossy Surface (0.65) > Collapsed Mine (0.55) > Flooded Galleries (0.50) = Fungal Hollow (0.50) > Coal Works (0.45) > Frozen Vault (0.35)
- [ ] Registry construction is a pure constant (two constructions → `==`); `config(forLevel:height:)` twice with same args → bit-identical configs with band ambient
- [ ] `swift test --parallel -c release` passes; `BiomeRegistryTests.swift` added with all acceptance + edge-case tests (including digest stability, dictionary-backed O(1) correctness, `defaultEntry` pinning, fail-closed nil handling, single-band `ambientAt`, out-of-range rows, transitionRows=1 boundary, transitionRows=2 three-row blend, pinned ambient table order/values, bit-identical configs for all level/height combos including collapsedMine/defaultForHeight)

## Evidence Required

- `swift test --parallel -c release` full pass
- `BiomeRegistryTests` showing entry lookup by name and band, ambient values differ across biomes (pinned table), deterministic construction test (two registry constructions → `==`; two config calls → bit-identical)
- Grep for `BiomeRegistry` usage in `CaveBiomeRoster.buildConfig` (reads spec fields) and production registry assignment (`CaveBiomeRoster.registry`)
- Digest stability verification (`SimulationSnapshot.digest` unchanged, `digestVersion == 20`)
- `docs/interfaces/cave-world-and-cave-run.md` updated with `CaveBiomeBand` new fields and `CaveBiomeConfig.ambientAt(row:)` formula

## 2.8 `ambientAt(row:)` Formula (pinned for testability)

- **Coordinate system:** Row 0 = top of world. Bands ordered deep → surface: `bands[0]` = deep (highest row indices), `bands[last]` = surface (lowest row indices). `rowRange` is closed interval `[lower, upper]` where `lower ≤ upper`. Deeper band's `rowRange.lower == shallowerBand.rowRange.upper + 1`.
- `transitionRows` (existing, default 1, clamped 1…2) = blend rows **on each side** of boundary.
- **Transition zone** for boundary `shallowerBand (above) → deeperBand (below)` is closed interval: `[shallowerBand.rowRange.upper - transitionRows + 1 … shallowerBand.rowRange.upper + transitionRows - 1]` centered on `boundary = shallowerBand.rowRange.upper`. Width = `2 * transitionRows - 1`.
  - `transitionRows = 1`: zone = `[boundary, boundary]` (single row). Method returns `shallowerBand` ambient (boundary assigned to upper band). No divide-by-zero.
  - `transitionRows = 2`: zone = `[boundary-1, boundary, boundary+1]` (3 rows). Row `boundary-1` (shallower side) → `t=0` → shallower band. Row `boundary+1` (deeper side) → `t=1` → deeper band. Row `boundary` → `t=0.5` → 50/50 blend.
- **Interpolation factor `t`** (when `transitionRows ≥ 2`): `t = (r - transitionStart) / (transitionEnd - transitionStart)` where `transitionStart = boundary - transitionRows + 1` (shallowest row of zone), `transitionEnd = boundary + transitionRows - 1` (deepest row of zone). `t=0` at shallow side → shallower band; `t=1` at deep side → deeper band.
- **Blend:** `mix(shallower, deeper, t) = shallower * (1-t) + deeper * t` per component for `SIMD3<Float>`, scalar for `Float`.
- **Rows outside zones** → that band's ambient.
- **Single band config** → that band's ambient for all rows.
- **Out-of-range rows** (row < 0 or row ≥ height) → clamp to nearest band (row < 0 → surface band; row ≥ height → deep band).
- No registry lookup at query time — ambient stored on bands at `buildConfig` time.

## 2.9 Pinned Registry Table (exact values in `BiomeSpec.allSpecs` and `BiomeRegistry.defaultEntry`)

Uses only existing `Material` cases (Material.swift) and existing `BiomeHazard.Kind` (only `.fallingIce` currently). Non-Frozen Vault biomes have empty hazards `[]`.

| Biome (spec.name) | ambientColor (lin sRGB) | ambientLight | hazards | motifs | palette (dominance) | displayName |
|---|---|---|---|---|---|---|
| Mossy Surface | SIMD3(0.35, 0.45, 0.30) | 0.65 | [] | ["mossColumn", "rootCanopy", "glowingPool"] | [.slime, .gold, .pitch, .ice, .water] | "Mossy Surface" |
| Collapsed Mine | SIMD3(0.55, 0.50, 0.40) | 0.55 | [] | ["timberSupport", "minecartTrack", "oreVein"] | [.pitch, .gold, .lava, .slime, .acid] | "Collapsed Mine" |
| Flooded Galleries | SIMD3(0.25, 0.35, 0.55) | 0.50 | [] | ["stalactiteForest", "crystalPool", "submergedRuins"] | [.water, .ice, .pitch, .slime, .gold] | "Flooded Galleries" |
| Fungal Hollow | SIMD3(0.45, 0.30, 0.50) | 0.50 | [] | ["mushroomCap", "myceliumWeb", "sporeVent"] | [.slime, .pitch, .gold, .lava, .blood] | "Fungal Hollow" |
| Ember Shafts | SIMD3(0.80, 0.40, 0.15) | 0.70 | [] | ["basaltColumn", "magmaVein", "ashDune"] | [.lava, .pitch, .gold, .slime, .acid] | "Ember Shafts" |
| Frozen Vault | SIMD3(0.30, 0.50, 0.75) | 0.35 | [.fallingIce] | ["iceSpear", "frostCrystal", "glacialCrevasse"] | [.ice, .pitch, .gold, .slime, .crystal] | "Frozen Vault" |
| Coal Works | SIMD3(0.20, 0.20, 0.20) | 0.45 | [] | ["coalSeam", "shaftElevator", "sootVent"] | [.pitch, .gold, .lava, .slime, .ash] | "Coal Works" |
| Crystal Lab | SIMD3(0.60, 0.50, 0.90) | 0.80 | [] | ["crystalCluster", "resonantChamber", "prismWall"] | [.gold, .ice, .lava, .pitch, .slime] | "Crystal Lab" |

**defaultEntry** (used by `defaultForHeight` and test defaults):
```swift
BiomeRegistryEntry(
    displayName: "Default",
    ambientColor: SIMD3<Float>(0.5, 0.5, 0.5),
    ambientLight: 0.5,
    hazards: [],
    motifs: [],
    palette: [.lava, .gold, .slime, .pitch, .ice]
)
```

Notes: `collapsedMine` bands use the Collapsed Mine entry above (0.55 light). `entry(for: "Default")` returns `nil` (fail-closed); synthetic bands read `defaultEntry` directly.

## Result

**Delivered:** Unified biome registry (`BiomeRegistry`) keyed by biome canonical name, providing O(1) lookup of ambient color/light, hazards, motifs, palette, and display name for all 8 roster biomes.

**Files added:**
- `Sources/SimulationCore/World/BiomeRegistry.swift` — registry type (`BiomeRegistry`) with dictionary initializer and `defaultEntry` fallback
- `Sources/SimulationCore/World/BiomeRegistryEntry.swift` — public top-level entry type with ambient, hazards, motifs, palette
- `Tests/SimulationCoreTests/BiomeRegistryTests.swift` — 33 tests covering all acceptance criteria including precondition crash tests in isolated child processes

**Files modified:**
- `Sources/SimulationCore/World/CaveBiomeRoster.swift` — `BiomeSpec` gains 5 registry fields; all 8 specs populated; `internal static let registry: BiomeRegistry` built from `allSpecs` at init with validation; `allSpecs` now `private`
- `Sources/SimulationCore/World/CaveBiomeBand.swift` — adds `biomeName`, `ambientColor`, `ambientLight` with defaults from `BiomeRegistry.defaultEntry` for test compatibility
- `Sources/SimulationCore/World/CaveBiomeConfig.swift` — `defaultForHeight` and `collapsedMine` pass explicit `biomeName`/ambient; new `ambientAt(row:)` implements pinned interpolation formula for transition zones; row < 0 clamps to surface band
- `docs/interfaces/cave-world-and-cave-run.md` — documents three ambient sources (roster spec, `defaultEntry`, Collapsed Mine registry entry), new `CaveBiomeBand` init params, and `ambientAt(row:)` blend formula
- `Tests/skip-list.tsv` — removed `BiomeRegistryTests` skip points (precondition tests now enabled)

**Verification:**
- `swift test --parallel -c release`: 3417 tests pass (including all 33 new BiomeRegistryTests)
- `NOIRPX_WARNING_GATE=1 scripts/checks.sh . --quick`: all gates pass (build mac-debug, ios-simulator, package-release, unit tests, showcase-videos, hosted-test-watchdog, footprint-run, test-inventory, replay-gate, simcore-layout, edit-convention)
- Digest stability: `SimulationSnapshot.digestVersion == 20`; same seed+size+config → identical digests for roster configs, `collapsedMine`, and `defaultForHeight`
- Determinism: two `BiomeRegistry` constructions from same specs → `==`; two `config(forLevel:height:)` calls with same args → bit-identical configs with band ambient
- Pinned ambient ordering verified: Crystal Lab (0.80) > Ember Shafts (0.70) > Mossy Surface (0.65) > Collapsed Mine (0.55) > Flooded Galleries (0.50) = Fungal Hollow (0.50) > Coal Works (0.45) > Frozen Vault (0.35)
- Fail-closed contract: `entry(for: unknown)` returns `nil`; `entry(for: "Default")` returns `nil` (synthetic bands use `defaultEntry` directly)
- Precondition crash tests verified: `ambientLight < 0` and `ambientLight > 1` trap via isolated child process linked to built `SimulationCore`, asserting SIGTRAP termination

**Unverified dimensions (not in scope for this goal):**
- Audio crossfade using registry ambient (belongs to audio goals)
- Material behavior reactions per biome (belongs to `biome-material-behaviors`)
- Continuous-descent stitching logic using registry (belongs to `world-continuous-descent`)
- Visual rendering of ambient differences (no showcase scenario added; this is a data/registry goal, not a visual change)
- iOS device performance of registry lookups (simulation-only; lookup is cold-path O(1) dictionary access)