# Technical Spec: SaveCodec v4 — encode/decode full CaveRun state

## SPEC
Implement SaveCodec v4 to encode and decode the complete CaveRun session state (world + character + wands + creatures + hazards + perks + flask + progression) into a new `RunSaveState` struct. This enables pause/resume with perfect deterministic fidelity. The v4 format bumps `v2FormatVersion=4`, `rulesVersion=12`, adds a run-state block after the existing commands section in the payload, and introduces `WandRuntimeState` on `WandController` with save/restore methods. All new types must be `Sendable` + `Equatable`.

---

## DESIGN

### Wire Format v4 (NRSV header + payload)
Header (24 bytes) unchanged: `NRSV` magic + `formatVersion=4` (u16) + `flags=0` (u16) + `rulesVersion=12` (u16) + `digestVersion=18` (u16) + `payloadByteCount` (u32) + `storedDigest` (u64).

Payload layout (canonical order, all integers little-endian):
1. **Simulation header**: `seed: u64`, `tick: u64`, `randomState: u64`
2. **Character**: `x: i32`, `y: i32`, `grounded: u8`, `verticalVelocity: i32`, `verticalRemainder: i32`, `lastLandingImpactVelocity: i32`
3. **Chunks**: `chunkCount: u32` → per chunk: `x: i32`, `y: i32`, `cellCount: u32` → per cell: `localIndex: u32`, `material: u8`, `heat: u16`, `isBurning: u8`, `burnElapsed: u16`, `fireElapsed: u16`, `steamDragPhase: u16`
4. **Commands**: `tickGroupCount: u32` → per group: `tick: u64`, `cmdCount: u32` → per cmd: `x: i32`, `y: i32`, `material: u8`, `isSpellCommand: u8`
5. **Run-state block (v4 addition)**:
   - **Progression**: `health: u8`, `runGold: u32`, `runKills: u32`, `level: i32`, `biomeNameLen: u16`, `biomeName: bytes`, `outcome: u8` (0=playing, 1=died), `causeOfDeath: u8` (0=none + DamageCause raw), `lastDamageCause: u8`, `runStartTick: u64`, `damageProtectionTimer: i32`, `fallLimit: i32`, `nextCreatureId: u64`, `maxGlobalExcavations: i32`, `globalExcavatedCells: i32`, `wormExcavationCount: u32` → per entry: `creatureId: u64`, `count: i32`
   - **Perks**: `activePerkCount: u32` → per perk: `type: u8` (PerkType.allCases order)
   - **Flask**: `capacity: i32`, `contentCount: u32` → per content: `material: u8`, `count: i32` (ordered by material.rawValue)
   - **Wands (loadout)**: `wandCount: u32` (cap 8) → per wand: `capacity: u8`, `activeSlotIndex: u8`, `castDelayTicks: i32`, `rechargeTimeTicks: i32`, `manaMax: u8`, `manaRegenPerTick: u8`, `spreadDegrees: i32`, `slotCount: u8` (==capacity) → per slot: `hasSpell: u8`; if 1: `blueprintIdLen: u16`, `blueprintId: bytes`, `cooldownRemaining: u16`, `manaReserved: u8`, `modifierApplied: u8`
   - **WandRuntime (parallel)**: `wandCount: u32` (must match loadout count) → per wand: `manaCurrent: u8`, `cooldownCount: u8` → per slot: `cooldownRemaining: u16`, `castState: u8` (0=idle, 1=casting + `spellIndex: u8` + `delayRemaining: i32`, 2=recharging + `remaining: i32`), `nextSlotIndex: i32`, `rngState: u64`, `modifierQueueCount: u32` → per mod: `blueprintIdLen: u16`, `blueprintId: bytes`, `pendingAimCount: u32` → per aim: `x: i32`, `y: i32`
   - **WorldMeta**: `worldWidth: i32`, `worldHeight: i32`, `worldSpawnX: i32`, `worldSpawnY: i32`, `worldExtentsMinX: i32`, `worldExtentsMinY: i32`, `worldExtentsMaxX: i32`, `worldExtentsMaxY: i32`
   - **Creatures**: `creatureCount: u32` (cap 2048) → per creature: `id: u64`, `kindLen: u16`, `kind: bytes`, `position.x: i32`, `position.y: i32`, `stateLen: u16`, `state: bytes`, `direction: i32`, `health: i32`, `phase: i32`, `stateTicks: i32`, `damageCooldown: i32`, `armor: i32`, `statuses: 7 slots` → per slot: `hasEffect: u8`; if 1: `status: u8`, `remainingTicks: i32`, `source: u8`, `potency: i32`, `lastDamageSource: u8` (0=none + DamageSource raw), `hitFlashTicksRemaining: i32`, `diedThisTick: u8`, `movementPhase: i32`, `attackCooldownRemaining: i32`, `windUpRemaining: i32`, `windUpTargetPresent: u8`; if 1: `x: i32`, `y: i32`, `chargeDirectionPresent: u8`; if 1: `chargeDirection: i32`, `segmentedBodyPresent: u8`; if 1: `segmentCount: u32` → per seg: `x: i32`, `y: i32`, `contactDamage: i32`, `segmentContactDamage: i32`, `velocityX: i32`, `velocityY: i32`
   - **BiomeHazards**: `hazardCount: u32` (cap 256) → per hazard: `id: u64`, `kindLen: u16`, `kind: bytes`, `position.x: i32`, `position.y: i32`, `sizeX: i32`, `sizeY: i32`, `fallSpeed: i32`, `landed: u8`, `stepAccumulator: i32`, `damage: i32`
   - **nextHazardId**: `u64`

### RunSaveState struct
Mirrors the wire format field-by-field. All nested types implement `Equatable` + `Sendable`. Canonical traversal orders are enforced in both encode and decode:
- Chunks: sort by `(y, x)` ascending
- Cells within chunk: `localIndex` ascending
- Commands: `tick` ascending, then enqueue order within tick
- Perks: sorted by `PerkType.description` (== `allCases` order)
- Flask contents: sorted by `material.rawValue`
- Wands: array order (index 0 = active, 1 = secondary)
- Creatures: by `id` ascending
- Hazards: by `id` ascending

### WandRuntimeState struct (on WandController)
```swift
public struct WandRuntimeState: Equatable, Sendable {
    public var manaCurrent: UInt8
    public var cooldowns: [UInt16]              // per-slot cooldownRemaining, parallel to wand.slots
    public var castState: CastState
    public var nextSlotIndex: Int
    public var rngState: UInt64                 // SplitMix64.state
    public var modifierQueue: [String]          // blueprint ids
    public var pendingAimOffsets: [CellPosition]
}
```
Add to `WandController`:
- `public var runtimeState: WandRuntimeState` (computed from mutable fields)
- `public mutating func saveRuntimeState() -> WandRuntimeState`
- `public mutating func restoreRuntimeState(_ state: WandRuntimeState)`

### New SaveError cases
```swift
case unsupportedWandCount(Int)
case invalidBlueprintId(String)
case worldMetadataMismatch
case creatureKindUnknown(String)
case biomeHazardKindUnknown(String)
case oversizedCreatureCount(declared: Int, limit: Int)
case oversizedWandCount(declared: Int, limit: Int)
case oversizedHazardCount(declared: Int, limit: Int)
```
Add size-cap constants to SaveCodec:
```swift
public static let maximumCreatureCount = 2048
public static let maximumWandCount = 8
public static let maximumSpellSlots = 8
public static let maximumHazardCount = 256
```

### Size Cap Checks (decode, before allocation)
- `creatureCount > maximumCreatureCount` → `SaveError.oversizedCreatureCount`
- `wandCount > maximumWandCount` → `SaveError.oversizedWandCount`
- `hazardCount > maximumHazardCount` → `SaveError.oversizedHazardCount`
- Per-wand `slotCount > maximumSpellSlots` → `SaveError.oversizedWandCount`
- Blueprint ID string length > 255 → `SaveError.invalidBlueprintId`
- Creature kind string not in `Creature.Kind.allCases` → `SaveError.creatureKindUnknown`
- BiomeHazard kind not in `BiomeHazard.Kind.allCases` → `SaveError.biomeHazardKindUnknown`
- World metadata (width/height/spawn/extents) doesn't match decoded chunks → `SaveError.worldMetadataMismatch`

---

## DATA FLOW

### encodeRun(_ run: CaveRun) throws -> [UInt8]
1. Build `RunSaveState` from `run` (extract all session fields, wand controllers' runtime state, creatures, hazards, perks, flask, world metadata from `run.world`).
2. Validate size caps on creatures, wands, hazards.
3. Encode header + payload using canonical orders.
4. Compute `SimulationSnapshot.digest` from chunks (unchanged logic).
5. Return header + payload bytes.

### decodeRun(_ bytes: [UInt8]) throws -> RunSaveState
1. Validate 24-byte header (magic, formatVersion=4, flags=0, rulesVersion=12, digestVersion=18).
2. Read payload with bounds checks.
3. Decode simulation header, character, chunks, commands (reuse existing v2 logic).
4. Decode run-state block sequentially.
5. Verify `storedDigest` matches recomputed digest from decoded chunks.
6. Return fully-populated `RunSaveState`.

### Hook into existing SaveCodec
- Add `encodeRun(_ run: CaveRun) throws -> [UInt8]`
- Add `decodeRun(_ bytes: [UInt8]) throws -> RunSaveState`
- Keep `encodeCaveRun`/`decodeCaveRun` for v3 (deferred to save-v4-backward-compat).

---

## CONTRACT IMPACT
- `v2FormatVersion = 4` (was 3)
- `rulesVersion = 12` (was 11) — documented as "session state now part of canonical payload order affecting digest order"
- `digestVersion = 18` unchanged (world state unchanged)
- Header format identical; only payload extended after commands
- New file: `RunSaveState.swift`
- New type: `WandRuntimeState` in `WandController.swift`
- New `SaveError` cases in `SaveError.swift`
- New size-cap constants in `SaveCodec.swift`

---

## FILE MAP
| Path | Action |
|------|--------|
| `Sources/SimulationCore/Persistence/RunSaveState.swift` | **New** — wire-format mirror struct |
| `Sources/SimulationCore/Persistence/SaveCodec.swift` | **Modify** — bump versions, add `encodeRun`/`decodeRun`, size caps |
| `Sources/SimulationCore/Persistence/SaveError.swift` | **Modify** — new error cases |
| `Sources/SimulationCore/Spells/WandController.swift` | **Modify** — add `WandRuntimeState`, save/restore methods |
| `Tests/SimulationCoreTests/SaveCodecTests.swift` | **Modify** — add 4 v4 unit tests |

---

## BOUNDARY BEHAVIOR
| Condition | Behavior |
|-----------|----------|
| Input bytes < 24 | `truncatedInput` |
| Bad magic | `badMagic` |
| formatVersion != 4 | `unknownFormatVersion` |
| flags != 0 | `unsupportedFlags` |
| rulesVersion != 12 | `unsupportedRulesVersion` |
| digestVersion != 18 | `unsupportedDigestVersion` |
| payloadByteCount mismatch | `payloadSizeMismatch` |
| payload > maximumPayloadBytes | `oversizedPayload` |
| Any count > cap | respective `oversized*Count` |
| Duplicate chunk position | `duplicateChunk` |
| Non-canonical chunk order | `nonCanonicalChunkOrder` |
| Chunk out of coordinate bounds | `outOfRangeChunk` |
| Cell localIndex >= chunkSize² | `invalidCellEntry` |
| Non-canonical cell order | `invalidCellEntry` |
| Unknown material rawValue | `unknownMaterial` |
| Command tick <= completed tick | `commandTickNotInFuture` |
| Non-canonical command tick order | `nonCanonicalCommandOrder` |
| Invalid command flag | `invalidCommandFlag` |
| Digest mismatch | `digestMismatch` |
| Sanctuary active on encode | `sanctuaryActive` (from run.sanctuaryState) |
| Invalid gameplay field | `invalidGameplayField` |
| Blueprint ID not found in catalog | `invalidBlueprintId` (or skip — defer to integration) |
| Creature kind unknown | `creatureKindUnknown` |
| BiomeHazard kind unknown | `biomeHazardKindUnknown` |
| World metadata mismatch | `worldMetadataMismatch` |

**v3 fallback**: Deferred to `save-v4-backward-compat`. `decodeRun` only accepts v4.

---

## DETERMINISM RISKS
1. **Traversal order drift**: Any mismatch between encode/decode canonical orders breaks digest equality. Must share sort logic or use identical inline sorts.
2. **SplitMix64 state**: `WandRuntimeState.rngState` must capture `SplitMix64.state` exactly; per-wand RNG stream must match on replay.
3. **String encoding**: Blueprint IDs, creature kinds, hazard kinds, biomeName — must use fixed-length prefix + UTF8 bytes, no null terminators. Lengths as u16.
4. **Creature movementStepper**: Not serialized; reconstructed from `kind` on restore. `movementStepper` is `any CreatureMovementStepper` protocol; equality ignores it (already implemented).
5. **StatusSlots**: 7 fixed slots iterated by `CreatureStatus.allCases` order (rawValue). Already `Equatable`.
6. **SanctuaryShopOffer.wand**: Contains `Wand` with `Spell?` slots containing `ProjectileBlueprint` — blueprint IDs must match catalog.

---

## PERFORMANCE RISKS
1. **Allocation caps**: All count fields validated *before* any array allocation to prevent OOM on malicious saves.
2. **Chunk/creature/wand/hazard counts**: Caps at 1024/2048/8/256 respectively; typical runs well below.
3. **COW chunk reuse**: `encodeRun` reads from `SimulationSnapshot.fullChunks` (already sorted); no extra copies.
4. **String allocations**: Blueprint IDs and kind strings are small; pooling not needed for first pass.

---

## VERIFICATION PLAN (unit tests only, no integration)
| Test | Acceptance Criterion |
|------|----------------------|
| `testV4EncodeVersion` | `v2FormatVersion == 4`, `rulesVersion == 12` in header |
| `testV4RoundTripSimulationOnly` | seed, tick, randomState, chunks, commands, character round-trip |
| `testV4RoundTripFullRunState` | creatures, wands (cooldowns, mana, RNG, modifierQueue, pendingAim), flask, perks, gold, level, hazards, worldMeta, progression round-trip (field-by-field `RunSaveState` equality) |
| `testV4EncodeDeterministic` | Two `encodeRun` calls on same `RunSaveState` produce identical byte arrays |
| `testV4SizeCaps` | Oversized creatures (>2048), wands (>8), hazards (>256) throw before allocation |
| `testV4WandRuntimeRoundTrip` | `WandController.saveRuntimeState()` → `restoreRuntimeState()` preserves all fields |
| `testV4SaveErrorCases` | New `SaveError` cases thrown on malformed v4 input |
| Regression | All existing `SaveCodecTests` pass (`swift test --parallel -c release`) |

---

## ROLLBACK
1. Revert `SaveCodec.swift` to `v2FormatVersion=3`, `rulesVersion=11`, remove `encodeRun`/`decodeRun`, remove size caps.
2. Delete `RunSaveState.swift`.
3. Revert `WandController.swift`: remove `WandRuntimeState`, `saveRuntimeState`, `restoreRuntimeState`.
4. Revert `SaveError.swift`: remove new cases.
5. Revert `SaveCodecTests.swift`: remove 4 new test methods.

---

## BLOCKING QUESTIONS
**None.** All design decisions resolved in this spec.