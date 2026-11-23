# Spec: explosion-bugfix

Goal: Fix explosion visibility, terrain damage verification, and spawn safety.
Priority: 4 | Track: perf | Depends: explosions | Areas: sim-rules, renderer, world-gen

## 1. Contracts & Interfaces

### BlastFlash (render-only, presentation-only)

**File:** `Sources/SimulationCore/Entities/BlastFlash.swift`

Add fields and keep `cells` / `maxCells`:

```swift
public struct BlastFlash: Equatable, Sendable {
    public static let maxCells = 128
    public static let maxLifetimeTicks = 12   // ~0.2s at 60fps; visible but brief

    public let cells: [CellPosition]
    public let tick: UInt64                  // creation tick; render-only

    public init(cells: [CellPosition], tick: UInt64) {
        self.cells = Array(cells.sorted { ($0.y, $0.x) < ($1.y, $1.x) }.prefix(Self.maxCells))
        self.tick = tick
    }
}
```

Rules:
- `tick` is written only by `Simulation.applyExplosion` / `processPendingExplosions` / `advanceProjectiles` return.
- `tick` is NEVER read by simulation logic. It is used only by `FixturePixels.rasterize` to compute age and fade/skip.
- `BlastFlash` remains excluded from `SimulationSnapshot.digest` and the save codec. No `digestVersion` bump.
- **Flash retention**: `lastBlastFlash` (private mutable in `Simulation`) is replaced ONLY when new explosion cells exist; otherwise keeps previous flash and its original `tick`. Cleared when `nextTick - lastBlastFlash.tick >= maxLifetimeTicks`. This preserves 12-tick visibility across idle ticks.
- `SimulationSnapshot.blastFlash` is non-optional; empty `cells = []` means no flash. Synthesized `==` includes it; `digest()` excludes it.
- Save/load intentionally drops `lastBlastFlash` (flash does not survive save/load). Existing `GamePresentationTests.testBlastFlashExcludedFromDigest` is the guard.
- **Canonical order**: cells sorted y-then-x BEFORE `prefix(maxCells)` truncation for deterministic replay identity.

### Simulation

**File:** `Sources/SimulationCore/Session/Simulation.swift`

Change sites:

1. Add private `lastBlastFlash: BlastFlash = BlastFlash(cells: [], tick: 0)`.
2. `processPendingExplosions()` returns `[CellPosition]` (sorted y-then-x) not `BlastFlash?`.
3. `advanceProjectiles()` returns `[CellPosition]` of projectile-triggered flash cells (remove `lastBlastFlash` overwrite at line ~405).
4. At end of `advance()` (after all explosion passes, before `publish()`):
   ```swift
   if !allFlashCells.isEmpty {
       lastBlastFlash = BlastFlash(cells: sorted(allFlashCellPositions), tick: nextTick)
   } else if nextTick - lastBlastFlash.tick >= BlastFlash.maxLifetimeTicks {
       lastBlastFlash = BlastFlash(cells: [], tick: nextTick)
   }
   // else: keep previous lastBlastFlash and its original tick
   ```
5. `SimulationSnapshot(tick:seed:randomState:chunks:blastFlash:projectiles:debris:)` — struct already carries `blastFlash: BlastFlash` (non-optional). Digest excludes it.
6. Keep `blastRoll` position/tick hash for deterministic rolls; no `randomState` consumption.

### FixturePixels (CPU-side compositing required)

**File:** `Sources/GamePresentation/FixturePixels.swift`

In `rasterize`, replace the flat flash draw with age-based fade + CPU compositing (Metal shader discards alpha):

```swift
// After all terrain/projectiles/debris/creatures drawn into `pixels` ([UInt32]):
let flashAge = Int(snapshot.tick) - Int(snapshot.blastFlash.tick)
let flashTtl = BlastFlash.maxLifetimeTicks
guard flashAge >= 0, flashAge < flashTtl else { skip all flash cells }
let alpha: UInt8 = UInt8(255 * (flashTtl - flashAge) / flashTtl)
let shockwaveRadius = Float(flashAge) * 8.0
let flashColor = materialColor(.fire)  // e.g., 0xffff3300
// For each flash cell: CPU alpha-blend flashColor over existing pixel
let existing = pixels[index]
let r = (flashColor & 0xFF), g = (flashColor >> 8) & 0xFF, b = (flashColor >> 16) & 0xFF
let inv = 255 - Int(alpha)
pixels[index] = UInt32(
    min(255, r + Int(existing & 0xFF) * inv / 255) |
    (min(255, g + Int((existing >> 8) & 0xFF) * inv / 255) << 8) |
    (min(255, b + Int((existing >> 16) & 0xFF) * inv / 255) << 16) |
    (255 << 24)
)
// Also draw shockwave ring: for each cell, ring at `shockwaveRadius` with same alpha fade
```

Rules:
- Fade/age is a pure function of presentation inputs (`snapshot.tick`, `snapshot.blastFlash.tick`, `BlastFlash.maxLifetimeTicks`).
- No writes into the snapshot or `Simulation`.
- Same `(snapshot, viewport, frame)` pair must produce byte-identical frames (re-rasterization determinism).
- **CPU compositing is mandatory** because `MetalRenderer.fragmentMain` samples `.rgb` and returns `float4(..., 1.0)` — alpha is discarded on GPU.

### CaveWorldGenerator

**File:** `Sources/SimulationCore/World/CaveWorldGenerator.swift`

Change sites:

1. Move `applySafetyMargin(grid:width:height:spawn:goal:)` to run AFTER the template stamp, for ALL biomes (currently only collapsed mine biome at line 870). Remove pre-template call at line 802.
2. Use `finalSpawnCell` (template spawn) as the safety-margin spawn anchor, not `spawnCell` (natural spawn).
3. Margin radius: `safetyRadius = 12` (was 6). Lava keeps own limit `lavaRadius - 1 = 7`.
4. Dangerous materials cleared: `{lava, acid, gunpowder, magicLiquid, fire}`.
5. Per-material limit: `lavaRadius - 1` (=7) for lava, `safetyRadius` (=12) for others.
6. Post-template connectivity repair runs for ALL biomes.

Rationale: template pass stamps pad/shaft LAST (line 811), so dangerous materials stamped before the template can survive near `layout.spawnCell`. The margin must protect the final template spawn.

## 2. Data Flow

```
simulation tick N:
  applyExplosion() → BlastFlash(cells, tick: N) → allFlashCells
  → processPendingExplosions() chains → accumulates cells, same tick N
  → advanceProjectiles() → more explosions → more cells appended to allFlashCells
  → advanceDebris()
  → Flash retention rule: replace lastBlastFlash only if !allFlashCells.isEmpty; else if expired clear; else keep previous
  → step() builds SimulationSnapshot(tick: N, blastFlash: lastBlastFlash)
  → snapshot published to renderer (value type, copied)

renderer frame M (async, may lag):
  FixturePixels.rasterize(snapshot)
  age = snapshot.tick - snapshot.blastFlash.tick
  if age >= maxLifetimeTicks: skip (flash expired)
  else: CPU alpha-blend flash cells with alpha = 255 * (maxLifetimeTicks - age) / maxLifetimeTicks + shockwave ring
```

Determinism: `BlastFlash.tick` never read by simulation; excluded from digest; snapshot is a value type. Canonical cell order (y-then-x) ensures identical `blastFlash` across processes.

## 3. File Impact List

| File | Lines | Change |
|---|---|---|
| `Sources/SimulationCore/Entities/BlastFlash.swift` | 1-11 | Add `maxLifetimeTicks = 12`, `tick: UInt64`, update init (required tick, canonical sort) |
| `Sources/SimulationCore/Session/Simulation.swift` | ~91, ~149, ~195-196, ~399, ~586-742 | Add `lastBlastFlash`; pass `tick` when creating BlastFlash; accumulate chained cells; flash retention rule; `advanceProjectiles` returns cells; keep `blastRoll` |
| `Sources/SimulationCore/Session/SimulationSnapshot.swift` | 8 | No code change (struct already carries BlastFlash with new fields) |
| `Sources/GamePresentation/FixturePixels.swift` | ~317-326 | Compute age, fade alpha, CPU composite over existing pixel + shockwave ring |
| `Sources/SimulationCore/World/CaveWorldGenerator.swift` | ~801-802, ~811-865, ~867-877, ~1843-1860 | Move safety margin after template stamp for all biomes; use finalSpawnCell; radius 12; lava limit 7 |
| `Sources/SimulationCore/Session/ResidentSimulation.swift` | ~297, ~330 | Explosion-application parity only: hardness lookup via `MaterialBehavior`, `destroyChance` formula, conversion switch, chain depth limit. No `blastFlash`. |
| `docs/interfaces/cave-world-and-cave-run.md` | — | Document safetyRadius change and placement site impact |
| `docs/interfaces/snapshots-digest.md` | — | Record renderer-side aging, flash retention semantics, `digestVersion = 9` unchanged |
| `docs/interfaces/debris-particles.md` | — | Record renderer-side aging for blastFlash |

## 4. Risks & Mitigations

| Risk | Mitigation |
|---|---|
| BlastFlash lifetime leaks into simulation | `tick` only written in `applyExplosion`/`processPendingExplosions`/`advanceProjectiles`; never read by simulation; excluded from `digest()` and save codec |
| Renderer reads stale snapshot | Snapshot is value type; `blastFlash` copied; no mutation after publish |
| Safety margin too aggressive | Radius 12 with lava limit 7. Template footprint already carved empty; margin only clears dangerous materials outside footprint |
| Chained explosions in same tick get different ages | All explosions in same tick share `tick` value |
| Metal shader discards alpha | CPU compositing in `FixturePixels.rasterize` is mandatory; spec explicitly requires it |
| Re-rasterization determinism | Fade is pure function of presentation inputs; test with repeated rasterize of same snapshot |
| World gen changes all seeds | `safetyRadius` 6→12 changes every generated world → re-pin `WorldTests.swift:303` and re-run all world-gen tests |

## 5. Verification Plan

| Acceptance Criterion | Test / Check |
|---|---|
| Explosion visual ≥ 0.15 s (12 ticks) | `testBlastFlashLifetime`: asserts `BlastFlash.maxLifetimeTicks == 12` (~0.2s). `CaveRunTests.testGunpowderExplosionVisible`: advance ~11 idle ticks, assert non-empty flash + decreasing alpha. |
| Terrain destruction by material | `ExplosionPrimitiveTests.destroyChanceMatrix`: 8 materials × 3 powers (50, 100, 200), assert `destroyChance = max(0, min(100, power - hardness))` using blastRoll. `ExplosionPrimitiveTests.destructionRates1000Seeds` (SLOW TIER): 1000 seeds, measure destruction rates, assert tier ordering (soft > medium > hard). |
| Spawn safety | `CaveWorldGenTests.testTemplateSpawnSafety` (SLOW TIER): 100 seeds (1..100), CaveRun 256×128, advance 120 ticks no input, assert `health == 3` and `lastDamageCause != .explosion` on tick 0. Gated with `try skipUnlessSlowTier()`. |
| Digest exclusion | `testBlastFlashExcludedFromDigest` passes; snapshots differing in `blastFlash.tick` have equal digests. No `digestVersion` bump. |
| Re-rasterization determinism | Rasterize same snapshot twice → identical frames. |
| Existing replay test | `ExplosionPrimitiveTests.testDeterministicReplay` passes with new BlastFlash fields. |
| CPU compositing correctness | `testBlastFlashCpuComposite`: hand-composited expected pixel vs rasterize output at known age. |
| Shockwave ring | `testBlastFlashShockwaveRing`: assert ring pixels at age 1..3. |
| Fade deterministic | `testBlastFlashFadeDeterministic`: sim-published snapshots at ticks 0, 3, 6, 9, 11 after explosion; identical pixels at each age. |

## 6. Implementation Sequence

1. BlastFlash struct: add `maxLifetimeTicks`, `tick`, update init (required tick, canonical sort).
2. Simulation: add `lastBlastFlash`; pass `tick` when creating BlastFlash in `applyExplosion` and `processPendingExplosions`; `advanceProjectiles` returns cells; flash retention rule at end of `advance()`; keep `blastRoll`.
3. FixturePixels.rasterize: compute age, fade alpha, CPU composite flash + shockwave ring over existing pixels.
4. CaveWorldGenerator: move safety margin after template stamp for all biomes; use finalSpawnCell; radius 12; lava limit 7.
5. ResidentSimulation: explosion-application parity (hardness, destroyChance, conversions, chain depth).
6. Tests: add/update as listed in Verification Plan.
7. Docs: update cave-world-and-cave-run.md, snapshots-digest.md, debris-particles.md.
8. Run full suite: `swift test -c release`.

All changes are minimal, localized, and preserve determinism. DEBRIS_SPEC.md (particles-debris) is out of scope for this goal.