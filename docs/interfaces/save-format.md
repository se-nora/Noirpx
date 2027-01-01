# Save format

## Persistence and save format

### Scope: what a save contains

`SaveCodec` reads and writes two formats under the magic "NRSV": the run format
(version 11), which the app saves, and the legacy Cave Run format (version 3),
which `Simulation.encodedCaveRun` and `Simulation.loadCaveRun` use in tests. A
run save covers the state that determines the next `CaveRun.advance` result.
Both formats persist:

- `Simulation.seed`, `Simulation.tick` (the completed tick), and
  `Simulation.randomState`. The SplitMix64 state is required: without it, the
  next draws diverge even with an identical world.
- Every allocated chunk: its `ChunkPosition` and, for each nonempty cell, the
  `Material` and the `ThermalCellState` (`isBurning`, `burnElapsed`,
  `fireElapsed`, `steamDragPhase`, `temperature`, `latentHeat`, `turnCount`).
  Allocation is sparse: a chunk is allocated only while it holds a nonempty cell,
  and an empty cell has no entry and restores with zero thermal state.
- Every queued future command (`SimulationCommand`: tick, position, material,
  spell flag), including the per-tick enqueue order, because commands for one
  tick apply in that order and the last write wins.
- The completed tick's liquid flow field (`Simulation.chunkFlows`), because the
  digests of the next completed tick are hashed with it and a restored session
  reports it until then.
- Character `FixtureCharacter` state: `position`, `grounded`, and
  `verticalVelocity` and `verticalRemainder`, which determine later jumps and
  falls.

The run format also persists:

- Each nonempty cell's motion, `velocityYQ8` and `travelRemainderQ8`.
- The character's last landing impact and fall origin.
- Live debris and the queued material throws.
- `CaveRun` gameplay state: progression (health, gold, kills, level, biome,
  outcome, damage causes, excavation counters), perks, flask, wands and their
  runtime state, world metadata, creatures, player status, pickups, carried wand
  parts, and the sanctuary, creature-relations and boss encounter state.

Loading does not replay generation: cells, queued commands and gameplay state
come from the save. `CaveRun.restore` runs the world generator only to check the
saved world metadata (`SaveError.worldMetadataMismatch`).

Not saved, because it is presentation, host policy or transient session state
rather than authoritative state:

- Brush selection (`MaterialBrush`), camera and viewport geometry, drawable
  size, resize/orientation state, HUD and diagnostics contents (submitted FPS,
  rendered and allocated chunk counts), help/stats/scroll positions, textures
  and other GPU resources.
- `GameplayControls` / `GameplayInput` held keys, touch state, buffered jump
  presses, accessibility one-shots, window focus, and the scheduler's
  accumulator and time baseline. These live in the host and are consumed per
  tick.
- Live rigid bodies, in-flight spell projectiles, the `CraftingSession` and the
  spell-mix RNG state. They are absent after a load; the saved cells already
  reflect any terrain they carved.
- `CaveRun.kickReadyTick`, the tick from which the next `kick(facing:)` is
  accepted: a restored or loaded run starts it at 0 and can kick up to 14 ticks
  earlier than the original ("Kick" in [Cave world and Cave Run](cave-world-and-cave-run.md)).
- The character's jump buffer (`FixtureCharacter.jumpBuffer`, see
  [Character](character.md)): a restored run starts with it empty.
- The character's liquid carry
  (`FixtureCharacter.liquidRemainderXQ8`/`liquidRemainderYQ8`, see
  [Character](character.md)): a restored run starts both at 0, under 1 cell
  horizontally and under 1 quarter-cell vertically from the never-saved run.
- The host-supplied `activeChunks` region. It is derived from the camera each
  tick and passed into `advance`; it is an input to the next tick, not state.
  A resumed session reproduces the original only if the host supplies the same
  region on the same ticks (and the same per-tick inputs).
- App version, device, OS, file path, timestamps, and user-facing names. None is
  needed and any of them would make byte equality a poor test oracle.

A streamed run (`StreamedRun`) has its own format, "NRSW", described in
[Streamed run (NRSW)](#streamed-run-nrsw) below; neither codec accepts the
other's bytes.

### Ownership and module boundary

The codec is a stateless value type, `SaveCodec`, in
`Sources/SimulationCore/Persistence/SaveCodec.swift`, with `SaveError` in
`Sources/SimulationCore/Persistence/SaveError.swift`. It imports Foundation (used
to decode UTF-8 strings) and no Metal, SwiftUI, UIKit, AppKit, `Date` or file
APIs, and it reads no clock. It converts between run state (`CaveRun` and
`RunSaveState`, or the simulation parts of format 3) and `[UInt8]`; every byte is
written and read explicitly, without `withUnsafeBytes` or `MemoryLayout`
assumptions. `SimulationCore` keeps its rule of no UI, Metal, audio, platform
input, or wall-clock dependency.

Writing the bytes to disk belongs to the host/store layer, the `GamePersistence`
target with `Sources/GamePersistence/SaveStore.swift` and its `SaveStore` type.
That layer owns atomic write (temporary file plus rename), failure reporting,
backup/recovery policy, and choosing the application support location.
`SaveStore.load(slot:)` and `SaveStore.slotStatuses()` share one
header-and-sidecar validation, so a slot the picker lists as occupied passes the
same checks as a load. `slotStatuses()` returns `.empty`, `.occupied(metadata)`
or `.corrupted` for each of the three slots and reads only the 24-byte header,
the file size, and the sidecar: no payload, no digest. A damaged payload behind
a valid header and sidecar is still listed as occupied; the worker's decode
rejects it on load. After such a failed content load the host lists that slot as
corrupted while the slot file is unchanged: the host compares the file's
identity (device, inode, size, modification and status-change time), never its
bytes ([hud.md](hud.md), "Failed content").

`SaveStore.openPayload(slot:)` does the same prechecks, in the same order, as
`load(slot:)`, then opens the data file, reads at most its 24 header bytes,
validates the sidecar, and returns a `SlotPayloadOpening`: `.opened(SlotPayload)`,
`.empty`, or `.corrupted(error)`. It throws only for an invalid slot. The open
descriptor pins the inode, so a save that atomically replaces the slot afterwards
does not change the bytes the payload reads. `SlotPayload.readBytes()` reads the
whole file with a `pread` loop, once only (a second call fails with
`SlotPayloadReadError.alreadyRead`), and fails with `.changedDuringRead` when the
file's device, inode, size or modification time differ at the end of the read.
Both errors arrive wrapped in `SaveStoreError.readFailed`. The host calls
`openPayload` on the main thread, so every synchronous error is mapped there,
and hands the payload to the worker, which calls `readBytes()` off the main
thread; the main thread never reads a payload or compares payload bytes.
Adding a raw code to any saved enum other than creature kind, biome hazard kind
or material requires a `rulesVersion` bump or, for an enum only the canonical run
format persists (`CaveRun.DamageCause`), a format version bump, so the
load-failure classification stays valid.
A slot file of 4 GiB + 24 bytes or more returns `.corrupted(.corruptedSave)`
from `load(slot:)`, and `slotStatuses()` lists it as corrupted.

A slot holds either run kind in the same `slot_N.nrsv` file: a Cave Run
(`SaveCodec`, magic "NRSV") or a streamed run (`StreamedRunCodec`, magic
"NRSW", see [Streamed run (NRSW)](#streamed-run-nrsw)). The sidecar names the
kind in its `runKind` key, `"streamed"` for a streamed run; only a streamed
sidecar writes the key, and a sidecar without it is a Cave Run, so Cave
sidecars keep their bytes. A streamed sidecar's `runGold` is the run's gold
total and its `playTimeTicks` is the run's tick; its level is 0 and it has no
preview fields. Any other value of `runKind` fails the sidecar decode
(`.jsonDecodeFailed`), so the slot is corrupted.

The sidecar's optional `runIdentity` key (a UUID string) names the run the
slot holds; the host mints it and it is never part of the payload. It is
written only when the run has one, so sidecars without it keep their bytes and
decode with a `nil` identity. A value that is not a UUID fails the sidecar
decode (`.jsonDecodeFailed`), so the slot is corrupted.

The sidecar's optional `sanctuaryNextLevel` key (an integer) is the level the
run enters when it leaves the sanctuary it was saved in. It is written only for
a run saved in the sanctuary, so every other sidecar keeps its bytes and
decodes with `nil`; the slot card shows it in place of the level line
([hud.md](hud.md)). The slot metadata takes it from the run's sanctuary state
when it is built; the payload does not carry it.

The validation is per kind. The magic names the kind; any other magic is
`.corruptedSave`. The kind's size cap applies next, then the sidecar's
`runKind` must equal the kind the magic names, and its `formatVersion` must
equal header bytes 4-5 (both formats keep the version there). Only a Cave Run
has a declared payload length (header bytes 12-15) to cross-check; NRSW has
none, so its size check is the sidecar's `fileSize` alone. `SaveStore.save`
refuses, before it writes anything, bytes whose magic is not that of
`metadata.runKind` (`.corruptedSave`), bytes past that kind's cap
(`.oversizedData(count)`), and a count other than `metadata.fileSize`
(`.corruptedSave`), so it never writes a slot that `load` refuses.

Each kind has a size cap. A Cave Run's is `SaveStore.maximumDataFileBytes` =
16_777_240 bytes (the 24-byte header plus `SaveCodec.maximumPayloadBytes`,
16 MiB); a streamed run's is `SaveStore.maximumStreamedDataFileBytes` =
316_483_041 bytes (`StreamedRunCodec.maximumEncodedByteCount`). `SimulationCore`
tests pin both, because `GamePersistence` cannot import the codecs. A file past
the streamed cap could never decode as either kind, so it is
`.corrupted(.corruptedSave)` from its size alone: the check is the first one in
the shared validation, and `load(slot:)` reads the size without opening the
file. A file between the two caps can only be a streamed run: `load(slot:)`
reads its first 4 bytes and refuses it unless they are NRSW magic, before it
reads the rest.

`SaveStore.delete(slot:)` removes `slot_N.nrsv`, then `slot_N.meta.json`, then
the two leftover `.tmp` files (`slot_N.nrsv.tmp`, `slot_N.meta.json.tmp`), in
that order, and stops at the first failure. A missing file is not an error
(`fileNoSuchFile`, `fileReadNoSuchFile` and `ENOENT` are ignored); any other
failure throws `SaveStoreError.writeFailed`. The data file goes first, so a
partial deletion leaves a slot that reads `.empty`. An invalid slot throws
`SaveStoreError.invalidSlot`. `deleteCorrupted(slot:)` re-reads the slot and
calls `delete(slot:)` only when it is still `.corrupted`, returning `true`; for
an empty or occupied slot it returns `false` and touches nothing.

### Wire format

All multi-byte integers are little-endian regardless of host byte order, written
one byte at a time. Fixed widths: `u8`, `u16`, `u32`, `u64`, and signed `i32`
two's complement. A string is a u16 byte count followed by that many bytes of
UTF-8. `Int` never appears in the file; decode range-checks and converts. The
file is not compressed or encrypted, and encoding is a pure function of state.

Header, 24 bytes, shared by both formats:

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 4 | magic, ASCII `NRSV` = `0x4E 0x52 0x53 0x56` |
| 4 | 2 | format version: `11` run format, `3` legacy Cave Run |
| 6 | 2 | flags, defined per format version: format 3 defines none (`0`; nonzero is rejected), run format 11 defines bit 0 (a sanctuary block follows the pickup block), bit 1 (a perk block ends the sanctuary block), bit 2 (the sanctuary shop is one typed offer list), bit 3 (a creature-relations block follows the pickup and sanctuary blocks), bit 4 (the sanctuary shop was rerolled, one reroll byte ends the sanctuary block), bit 5 (a boss encounter block follows the creature-relations block) and bit 6 (a wand parts block ends the content); bits 1, 2 and 4 are valid only with the bits below them (bit 4 needs bits 0, 1 and 2), bits 3 and 6 with any of them and bit 5 with none of the sanctuary bits, so the accepted values are `0x0000`, `0x0001`, `0x0003`, `0x0007` and `0x0017`, each with or without `0x0008` and `0x0040`, plus `0x0020`, `0x0028`, `0x0060` and `0x0068`, and the encoder writes `0x0000`, `0x0007` or `0x0017`, with or without `0x0008` and `0x0040`, or `0x0020`, `0x0028`, `0x0060` or `0x0068` |
| 8 | 2 | rules version, `41`; format 3 writes `11` and its decoder accepts `11` or `41` |
| 10 | 2 | digest version, `24` |
| 12 | 4 | payload byte count u32, excluding the header |
| 16 | 8 | material digest u64 of the saved world (digest version 24) |

Both formats start their payload with these parts, in this order:

1. World: `seed` u64, `tick` u64, `randomState` u64.
2. Character: `x` i32, `y` i32, `grounded` u8 (0/1), `verticalVelocity` i32,
   `verticalRemainder` i32. The run format follows with
   `lastLandingImpactVelocity` i32, a fall-origin presence flag u8 and
   `fallStartY` i32.
3. Chunks: `chunkCount` u32, then the chunks in strictly increasing chunk `y`
   then `x` order. Each chunk is `x` i32, `y` i32, `cellCount` u32, then
   `cellCount` entries in strictly increasing row-major local index
   (`localY * 64 + localX`, local y increasing upward). Each entry is
   `localIndex` u32, `material` u8, `burning` u8 (0 or 1), `burnElapsed` u16,
   `fireElapsed` u16, `steamDragPhase` u16, `temperature` u16 and `latentHeat`
   u16 (two's-complement bit patterns of the signed fields; the pair must be the
   one the material has at its energy), `turnCount` u8 (below the material's turn
   limit: 3 for `slime`, 8 for `magicLiquid`, 1 for every other material), then
   in the run format only the two motion fields. The thermal field order matches
   the digest record order, which does not include `steamDragPhase`. A burning
   byte, turn count or temperature state out of range is `invalidCellEntry`; the
   encoder refuses such a state too.
4. Commands: `groupCount` u32, then one group per tick in strictly ascending tick
   order: `tick` u64, `count` u32, then `count` commands in enqueue order, each
   `x` i32, `y` i32, `material` u8 and a spell-command flag u8 (0/1).
5. Liquid flow field: the [liquid flow block](#liquid-flow-block).

Format 3 ends there. The run format goes on with the
[debris block](#debris-block), the material digest u64, the run-state block, the
blocks the flags select and the checksum
([Version 11: canonical run format](#version-11-canonical-run-format)).

Enum codes are fixed by the format rather than by Swift case order: outcome 0
playing, 1 died; the damage-cause codes are listed with the run format. Material
bytes are the raw identifiers 0-29; a cell entry may not use 0 because only
nonempty cells have entries. Commands may use 0 to erase.

Chunks are encoded sparsely because allocation is sparse: an entry costs 25 bytes
per nonempty cell in the run format and 17 in format 3. The decoder materializes
full 4,096-entry arrays, so the restored `Simulation` has the same layout as one
built by gameplay.

The material digest in the header is the persisted-state digest,
`SimulationSnapshot.digest` (FNV-1a, digest version 24) without transient rigid
bodies. It intentionally covers only the completed world, RNG state and liquid
flow field; it does not cover queued commands, live debris or gameplay state. It
detects accidental world corruption and mismatched version or layout, not
tampering with gameplay values.

### Validation, limits, and errors

Decode is all-or-nothing: `decodeRun` returns a complete `RunSaveState` or
throws, `CaveRun.restore` returns a complete `CaveRun` or throws, and
`Simulation.loadCaveRun` replaces the simulation only after the whole save
passes; no partially built state escapes. The encoders throw too: for the size
caps below, for cell, flow or debris state that cannot be saved, and for the
gameplay state the run format refuses.

Limits are fixed constants on `SaveCodec`:

- `maximumPayloadBytes = 16 * 1024 * 1024` (16 MiB)
- `maximumChunkCount = 1_024`
- `maximumCellEntryCount = 1_048_576` (total across chunks)
- `maximumCommandCount = 65_536` (tick groups, and total commands)
- `maximumCreatureCount = 2048`
- `maximumWandCount = 8`
- `maximumSpellSlots = 8`
- `maximumHazardCount = 256`

The counts exist to bound allocation before it happens, since Swift allocation
failure is not recoverable: decode checks each chunk's declared entry count
against the running total before it allocates that chunk's arrays, and the chunk
cap bounds how many arrays there are. The caps are threshold guesses and must be
revisited before saving larger worlds.

Decode enforces: header magic, exact format and digest versions, the rules
version (format 3 also accepts 11), only the flag bits the format defines,
`payloadByteCount == bytes.count - 24`, payload within the byte cap, every read
inside the payload, content that ends exactly where the payload does, canonical
chunk order with no duplicate positions, chunk coordinates in `-15_625...15_625`
on each axis, `cellCount` not above 4,096 (a chunk with no entry is accepted),
strictly increasing in-range local indices, nonempty known materials, `burning`
of 0 or 1, every reconstructed cell inside `Simulation.coordinateBounds` (this
rejects nonempty padding outside the world), strictly ascending command group
ticks greater than the completed tick, in-range command positions, known command
materials and a spell flag of 0 or 1. It recomputes `occupiedCount` per chunk and
the material digest; the digest must equal the header value. Thermal data is
preserved verbatim for any nonempty material, including materials that are not
currently flammable, because the simulation itself stores it. A saved string that
is not valid UTF-8 is rejected with `SaveError.invalidGameplayField` naming that
string's own field.

The character's `grounded` byte must be 0 or 1
(`.invalidGameplayField(.characterGrounded)`), its position inside
`Simulation.coordinateBounds` (`.characterPosition`), its vertical velocity in
-12...12, its vertical remainder in -3...3 and, in the run format, its last
landing impact in 0...12 (`.characterMotion`). The run format also rejects a
chunk count above one per 8 remaining bytes
(`SaveError.excessiveEmptyChunks`) and cell motion out of range.

```swift
public enum SaveCountField: Equatable, Sendable {
    case chunks, cellEntries, commands
    case creatures
    case wands
    case hazards
    case pickups
    case sanctuaryOffers
    case sanctuaryPerkOffers
    case creatureRelations
    case bossAdds
    case bossRewards
    case carriedParts
}

public enum SaveField: Equatable, Sendable {
    case characterPosition, characterGrounded, characterMotion, outcome, health, damageSource
    case biomeName
    case biomeHazardKind
    case wandCapacity, wandSlotCount, wandCastState
    case wandSlotBlueprintId
    case wandModifierQueue
    case perkType
    case creatureKind
    case creatureStatus
    case creatureBitePause
    case creatureSegments
    case creatureVelocity
    case creatureWand
    case playerStatus, playerStatusSource
    case nextPickupId
    case nextCreatureId
    case sanctuaryLevel
    case sanctuaryEnteredAtTick
    case sanctuaryGenerationSeed
    case sanctuaryOfferPrice
    case sanctuaryOfferId
    case sanctuaryOfferKind
    case sanctuaryOfferPayload
    case sanctuaryModifiers
    case sanctuaryPerkOffer
    case sanctuaryPerkOfferActive
    case sanctuaryPerkTaken
    case sanctuaryRerollIndex
    case creatureRelationCount
    case creatureRelationOrder
    case creatureRelationId
    case creatureRelationFlag
    case creatureRelationEmpty
    case creaturePackId
    case creatureLockedTargetId
    case bossSanctuary
    case bossArena
    case bossStatus
    case bossHealth
    case bossPosition
    case bossStage
    case bossStageTicks
    case bossPatternIndex
    case bossTarget
    case bossHitFlash
    case bossAddIds
    case bossRewardIds
    case bossDoor
    case wandPartType
    case wandPartTier
    case wandPartFlags
    case wandPartId
    case installedPartSlot
    case wandPartRecordFlag
    case wandPartsEmpty
}

public enum SavePickupField: Equatable, Sendable {
    case dropKind, goldAmount, flaskMaterial, flaskCells, position, remainingTicks
    case partType, partTier, partFlags, partId
    case idOrder
    case idNotBelowNextPickupId
}

public enum SaveError: Error, Equatable, Sendable {
    case truncatedInput(neededBytes: Int, availableBytes: Int)
    case badMagic
    case unknownFormatVersion(UInt16)
    case unsupportedRulesVersion(UInt16)
    case unsupportedDigestVersion(UInt16)
    case unsupportedFlags(UInt16)
    case payloadSizeMismatch(declaredBytes: Int, actualBytes: Int)
    case oversizedPayload(declaredBytes: Int, limitBytes: Int)
    case oversizedCount(field: SaveCountField, declared: Int, limit: Int)
    case chunkCountMismatch(declared: Int, decoded: Int)
    case duplicateChunk(ChunkPosition)
    case nonCanonicalChunkOrder(ChunkPosition)
    case nonCanonicalCommandOrder(previousTick: UInt64, nextTick: UInt64)
    case outOfRangeChunk(ChunkPosition)
    case outOfRangeCell(CellPosition)
    case unknownMaterial(UInt8)
    case invalidCellEntry(chunk: ChunkPosition, localIndex: UInt32)
    case invalidMotionState(chunk: ChunkPosition, localIndex: UInt32)
    case commandTickNotInFuture(tick: UInt64, completedTick: UInt64)
    case invalidCommandFlag(UInt8)
    case invalidGameplayField(SaveField)
    case digestMismatch(stored: UInt64, recomputed: UInt64)
    case payloadChecksumMismatch(stored: UInt64, recomputed: UInt64)
    case invalidChunkFlow(ChunkPosition)
    case invalidDebris(id: UInt64)

    case unsupportedWandCount(Int)
    case invalidBlueprintId(String)
    case worldMetadataMismatch
    case creatureKindUnknown(String)
    case biomeHazardKindUnknown(String)
    case malformedChunk

    case wandCountOutOfRange(count: Int, min: Int, max: Int)
    case levelOutOfRange(level: Int, min: Int)
    case worldHeightOutOfRange(height: Int, min: Int, max: Int)
    case worldWidthOutOfRange(width: Int, min: Int, max: Int)
    case worldDimensionProductOutOfRange(product: Int, max: Int)
    case duplicateCreatureIds(ids: [UInt64])
    case flaskCountOutOfRange(count: Int, min: Int, max: Int)
    case flaskEntryCountOutOfRange(count: Int, min: Int, max: Int)
    case flaskTotalCountOutOfRange(total: Int, capacity: Int)
    case wandNextSlotIndexOutOfRange(index: Int, capacity: Int)
    case wandActiveSlotIndexOutOfRange(index: Int, capacity: Int)
    case biomeHazardSizeOutOfRange(size: Int, min: Int, max: Int)
    case excessiveEmptyChunks(declared: Int, payloadBytes: Int)

    case invalidPickup(id: UInt64, field: SavePickupField)
    case duplicatePickupIds(ids: [UInt64])
}
```

`chunkCountMismatch` covers a chunk table that cannot yield exactly the declared
number of distinct chunks; per-entry damage uses the more specific cases. Error
payloads are values, not localized strings; hosts map them to their own
user-facing text. The pickup errors (`invalidPickup`, `duplicatePickupIds`) and
`payloadChecksumMismatch` (the
[run format](#version-11-canonical-run-format) only) are damaged content
(`RunLoadFailureKind.damagedContent`), and so is `invalidDebris(id:)`
([Debris block](#debris-block)).

### Determinism and compatibility policy

Three independent numbers appear in the header:

- **Format version** (11 for the run format, 3 for legacy Cave Run): the byte
  layout above. Any field, order, or encoding change bumps it. Each decoder
  supports exactly one version; unknown versions are rejected. Trailing bytes and
  unknown flags are rejected rather than skipped, so a format is deliberately not
  forward-compatible. Flags are defined per format version; a bit the version
  does not define is rejected as `unsupportedFlags`.
- **Rules version** (41): the deterministic ruleset. It must be bumped whenever
  the same seed, commands, and active region could produce a different state
  than under the previous rules (movement order, reaction order, thermal
  constants, RNG, material identifier reuse, character, world or creature
  behavior). A run save resumed under different rules is rejected instead of
  silently producing a different game. Format 3 writes `v3RulesVersion` (11) and
  accepts 11 or the current version.
- **Digest version** (24): the FNV-1a layout for `SimulationSnapshot` and the
  header's material digest. `SaveCodec.digestVersion` derives from
  `SimulationSnapshot.digestVersion`, so the header cannot drift from the hash.
  A change that only adds state to the digest without changing what any rule
  computes (recording the liquid flow field) bumps the digest version and not the rules version, and so
  does a change of generated chunk content alone (the biome structure rooms of roster-generated worlds).
  A change of generated creatures alone (rosters, the streamed spawn plan) bumps neither version, because
  creatures lie outside the snapshot digest (see
  [snapshots and digest](snapshots-digest.md#cave-run-session-digest-creatures-and-debris)). The exact
  digest-version check rejects every other version's file.

There is no migration. A migration is an explicit, tested transform from the old
decoded value to the current in-memory value; it is never a silent
reinterpretation of bytes. Because queued commands and gameplay state are outside
the digest, byte equality plus digest equality is not a checksum of the whole
file; it is a test oracle, not an integrity guarantee. The run format carries a
[whole-file checksum](#version-11-canonical-run-format); format 3 does not.

Same-device, same-build resume is guaranteed: for
the same run save bytes, same per-tick inputs, and same `activeChunks` region,
the decoded run re-encodes to identical bytes, has an equal snapshot and digest
at the resume tick, and the decoded simulation matches an unsaved control for
every following tick. A CaveRun restored from a save matches an unsaved control
that called `resetCreaturePathing()` at the save tick. Two restores of the same
save are identical. A run that kept its path state can differ once a creature is
chasing. The simulation uses integer-only arithmetic, but cross-device
determinism remains unverified in this project and must not be relied on for
saves, transfer between devices, or networking. A saved session is not a replay
log; it records no input history.

### Public API

```swift
/// Stateless value codec for the run format and the legacy Cave Run format.
public struct SaveCodec: Sendable {
    public static let headerByteCount = 24
    public static let v3FormatVersion: UInt16 = 3
    public static let v4FormatVersion: UInt16 = 4  // no encoder or decoder reads it
    public static let runFormatVersion: UInt16 = 11
    public static let rulesVersion: UInt16 = 41
    public static let v3RulesVersion: UInt16 = 11
    public static let digestVersion = UInt16(SimulationSnapshot.digestVersion)  // 24

    public static let maximumPayloadBytes = 16 * 1024 * 1024
    public static let maximumChunkCount = 1_024
    public static let maximumCellEntryCount = 1_048_576
    public static let maximumCommandCount = 65_536
    public static let maximumCreatureCount = 2048
    public static let maximumWandCount = 8
    public static let maximumSpellSlots = 8
    public static let maximumHazardCount = 256

    public init()

    /// Run format. The `CaveRun` overload writes zeroed wand runtimes.
    public func encodeRun(_ run: CaveRun) throws -> [UInt8]
    public func encodeRun(_ state: RunSaveState) throws -> [UInt8]
    public func decodeRun(_ bytes: [UInt8]) throws -> RunSaveState

    /// Legacy Cave Run format: a simulation and character, no gameplay state.
    public func encodeCaveRun(
        seed: UInt64, tick: UInt64, randomState: UInt64, digest: UInt64,
        chunks: [ChunkSnapshot], commands: [SimulationCommand],
        chunkFlows: [ChunkFlowVelocity], characterPosition: CellPosition,
        characterGrounded: Bool, characterVerticalVelocity: Int,
        characterVerticalRemainder: Int
    ) throws -> [UInt8]
    public func decodeCaveRun(_ bytes: [UInt8]) throws -> (
        seed: UInt64, tick: UInt64, randomState: UInt64, storedDigest: UInt64,
        chunks: [ChunkPosition: (cells: [Material], thermalStates: [ThermalCellState])],
        commands: [UInt64: [SimulationCommand]], chunkFlows: [ChunkFlowVelocity],
        character: (position: CellPosition, grounded: Bool, verticalVelocity: Int, verticalRemainder: Int)
    )
}
```

A run is saved through `CaveRun.makeSaveState(wandRuntime:)` and `encodeRun`, and
resumed through `decodeRun` and `CaveRun.restore(from:schedule:)`.
`decodeCaveRun` returns the stored digest without checking it;
`Simulation.loadCaveRun` builds the restored value, checks the digest and only
then replaces the simulation.

### Known limits and open questions

- The codec does no file I/O. Atomic write and failure reporting belong to
  `SaveStore`, and user-facing error text to the host.
- The material digest covers only the completed world, RNG state and liquid flow
  field. In format 3, which has no whole-file checksum, corruption confined to
  commands or character values that still passes range checks is not detected.
  Adding a checksum there is a format change.
- No format saves a `Simulation` without a character (the headless fixture).
  Whether a simulation-only archive is wanted is open.
- The 16 MiB payload and the chunk, cell and command caps are threshold guesses,
  not measurements. Larger worlds, or many saved runs, need size and memory
  measurements first.
- Mobile backgrounding, interruption, and low-storage behavior are unverified;
  so are cross-device resume and any future iCloud or transfer feature.

---

## Version 11: canonical run format

The canonical `encodeRun`/`decodeRun` format is v11 (`SaveCodec.runFormatVersion`)
with `rulesVersion = 41` and `digestVersion = 24`. A file is the 24-byte header,
the content (the blocks below) and an 8-byte checksum:

| Part | Size | Holds |
| --- | --- | --- |
| header | 24 | the [header fields](#wire-format) with format version `11`; the payload byte count covers content and checksum |
| content | payload byte count - 8 | world, commands, liquid flow, debris and run state blocks, then the blocks the flags select |
| checksum | 8 | u64, little-endian: FNV-1a 64 over every byte before it, header included |

`decodeRun` checks in this order, and parses no content before the checksum
holds: at least 24 bytes (`truncatedInput`), magic, format version, flags, rules
version, digest version, payload byte count against the file length
(`payloadSizeMismatch`) and against `maximumPayloadBytes` (`oversizedPayload`), a
payload of at least 8 bytes (`truncatedInput`), the checksum
(`payloadChecksumMismatch`), then the content, which must end exactly at the
checksum (`payloadSizeMismatch`).

The checksum covers the whole file, so it protects what the material digest does
not: commands, debris, character, progression, wands, creatures and every other
gameplay value. Each FNV-1a step is a bijection of the hash state, so a single changed
byte always changes the result; wider damage is missed only by a 64-bit
collision. It detects accidents, not forgery: anyone can recompute it.

A damaged slot is marked corrupted as follows. Damaged magic, format version or
size give `.corruptedSave` from `SaveStore`'s slot validation before any decode.
Damaged content, digest or checksum reaches the checksum, so the load fails as
damaged content and the slot is marked. Damaged flags, rules version or digest
version can fail a header check first, whose error is
`RunLoadFailureKind.notContent` and leaves the slot unmarked; a flags change to
another accepted value reaches the checksum and is marked.

Material identifiers run
0-29; the remains materials `corpse`, `bone` and `ash` (18-20) and the terrain
materials `topsoil`, `sandstone`, `denseRock`, `volcanicRock`, `permafrost`,
`coal`, `wood`, `metal` and `glass` (21-29) are ordinary cells and round-trip
with the chunks. The damage-cause codes (u8) are 0 none, 1 contact, 2 explosion,
3 fire, 4 lava, 5 acid, 6 fall damage, 7 fell below the limit, 8 falling ice,
9 creature projectile, 10 poison.

Player health is `healthThousandths`, a u32 in thousandths of a hit point, the
first field of the progression block: decode and `CaveRun.restore` reject values
above `CaveRun.maxHealthCeiling * 1000` (the `baseMaxHealth` pool plus the
max-health perk bonus) with `SaveError.invalidGameplayField(.health)`. A wand's
next slot is at most its capacity, and below it when the wand is idle: decode
and `CaveRun.restore` reject any other value with
`SaveError.wandNextSlotIndexOutOfRange`. Each
creature record holds no wand state, so a living creature with a wand (the
`hexmage`) cannot be saved: every encoder of a `CaveRun` (`makeSaveState`,
`encodedCaveRun`, `encodeRun`) throws
`SaveError.invalidGameplayField(.creatureWand)`, and `CaveRun.restore` rejects
a record whose species has a `wandConfig` and whose state is not dead with the
same error. A hardcore run's `makeSaveState` still returns nil first. Dead
casters save and restore like any other creature. No generated roster places
a caster, so play never reaches the refusal. Each
creature record holds an i32 `bitePauseRemaining` after
`attackCooldownRemaining`; `CaveRun.restore` rejects values outside
`0...bitePauseTicks` of the species with
`SaveError.invalidGameplayField(.creatureBitePause)`. It also rejects, with
`SaveError.invalidGameplayField(.creatureSegments)`, a worm (movement mode
`burrower`), dead or alive, that does not hold 1 to `segmentCount` segments, all
inside `Simulation.coordinateBounds`, and any other creature that holds a
segmented body; and, with `SaveError.invalidGameplayField(.creatureVelocity)`, a
velocity beyond `Creature.longestMove(of:)`, the body width in x and one cell in
y. Worm segments and
segmented bodies hold no damage value: bite and shot damage come from the
species catalog. The creature shots that have already hit the player and the
hurt-sound spacing are not saved (projectiles are not saved either), so both
start clean after a restore. Creature ids are unique and below the saved u64
`nextCreatureId`, as the run's allocator hands them out: `decodeRun` and
`CaveRun.restore` reject a repeated id with `SaveError.duplicateCreatureIds`
and an id at or above `nextCreatureId` with
`SaveError.invalidGameplayField(.nextCreatureId)`, so no restored or later
spawned creature shares an id with another (the chase path search needs them
distinct). The same error is thrown when `nextCreatureId` exceeds
`UInt64.max - RunSaveState.creatureIdHeadroom` (2^32), so the allocator cannot
wrap into ids already in use.

The character block ends with the fall origin: a u8 presence flag and an i32
cell Y (`fallStartY`; 0 when absent). It is present only while airborne, so a
run restored mid-fall charges the whole fall; anything else is rejected with
`SaveError.invalidGameplayField(.characterPosition)`. Each occupied-cell entry
holds its material and thermal fields, then signed Int32 `velocityYQ8` and
`travelRemainderQ8` (the entry layout is in [Wire format](#wire-format)). Empty
cells are omitted and therefore have zero motion on restore. The arrays are part
of the chunk snapshot and the saved-world digest. The legacy Cave Run v3 encoder
does not carry motion.

### Liquid flow block

Cave Run v3 and run v11 each store the completed tick's liquid
flow field (`SimulationSnapshot.chunkFlows`, see
[liquid flow velocity](liquid-flow-velocity.md)) as a block placed after the
command queue: u32 count, then per entry in strictly ascending (chunk y, chunk
x) order x i32, y i32, dx u16 and dy u16 (the `FlowVelocity` components'
two's-complement bit patterns, 12 bytes). In Cave Run v3 it ends the payload;
in run v11 the [debris block](#debris-block) and then the digest and run state
block follow it.

The digest in the header ends with the same flow block bytes the snapshot
digest ends with (`SimulationSnapshot.appendChunkFlows`), so a flow-only
difference changes the digest. Restoring a Simulation passes the saved field to
its restoring initializer, and the field stays published until the first
completed `advance`, after which the restored session matches a session that was
never saved, unless unsaved state was live (for example the character's liquid
carry).

Decode is fail-closed: a count the remaining bytes cannot hold throws
`SaveError.truncatedInput` before anything is read or allocated; entries out of
(y, x) order or repeated, a chunk coordinate beyond the save range, or a
component beyond `FlowVelocity.maximumMagnitudeQ8` (2,048) throw
`SaveError.invalidChunkFlow(ChunkPosition)`. Encode validates the same way.
The change adds no rules, so it leaves `rulesVersion` as it was; the exact
`digestVersion` check (24) rejects every file of another digest version with
`SaveError.unsupportedDigestVersion`, and no migration exists. The streamed run
format (NRSW version 12) stores the same field as its flows section, see
below.

The player's status block follows the u16 modifiers: seven
records in `CreatureStatus` raw-value order (0 burning to 6 berserk), 7 to 77
bytes in all. A record is a u8 presence flag (0 or 1) and, when present, the u8
status raw value (equal to the record's position), i32 `remainingTicks`
(`1...Int32.max`), the u8 `StatusSource` raw value and i32 potency
(`0...Int32.max`), little-endian. Decode rejects a bad flag, a mismatched or
unknown status and out-of-range values with
`SaveError.invalidGameplayField(.playerStatus)`, an unknown source with
`.invalidGameplayField(.playerStatusSource)` and a short block with
`SaveError.truncatedInput`. `encodeRun` and `CaveRun.restore` apply the same
range rule (`CaveRun.isValidPlayerStatus`) and fail with `.playerStatus`.

The content ends with the pickup block, then the sanctuary block when header
flag bit 0 is set ([Sanctuary block](#sanctuary-block)), then the
creature-relations block when header flag bit 3 is set
([Creature relations block](#creature-relations-block)), then the boss encounter
block when header flag bit 5 is set
([Boss encounter block](#boss-encounter-block)), then the wand parts block when
header flag bit 6 is set ([Wand parts block](#wand-parts-block)). The pickup
block is little-endian: a u32 `pickupCount`
(at most `CaveRun.maxLivePickups` = 24), one entry per pickup in array order,
then the u64 `nextPickupId`. An entry is the u64 id, a u8 drop kind (1 gold,
2 flask, 3 wand part), the drop (gold: i32 amount; flask: u8 material, i32
cells; wand part: as below), then i32 x, i32 y and i32 `remainingTicks`. A wand
part is u8 `partType`, u8 `tier`, the stat deltas (u8 capacity, u16 cast delay,
u16 recharge, u8 mana max, u8 mana regen, u8 spread, each the two's-complement
bit pattern of its signed value), u8 flags and the string `partId`. Decode
rejects a count above the limit with
`SaveError.oversizedCount(field: .pickups, ...)` before reading any entry, an
unknown material byte with `SaveError.unknownMaterial` and a short block with
`SaveError.truncatedInput`. `decodeRun`, `encodeRun` and `CaveRun.restore`
apply the same rules and report the first failure: `nextPickupId` is at least 1
(`.invalidGameplayField(.nextPickupId)`); each pickup, in array order, has a
known drop kind, a gold amount or flask cell count in `1...Int32.max`, a
collectible flask liquid, a wand part of a known type with tier at most 2, only
known flag bits and a `partId` of 1-64 UTF-8 bytes, a position inside the world
extents (inclusive) and `remainingTicks` in `1...PickupEntity.lifetimeTicks`
(`.invalidPickup(id:field:)`, the part fields being `.partType`, `.partTier`,
`.partFlags` and `.partId`); ids are unique (`.duplicatePickupIds`),
strictly ascending and below `nextPickupId` (`.invalidPickup` with `.idOrder`
or `.idNotBelowNextPickupId`).

`RunSaveState` holds the live pickups (`CaveRun.pickups`) and the next pickup
id, but no creature carried flask.
`CreatureSaveState` has no `carriedFlask` field: `CaveRun.restore` re-derives
it from the species for living creatures and sets it to `nil` for dead ones,
so a restored death cannot drop a flask twice. It holds the carried wand parts
(`CaveRun.carriedParts`) and each loadout wand's installed-part record
([Wand parts block](#wand-parts-block)), but no `CaveRun.materialPalette`: a
restored run starts with an empty palette.

Decode rejects other canonical run formats and rules rather than migrating
them: a format 10 save fails with `SaveError.unknownFormatVersion(10)`, and a save
at `rulesVersion` 40 or earlier fails with
`SaveError.unsupportedRulesVersion`. Version 30 is the creature relations:
creature factions, packs, provocation and target locks decide whom a creature
attacks, so the same seed, commands and region no longer reproduce a run
recorded under 29. Version 31 makes the phased material pass the only one:
every session moves its cells in four checkerboard phases with keyed draws, so
the same seed, commands and region no longer reproduce a run recorded under 30.
Version 32 is where lava spends heat boiling water: a quench costs the lava
3000 of its heat and hardens it only at 3000 or less, so the same seed, commands
and region no longer reproduce a run recorded under 31.
Version 33 is where debris lives until its material rests in an empty cell, so a
run with a blast no longer reproduces one recorded under 32.
Version 34 is where a fall into water or oil or onto sand throws material, so a
run with such a fall no longer reproduces one recorded under 33.
Version 35 is where run saves keep wand parts: a run saved at 34 holds neither
the carried parts nor the installed-part records, so it cannot resume as the
run that was saved.
Version 36 is where the nine terrain tier materials (IDs 21 to 29) and their
rules exist: the default biome bands generate them, so the same seed, commands
and region no longer reproduce a run recorded under 35.
Version 38 is where Cave Run caves have room for a 7x16 body: the same
seed generates another cave, so a run saved before it could not resume in the
world it was saved in.
Version 39 is where heat is energy: each cell stores a temperature and latent
heat, the heat exchange pass runs in every tick, reactions pay for what they
heat, and slime and magic liquid count their turns in `turnCount`, so the same
seed, commands and region no longer reproduce a run recorded under 38.
Version 40 is where the character is 7x16 cells: the body of an earlier save can
stand where the larger one does not fit, and the same inputs no longer reproduce
a run recorded under 39.
Version 41 is where the caves hold open liquid basins, and where magic liquid uses
itself up only on turns that transform a neighbor and rests against what it cannot
transform, such as glass or metal.
Motion is validated, never clamped:
empty/non-profile cells require zeroes; sand velocity is [-512, 0], water
[-768, 0], Steam [0, 1024], and remainders [-255, 255]. Invalid entries throw
`SaveError.invalidMotionState`. `steamDragPhase` is thermal save state and is
preserved verbatim; Steam movement does not consume it.

### Debris block

The canonical run format and the [streamed run format](#streamed-run-nrsw) store
every live [debris particle](debris-particles.md), flying, waiting and held, the
next debris id and the [material throws](debris-particles.md#material-throws)
queued for the next tick. The block is always present, also with no particle and
no throw. In run v11 it follows the liquid flow block; in NRSW it follows the flows section and
precedes the gold section. Cave Run v3 does not carry it.

| Field | Type |
| --- | --- |
| next debris id | u64 |
| particle count | u32, at most 576: `maxLiveDebris` = 512 explosion and `maxLiveThrownDebris` = 64 thrown particles |
| per particle, by strictly ascending id: | 32 bytes |
| id | u64 |
| material | u8 |
| position x, y; velocity x, y | i32 each, raw Q8 |
| gravity factor | u16 |
| `lifetimeTicks` (flying ticks left) | u16 |
| `age` (ticks flown) | u16 |
| origin | u8: 0 explosion, 1 thrown |
| throw count | u8, at most `maxQueuedMaterialThrows` = 4 |
| per queued throw, in queue order: | 26 bytes |
| cells: least x, least y, greatest x, greatest y (inclusive) | i32 each |
| impulse x, y | i32 each, raw Q8 |
| cell limit | u8 |
| matter | u8: 0 liquid, 1 sand |

The smallest block is 12 + 1 = 13 bytes, the largest
12 + 576 x 32 + 1 + 4 x 26 = 18,549 bytes.

Decode checks the count before it reads or allocates a particle: a count the
remaining bytes cannot hold is `SaveError.truncatedInput`
(`StreamedRunSaveError.truncated(.debris)` in NRSW), then a count above 576 is
`invalidDebris(id: 0)`. An unknown material byte is `unknownMaterial`. Every
other fault is `invalidDebris(id:)` with the id of the first bad particle, an
unknown origin byte included, or 0 for a next debris id of 0, for too many
particles of one origin and for every fault of a throw. Both error types have
the case. A valid block has:

- at most 512 explosion and at most 64 thrown particles
- ids of 1 or more, strictly ascending, all below the next debris id
- a known material that is neither empty nor indestructible, and the gravity
  factor 128; a thrown particle is water, oil or sand
- each particle either flying (`lifetimeTicks` 1 to 120, `age` = 120 -
  `lifetimeTicks`, velocity x within ±512 and y within ±15,872) or waiting
  (`lifetimeTicks` 0, `age` at most 120, zero velocity, position at its cell's
  origin)
- each particle's cell inside `Simulation.coordinateBounds` (run v11) or
  `StreamedWorld.worldChunks` (NRSW); the chunk need not be resident, because
  held debris waits there
- at most 4 throws, each with an ordered rectangle inside
  `Simulation.coordinateBounds` (in NRSW too, where it may reach past the world's
  chunks), sides of at most 64 cells, impulse x within ±384 and y 0 to 1,024, a
  cell limit of 1 to 64 and a known matter byte

Encode and `CaveRun.restore` apply the same rules (`DebrisState.firstInvalidId`).
The material digest does not cover the block; the run digests do
([debris words](snapshots-digest.md#debris-words)). A sealed region and the
search budget belong to one tick and are not saved.

### Sanctuary block

A run saved in the sanctuary between two levels carries the open shop, the free
perk choice and the tick it entered. Header flag bit 0
(`SaveCodec.sanctuaryBlockFlag`, `0x0001`) says the block follows the pickup
block; only the creature-relations and wand parts blocks can follow it. Header flag bit 1
(`SaveCodec.sanctuaryPerkChoiceFlag`, `0x0002`) says the block ends with the
perk fields. Header flag bit 2 (`SaveCodec.sanctuaryOfferListFlag`, `0x0004`)
says the shop is stored as one typed offer list; the codec always writes all
three bits together. Header flag bit 4 (`SaveCodec.sanctuaryRerollFlag`,
`0x0010`) says the visit's shop was rerolled; the codec writes it, with the
three bits below, only when the reroll is used, so a visit with an unused
reroll carries neither the flag nor the reroll byte.
A run saved on a level writes none of the sanctuary bits and no sanctuary block.
The block is
selected by a flag, not by a format version of its own: a build that does not
define the flag rejects a flagged file as `unsupportedFlags`
(`RunLoadFailureKind.notContent`) instead of misreading it, and unflagged saves
carry nothing for it.

Layout, little-endian, in file order (`SanctuarySaveState`):

| Field | Type | Meaning |
| --- | --- | --- |
| `level` | i32 | the level the run enters when it leaves: the saved `level` plus one |
| `enteredAtTick` | u64 | the run tick the sanctuary was entered at |
| `generationSeed` | u64 | the shop's generation seed: the run seed |
| offer count | u8 | `0...13` (`SanctuarySaveState.maximumOffers`, the shop's largest stock) |
| offers | per offer: u8 `kind`, i32 `price`, then the kind's payload | the offers still for sale, in shop order |
| perk offer count | u8 | `0...3` (`SanctuarySaveState.maximumPerkOffers`); present when header flag bit 1 is set |
| perk offers | u8 each | the free perks offered, as `PerkType.allCases` indices, in offer order |
| perk taken flag | u8 | `0` nothing taken yet, `1` the offer was taken |
| perk taken | when the flag is `1`: u8 | the taken perk, as a `PerkType.allCases` index |
| reroll index | u8, only when header flag bit 4 is set | `1`: the shop was rerolled; the offers above are the rerolled ones (`SanctuarySaveState.rerollIndex`; a missing flag reads as `0`, unused) |

An offer's `kind` is a `SanctuaryShopItem.Kind` raw value, and its payload
follows the price:

| `kind` | Item | Payload |
| --- | --- | --- |
| `0` | spell | string `blueprintId` (u16 byte count, UTF-8) |
| `1` | wand | u8 `ordinal`, then a wand entry |
| `2` | flask fill | u8 `ordinal`, u8 `material` (a `Material` raw value), u8 `cells` |
| `3` | perk | u8, a `PerkType.allCases` index |

The wand entry is the loadout's wand entry (capacity, active slot index, cast
delay, recharge time, mana max, mana regen, spread, slot count, then one
presence-flagged slot per capacity position), so a wand offer round-trips the
same bytes a loadout wand does. A wand's `manaRegenPerTick` is the perk-free
value; perks are reapplied on load. Only the faster-mana-regen perk changes it:
while that perk is active the save writes each wand's base regen
(`CaveRun.baseWandManaRegen`), and a restore boosts it once. An ordinal is the
offer's position among the offers of its kind the visit generated, so it stays
fixed when an earlier offer is bought. Offer ids are not stored. They derive on
load the way `SanctuaryShopGenerator` builds them (`SanctuaryOfferSaveState.offerId`):
`"spell:<blueprintId>"`, `"wand:<ordinal>"`, `"flask:<ordinal>"` and
`"perk:<PerkType.description>"`. `encodeRun` refuses
(`SaveError.invalidGameplayField(.sanctuaryOfferId)`) a live offer whose id does
not derive from its content, so no saved block depends on a stored id.

Decode reads the block in layout order and reports the first failure: an offer
count above 13 is `SaveError.oversizedCount(field: .sanctuaryOffers, ...)`,
checked before any offer is read; a `kind` byte that names no kind is
`.invalidGameplayField(.sanctuaryOfferKind)`; a flask fill's `material` byte
that names no material is `SaveError.unknownMaterial`; a perk index that names
no perk, in the shop or in the perk block, is `.invalidGameplayField(.perkType)`;
the wand entry's shape fails as a loadout wand's does (`.wandSlotCount`,
`.wandCapacity`, `SaveError.wandActiveSlotIndexOutOfRange`); a short block is
`SaveError.truncatedInput`. `RunSaveState.validateSanctuary` then checks the
decoded block, and `encodeRun` and `CaveRun.restore` call it too, so all three
apply the same rules in this order:

1. the run's modifiers hold neither hardcore nor no-sanctuary
   (`.invalidGameplayField(.sanctuaryModifiers)`);
2. `level` equals the run's level plus one (`.sanctuaryLevel`);
3. `enteredAtTick` is at most the run's tick (`.sanctuaryEnteredAtTick`);
4. `generationSeed` equals the run seed (`.sanctuaryGenerationSeed`);
5. at most 13 offers (`.oversizedCount`, `.sanctuaryOffers`);
6. the offers are grouped in kind order (spells, wands, flask fills, perks) and
   no kind holds more offers than the generator draws of it
   (`SanctuaryShopGenerator.maximumCount(of:)`: 5, 3, 2, 3)
   (`.sanctuaryOfferKind`);
7. no two offers share an id (`.sanctuaryOfferId`);
8. every price is in `0...Int32.max` (`.sanctuaryOfferPrice`);
9. each offer, in list order, holds a payload the generator can draw:
   - a spell's blueprint is in the catalog (`SaveError.invalidBlueprintId`);
   - a wand's ordinal is below 3 (`.sanctuaryOfferPayload`), its wand shape
     holds (capacity equals the slot count, capacity in `1...8`, active slot
     below capacity), every spell in its slots is in the catalog
     (`.invalidBlueprintId`) and it holds no installed-part record
     (`.sanctuaryOfferPayload`);
   - a flask fill's ordinal is below 2, its material is a collectible liquid
     (`Flask.isCollectible`) and its cells are in `1...16`
     (`.sanctuaryOfferPayload`);
   - a perk is not `craftAnywhere` and not one of the block's free perk offers
     (`.sanctuaryOfferPayload`), and not one of the run's active perks
     (`.sanctuaryPerkOfferActive`);
10. at most 3 perk offers (`.oversizedCount`, `.sanctuaryPerkOffers`; the
    reader checks it before any offer is read);
11. no two perk offers are the same perk (`.sanctuaryPerkOffer`);
12. while nothing is taken, no offered perk is already one of the run's active
    perks (`.sanctuaryPerkOfferActive`);
13. a taken perk is one of the offers and one of the run's active perks
    (`.sanctuaryPerkTaken`); a taken flag other than 0 or 1 is
    `.sanctuaryPerkTaken` too;
14. the reroll index is in `0...SanctuaryVisit.maximumRerollIndex` (1)
    (`.sanctuaryRerollIndex`); the decoder reads the flagged byte after the
    perk-taken fields and requires exactly `1` (a flagged `0`, which no
    writer produces, and any other value are `.sanctuaryRerollIndex` too).

None of these sanctuary errors is a new `SaveError` case, so every one of them
classifies as `RunLoadFailureKind.damagedContent`.

A block without bit 2 (flags `0x0001` or `0x0003`) stores the shop in the
spell-and-wand layout, which the decoder maps to the offer list: after
`generationSeed` come a u8 spell count (`0...5`, else `.oversizedCount`,
`.sanctuaryOffers`), that many spells (string `blueprintId`, i32 `price`), and
a u8 wand flag: `0` no wand, `1` a wand follows as u8 `index` (`0...5`, else
`.sanctuaryOfferPayload`), i32 `price` and a wand entry, any other value
`.sanctuaryOfferPayload`. The spells become spell offers in saved order and the
wand becomes the offer `wand:0`; the stored index is not kept. A block without
bit 1 (flags `0x0001`) has no perk fields: the decoder regenerates the choice
with `SanctuaryPerkChoice.generate` from the run seed, the run's level and the
run's active perks, which are the perks it held on entry; the choice is open.
The decoded block then passes the same checks, and re-encoding it writes flags
`0x0007` and the offer list.

`decodeRun` requires the content to end exactly where the last block the header
flags select ends, for every flag value: a byte left over before the checksum is
`SaveError.payloadSizeMismatch`.
Bits 3, 5 and 6 aside, any flag value other than `0x0000`, `0x0001`, `0x0003`,
`0x0007` and `0x0017` (so a sanctuary bit set without the bits below it, bit 4
without bits 0 to 2, and every bit above bit 6) is `SaveError.unsupportedFlags`,
and so is bit 5 with any sanctuary bit. A
build that does not define bit 4 refuses a rerolled sanctuary save the same way
(`RunLoadFailureKind.notContent`) instead of misreading it.

`CaveRun.restore` validates the block again, then regenerates the world
instead of reading it: a block makes `SanctuaryWorldGenerator` run with the raw
run seed (no per-level seed mixing) and the previous level, the saved `level`.
The saved `biomeName` must be `CaveRun.sanctuaryBiomeName` (`"sanctuary"`) and
the saved `fallLimit` must equal `CaveRun.sanctuaryFallLimit(for:)` of the
generated world; spawn and extents are compared as for a level. A mismatch is
`SaveError.worldMetadataMismatch`. A save without a block whose `biomeName` is
`"sanctuary"` is `.worldMetadataMismatch` too, since no cave level carries that
name. The restored run is `.inSanctuary` with the saved next level, the
`enteredAtTick` and a shop rebuilt from the block (the offers in saved order
with their derived ids, `generationSeed`) with the saved reroll index; the world's
chunks come from the save, not from the generator, which only supplies the
metadata to compare. `CaveRun.makeSaveState` returns the block for a run in the
sanctuary and `nil` for a hardcore run, which is never saved.

Known limit: `CaveRun.materialPalette` is not persisted, so a restored run, in
the sanctuary or not, starts with an empty palette;
`Goals/Todo/flask-only-liquid-inventory.md` owns it.

### Creature relations block

A creature's relations are three fields of `CreatureSaveState`: `packId` (the
creature that leads its pack), `provoked` (the player's hit turned it hostile)
and `lockedTargetId` (the creature it keeps fighting). They decide whom it
attacks, so a restored run needs them to continue as the saved run would have;
`provoked` and `lockedTargetId` also enter the session digest. Header flag bit 3
(`SaveCodec.creatureRelationsBlockFlag`, `0x0008`) says a block with the
creatures that hold any of them follows, after the sanctuary block if there is
one; only the [boss encounter block](#boss-encounter-block) and the
[wand parts block](#wand-parts-block) can follow it. A run in which no
creature holds relation state writes no block
and no flag, so its bytes are those of a save without the feature except for
the header's rules version. The bit is independent of the sanctuary bits 0 to
2 and 4: a save in the sanctuary with relation state writes `0x000F`, and with a
rerolled shop `0x001F`.

Layout, little-endian, in file order:

| Field | Type | Meaning |
|---|---|---|
| entry count | u32 | `1...` the saved creature count (`SaveCountField.creatureRelations`) |
| entry id | u64 | the creature; ids ascend strictly across entries |
| pack flag | u8 | `0` no pack, `1` a pack; then a u64 pack id when `1` |
| provoked | u8 | `0` or `1` |
| lock flag | u8 | `0` no lock, `1` a lock; then a u64 target id when `1` |

An entry holds at least one non-default field. `encodeRun` writes the entries
in ascending id order. `decodeRun` rejects the whole save as
`SaveError.invalidGameplayField` for an entry count of 0
(`.creatureRelationCount`), an id that is not above the previous one
(`.creatureRelationOrder`), an id that is not a saved creature
(`.creatureRelationId`), a pack, provoked or lock byte other than 0 or 1
(`.creatureRelationFlag`) and an entry with every field at its default
(`.creatureRelationEmpty`). An entry count above the saved creature count is
`SaveError.oversizedCount(field: .creatureRelations, ...)`, checked before any
entry is read. A short block is `SaveError.truncatedInput` and, with no boss or
wand parts block after it, a byte left after the last entry is
`SaveError.payloadSizeMismatch`, with or without the sanctuary block before it.

After the block, `encodeRun`, `decodeRun` and `CaveRun.restore` apply one rule
(`RunSaveState.validateCreatureRelations`): a `packId` is the id of a saved
creature, a leader that has died included, since a dead creature stays in the
array (`.creaturePackId`); a `lockedTargetId` is the id of a living saved
creature other than the holder (`.creatureLockedTargetId`). The creature pass
drops a lock on a dead target at the end of each tick, so a saved lock always
meets the rule. `CaveRun.restore` copies the three fields onto the restored
creatures. No session digest is saved: the whole-file checksum covers the block,
and the header's material digest covers only the world.

A streamed run (NRSW) saves no living creature, only the record of the planned
spawns already killed, so it carries no relation state: a resumed streamed run
rebuilds from the spawn plan the creatures that record does not hold, with no
pack, provocation or lock.

### Boss encounter block

Header flag bit 5 (`SaveCodec.bossEncounterBlockFlag`, `0x0020`) says a boss
encounter block (`RunSaveState.boss`, `BossSaveState`) follows the
creature-relations block if there is one; only the wand parts block can follow
it. A run without a boss writes no block and no flag. The bit is invalid with any sanctuary bit
(`SaveError.unsupportedFlags`), and encoding a state that holds both a boss and
a sanctuary throws `SaveError.invalidGameplayField(.bossSanctuary)`.

Layout, little-endian, in file order:

| Field | Type | Meaning |
|---|---|---|
| arena origin | i32, i32 | bottom-left world cell of the outer rect, x then y |
| mirrored | u8 | `0` or `1` |
| status | u8 | 0 dormant, 1 engaged, 2 defeated |
| health | u16 | `240` dormant, `1...240` engaged, `0` defeated |
| position | i32, i32 | bottom-left cell of the boss body |
| stage | u8 | 0 recover, 1 windup, 2 strike; 1 and 2 are followed by a u8 attack kind: 0 shard burst, 1 prism beam, 2 floor eruption, 3 summon |
| stage ticks | u8 | ticks left in the stage |
| pattern index | u8 | place in the phase's attack pattern |
| target flag | u8 | `0` or `1`; then the target cell (i32, i32) when `1` |
| hit flash ticks | u8 | ticks of hit flash left |
| add count | u8 | at most 3, then that many u64 creature ids |
| reward count | u8 | at most 2, then that many u64 pickup ids |

A short block is `SaveError.truncatedInput`, a byte left between it and the
checksum when no wand parts block follows is `SaveError.payloadSizeMismatch`, and an id count above its limit is
`SaveError.oversizedCount`, checked before any id is read.

`RunSaveState.validateBoss`, shared by encode, decode and `CaveRun.restore`,
rejects with `SaveError.invalidGameplayField` anything a run cannot hold between
two ticks: a level, size or modifier set without an arena, or an arena outside
the extents or off the exit band row (`.bossArena`); health that contradicts the
status (`.bossHealth`); a boss off its row or outside the interior
(`.bossPosition`); a pattern index, stage or stage tick count that does not fit
the phase and status (`.bossPatternIndex`, `.bossStage`, `.bossStageTicks`); a
target without an attack, outside the extents, or missing during one
(`.bossTarget`); a flash out of range (`.bossHitFlash`); add ids that are not
ascending saved creatures of an engaged boss (`.bossAddIds`); and reward ids
that are not ascending saved pickups of a defeated one (`.bossRewardIds`).
`CaveRun.restore` also rejects an engaged or defeated boss whose 36 door cells
are not all `.sanctuaryWall` (`.bossDoor`).

### Wand parts block

A run holds the core, grip and emitter parts the player carries
(`CaveRun.carriedParts`), and an assembled wand records which three it was built
from (`Wand.installedParts`). The record is part identity: the wand entry's
saved stats are what the wand has after a restore, and nothing derives them from
the record. Header flag bit 6 (`SaveCodec.wandPartsBlockFlag`, `0x0040`) says a
block with both ends the content. A run that carries no part and whose loadout
wands hold no record writes no block and no flag, so its bytes are those of a
save without the feature except for the header's rules version.

Layout, little-endian, in file order:

| Field | Type | Meaning |
|---|---|---|
| carried count | u32 | `0...CaveRun.maxCarriedParts` = 24 (`SaveCountField.carriedParts`) |
| carried parts | part entries | that many, in `carriedParts` order, duplicate ids included |
| record flag | u8 | for each loadout wand in saved order: `0` no record, `1` a record follows. The block holds no wand count of its own |
| record | three part entries | when the flag is `1`: core, grip, emitter |

A part entry is the pickup block's wand part without the drop kind: u8
`partType`, u8 `tier`, the stat deltas (u8 capacity, u16 cast delay, u16
recharge, u8 mana max, u8 mana regen, u8 spread, each the two's-complement bit
pattern of its signed value), u8 flags and the string `partId`.

`decodeRun` rejects a carried count above 24 as
`SaveError.oversizedCount(field: .carriedParts, ...)` before any entry is read,
a record flag other than 0 or 1 as
`SaveError.invalidGameplayField(.wandPartRecordFlag)`, an unknown `partType`
byte as `.invalidGameplayField(.wandPartType)` and a flagged block with no
carried part and no record as `.invalidGameplayField(.wandPartsEmpty)`. A short
block is `SaveError.truncatedInput` and a byte left after the last record flag
or record is `SaveError.payloadSizeMismatch`, as is a block whose flag bit is
clear.

`encodeRun`, `decodeRun` and `CaveRun.restore` apply one rule
(`RunSaveState.validateWandParts`): at most 24 carried parts (`.oversizedCount`,
`.carriedParts`); every carried and installed part has a tier of at most 2
(`.invalidGameplayField(.wandPartTier)`), only known flag bits
(`.wandPartFlags`) and a `partId` of 1-64 UTF-8 bytes (`.wandPartId`); and a
record's core, grip and emitter are parts of those types (`.installedPartSlot`).
Nothing is clamped or dropped. A sanctuary wand offer holds no record
(`.sanctuaryOfferPayload`).

A streamed run (NRSW) stores neither: it has no `CaveRun`, and its encoder
refuses a wand holding a record (`invalidWand(.installedParts)`).

## Streamed run (NRSW)

`StreamedRunCodec` encodes a `StreamedRun` to bytes in memory and decodes it
back. It is a separate format with its own magic ("NRSW") and version, so the
Cave codec ("NRSV") and it reject each other's bytes by magic, and
its errors are a separate type (`StreamedRunSaveError`, sections
`StreamedRunSaveSection`) so `SaveError` and its consumers stay as they are.
The app saves a streamed run to the same three slots as a Cave Run (see the
per-kind validation in [Ownership and module boundary](#ownership-and-module-boundary)).
The simulation worker encodes the run in full before the store touches the
slot, and a load restores it with a fresh camera tracker. A save that meets
brush or command work the codec cannot hold yet (`StreamedRunSaveError`
category `pendingWork`) leaves the slot as it was and reports "Save failed:
resume a moment, then retry"; on load the same errors mean damaged bytes.
The app never saves a dead run: the worker refuses it before encoding
(`RunSaveRefusal.died`, "Save failed: Run has ended") and leaves the slot as it
was, so a dead run never resumes in the app although the codec holds one.
A format, terrain, material or spell blueprint id the build does not know reads
as "save is from another game version", which includes a version-1 file (it has no vitals
section), a version-2 file (its vitals have no used sanctuaries and its
terrain has no sanctuary rooms), a version-3 file (it has no flows
section), a version-4 file (it has no wand section), a version-5 file (it
has no debris section), a version-6 file (it has no gold section), a
version-7 file (its debris section has no origins and no queued throws), a
version-8 file (its focus is clamped for a wider view), a version-9 file
(its thermal entries hold the old heat number and no temperature, latent heat
or turn count), a version-10 file (its character is 5 × 9 cells) and a
version-11 file (it has no killed section); such a
slot keeps its files and is not marked damaged. Any other
decode error, `invalidVitals` among them, reads as "save is damaged".

### Layout

Little-endian, version 12:

1. **header** (8 B): magic `4E 52 53 57`, `formatVersion` u16 = 12,
   `StreamedWorldGenerator.terrainVersion` u16 = 8.
2. **run** (37 B): seed u64, completed tick u64, random state u64, start tag
   u8 (0 spawn pad with parameter 0, 1 corridor with its depth, 2 gallery with
   its band) and parameter i32, focus x and y i32.
3. **character** (35 B): position x, y i32, grounded u8, vertical velocity
   i32, vertical remainder i32, last landing impact velocity i32, fall start
   flag u8 and y i32 (0 when absent), landed this tick u8, last landing fall
   distance i32, levitation energy i32.
4. **vitals** (8 B): health in thousandths u32, outcome u8 (0 playing, 1
   died), cause of death u8, last damage cause u8 and used sanctuaries u8
   (bit i set once sanctuary room i has healed the character). A cause is
   `PlayerVitals.DamageCause.saveCode`, the code table the canonical run
   format also writes (0 none, 1 contact, 2 explosion, 3 fire, 4 lava, 5
   acid, 6 fall damage, 7 fell below limit, 8 falling ice, 9 creature
   projectile, 10 poison).
5. **wand** (18 to 194 B): the run's one `WandController`, saved beside the
   run and outside the run section. The loadout's wand entry (the same
   `SaveCodec` entry the Cave Run format writes): capacity u8, active slot u8,
   cast delay ticks i32, recharge ticks i32, mana maximum u8, mana
   regeneration u8, spread degrees i32, slot count u8; then per slot a flag u8
   (0 empty, 1 filled) and, when filled, the blueprint id (length u16, then 1
   to 15 UTF-8 bytes of a `RecipeRegistry` id), remaining cooldown u16, a
   reserved 0 byte and a modifier-applied flag u8 (a filled slot is 7 bytes
   plus its id, an empty one 1). The current mana u8 follows the last slot. The
   longest section fills all 8 slots with the longest id (`gunpowder_blast`, 15
   bytes): 18 + 8 x (7 + 15) = 194 bytes
   (`StreamedRunCodec.maximumWandSectionByteCount`).
6. **commands**: count u32, then per queued command in queue order x i32, y
   i32, material u8, spell flag u8. Every queued command is for the next tick,
   so the tick is implied (saved tick + 1).
7. **brush** (the next tick's brush work): stroke count u32, then per queued
   stroke in queue order from x, from y, to x, to y i32, radius u8 and
   material u8 (18 B); then a blast flag u8 and, when it is 1, center x and y
   i32 and radius u8. A stroke's clip and character body and the blast's
   power are not written: the decoder rebuilds them by replaying the strokes
   and the blast through `StreamedRun.enqueuePaintStroke` and
   `enqueuePaintedBlast`.
8. **resident**: count u32, then per resident chunk in strictly ascending
   (y, x) order x i32, y i32, external-write flag u8 and kind u8: 0 means
   "the generated chunk", 1 means content follows. The encoder writes content
   when the chunk is flagged (even if its cells equal generation) or when its
   normalized content differs from `simulationChunkContent` in any plane; an
   emptied chunk is all-empty content.
9. **store**: bound u32, reverted count u64, count u32, then per stored chunk
   in storage order (oldest first) x i32, y i32 and content.
10. **flows** (`Simulation.chunkFlows`, the completed tick's liquid flow
   field): count u32, then per entry in strictly ascending (y, x) order x i32,
   y i32, dx u16 and dy u16 (the `FlowVelocity` components' two's-complement
   bit patterns, 12 B). Every entry is on a resident chunk.
11. **debris** (13 to 18,549 B): next debris id u64, count u32, then per
   particle 32 B in strictly ascending id order, then the queued throws (count
   u8, 26 B each), laid out as in the [debris block](#debris-block). A
   particle's chunk need not be resident.
12. **gold** (20 to 548 B): the run's gold total u64, next pickup id u64,
   pickup count u32, then per live drop 22 B in strictly ascending id order:
   id u64, amount u32, position x and y i32 and remaining ticks u16. Only gold
   drops exist in a streamed run, so no drop kind is written. A drop's chunk
   need not be resident.
13. **killed** (4 to 4,612 B), the killed record of
   [`StreamedCreatures`](world-streaming.md#lifecycle): count u32, then per
   killed planned spawn 9 B, oldest kill first: chunk x and y i32 and plan
   index u8. The order is saved because a full record forgets its oldest kill
   at the next one.

Content: 4,096 material bytes, then the thermal states that differ from the
cell's start state in its tile (count u16; index u16, burning u8, burn elapsed
u16, fire elapsed u16, steam drag phase u16, temperature u16, latent heat u16,
turn count u8) and the non-zero motion states (count u16; index u16, velocity
i32, remainder i32), each by strictly increasing index. The encoding is
canonical: residents and flows by (y, x), the store in storage order, commands,
strokes and throws in queue order, sparse entries by index, debris and gold
drops by id, killed spawns in kill order; no set or dictionary order reaches the bytes. The reader gives a
cell without a thermal entry its [start state](materials-reactions.md#heat) at
the ambient temperature the seed gives its tile, so lava at 1100 °C or ice at
-20 °C costs nothing and a cell at 20 °C in a level of -5 °C is written.

### Measured size

`Tests/SimulationCoreTests/StreamedSaveHeavyDigBenchmark.swift` encodes, decodes
and reads back a heavily dug streamed run. It runs only with the environment
variable `NOIRPX_BENCHMARK=1` (which `scripts/checks.sh --full` sets). Setup:
seed `0x5717_EA3D_0000_0021`, focus x 8192, chunk columns 127...129, rows -1 to
-512 dug, so 3 wide by 512 deep = 1,536 dug chunks.

| Figure | Value |
|---|---|
| Encoded bytes | 6,417,111 |
| Bytes per dug chunk | 4,177.8 |
| Encode, median of 3 | 32.2 ms |
| Decode, median of 3 (2 decode workers, fixed) | 30.1 ms |
| Slot read through `SlotPayload.readBytes()`, median of 3 | 0.7 ms |

Measured on an Apple silicon development machine, Release build, warm file
cache. The decode worker count is a fixed benchmark setting (2), not read from
the machine; the app's streamed-run load decodes on
`SimulationWorker.hostPhasedWorkerCount` workers, which is 2 when the device has
at least 2 active processors and 1 otherwise. These are not iPhone evidence. The encoded size is about 2.0% of
`maximumEncodedByteCount` (316,483,041 bytes), and each dug chunk costs roughly
4.2 KB. The figures leave out the wand, debris, gold and killed sections, which
add at most 194, 18,549, 548 and 4,612 bytes.

### Limits and errors

Decode throws one distinct error per fault and builds nothing until every
byte has been read and checked; no input reaches a trap (integers are read as
`Int(Int32)` or checked before conversion, and every count is checked against
its limit and the remaining bytes before anything is allocated).

| Check | Limit | Error |
|---|---|---|
| Workers | `1...SimulationSchedule.maximumWorkerCount` contains `decode(_:workers:)`'s `workers`, checked before any byte | `SimulationError.invalidWorkerCount` |
| Input length | `maximumEncodedByteCount` = 316,483,041 (every section at its limit) | `oversizedInput` |
| Any read past the end | | `truncated(section)` |
| Magic, version, terrain | NRSW, 12, `terrainVersion` | `badMagic`, `unknownFormatVersion`, `terrainVersionMismatch` |
| Start | known tag, start position computable | `invalidStart` |
| Focus | inside `StreamedWorld.worldCells`; equal to `StreamedRun.focus(forCameraCenter:)` of the character | `focusOutsideWorld`, `focusMismatch` |
| Character body | every cell of the 7 × 16 body within `Simulation.coordinateBounds` (±1,000,000) | `characterOutOfBounds` |
| Character fields | bools 0/1; velocity −12…12; remainder −3…3; impact 0…12; fall distance 0…2 × coordinate limit; levitation 0…max; fall start only while airborne, within coordinate bounds | `invalidCharacterField(field)` |
| Vitals | outcome 0/1 and known cause codes; health 0…100,000; causes among the run's (`StreamedRun.damageCauses`: lava, acid, fire, fall damage, contact, explosion, creature projectile); died exactly at health 0; a cause of death only when dead, equal to the last damage cause; a last damage cause exactly when below full health; used sanctuaries only in bits 0…6 (one per room) | `invalidVitals(field)` |
| Wand | capacity `1...8`; slot count equal to capacity; active slot below capacity; cast delay, recharge and spread `0...Int32.max`; slot and modifier flags 0/1; reserved byte 0; blueprint id length `1...15` and the id in `RecipeRegistry`; cooldown at most the blueprint's; current mana at most the maximum | `invalidWand(field)` (`capacity`, `slotCount`, `activeSlot`, `stats`, `slotFlag`, `blueprintId`, `reservedByte`, `modifierFlag`, `cooldown`, `manaCurrent`), `unknownBlueprintId` |
| Commands | count ≤ 65,536; spell flag 0/1; saved tick below `UInt64.max`; cell in a resident chunk | `commandCountAboveLimit`, `invalidCommand`, `commandNotResident` |
| Brush strokes | count ≤ 65,536; radius 1…128; both ends within `Simulation.coordinateBounds`; span ≤ 4,096 cells per axis; known material | `paintStrokeCountAboveLimit`, `invalidBrush`, `unknownMaterial` |
| Brush cost | summed `brushCost` = (\|dx\| + 2r − 1)(\|dy\| + 2r − 1) of the strokes ≤ 2,097,152 | `brushCostAboveLimit(cost)` |
| Blast | flag 0/1; radius 1…128; center within `Simulation.coordinateBounds`; center in a resident chunk | `invalidBrush`, `commandNotResident` |
| Brush tick | no stroke or blast when the saved tick is `UInt64.max` | `invalidBrush` |
| Dead run | no queued command, stroke, blast or material throw | `invalidVitals(.queuedWrites)` |
| Resident set | count ≤ 1,024 and within the shipped ceilings (16 generation chunks, 4,194,304 cells); inside `worldChunks`; strictly ascending; the whole simulated window of the focus resident | `residentAboveCeiling`, `chunkOutsideWorld`, `duplicateChunk`, `nonCanonicalChunkOrder`, `simulatedRegionNotResident` |
| Resident entry | flag 0/1, kind 0/1, a flagged chunk has content | `malformedChunk` |
| Content | known materials; indices strictly increasing below 4,096; thermal and motion entries only on occupied cells, a thermal entry unlike the cell's start state, a motion entry non-zero, burning 0/1, turn count below the material's limit, temperature and latent heat the pair the material has at its energy, motion within the material's profile | `unknownMaterial`, `malformedChunk`, `invalidThermalState`, `invalidMotionState` |
| Store | bound = `shippedBound`; reverted count ≤ `Int64.max`; count ≤ bound; inside `worldChunks`; no position twice in the store or also resident | `storeBoundMismatch`, `invalidRevertedCount`, `storedCountAboveBound`, `chunkOutsideWorld`, `duplicateChunk` |
| Flows | count entries fit in the remaining bytes; strictly ascending (y, x); each on a resident chunk; dx and dy within ±2,048 (`FlowVelocity.maximumMagnitudeQ8`) | `truncated(.flows)`, `invalidChunkFlow` |
| Debris | count entries fit in the remaining bytes; count ≤ 576 (512 explosion, 64 thrown); known material and origin; the rules of the [debris block](#debris-block), each particle's cell inside `worldChunks`; at most 4 valid throws | `truncated(.debris)`, `unknownMaterial`, `invalidDebris(id:)` |
| Gold | total ≤ `Int64.max`; next pickup id at least 1 and above every drop's id; count entries fit in the remaining bytes; count ≤ 24 (`CaveRun.maxLivePickups`); ids at least 1 and strictly ascending; amount at least 1; position inside `StreamedWorld.worldCells`; remaining ticks `1...1800` (`PickupEntity.lifetimeTicks`). A dead run may hold a total and drops | `truncated(.gold)`, `invalidGold(field)` (`total`, `nextPickupId`, `pickupCount`, `pickupOrder`, `amount`, `position`, `remainingTicks`) |
| Killed | count ≤ 512 (`StreamedCreatures.maxKilledSpawns`) and its entries fit in the remaining bytes; chunk inside `StreamedWorld.worldChunks`; plan index below `StreamedWorldGenerator.maxCreatureSpawnsPerChunk` = 2; no spawn twice | `truncated(.killed)`, `invalidKilledSpawns(field)` (`count`, `chunk`, `planIndex`, `duplicate`) |
| After the killed record | no byte left | `trailingBytes` |
| Restore | any error of the restore hooks (unreachable after the checks above) | `restoreFailed` |

**Encode implies decode.** Whatever encodes decodes to an equal run. Encoder
and decoder call the same checks (`StreamedRunSaveLimits`); every decode limit
is either at least as wide as a live run can reach (focus and camera clamp,
body bounds, character ranges, residency within the 324-chunk footprint and 16
generation chunks of priority residency (see
[world streaming](world-streaming.md), Ceilings), the simulated window
resident between steps, store count at most the bound after `apply` reverts,
normalized content, brush radius and blast center as the brush API accepts
them) or the encoder throws the same error rather than writing bytes the
decoder refuses: more than 65,536 queued commands or strokes (painting has no
per-tick cap), a stroke span or summed brush cost above its limit, a turn
count at or above its material's limit, a temperature and latent heat its
material cannot have, a motion state outside its profile, and a store whose bound is not the shipped one.
The encoder also throws for state the save does not hold:
`invalidBrush` for a queued explosion (including a creature blast, for the
one tick it is queued) and for brush work the brush API would
not rebuild (work for a tick other than the next, a stroke whose clip is not
the simulated region or whose body is not the character's, a blast at another
power or origin), and `invalidCharacterField(.id)` or `(.perks)` for a
character id other than 1 or perks other than the defaults. The vitals checks
hold every state the run's damage rules reach (a dead run's writers refuse
every write, so it never queues one); the encoder throws `invalidVitals` for
any other, such as health set past the maximum by a test hook. It throws
`missingWand` when the caller passes no wand controller, `invalidWand(.perks)`
for perk values other than none, `invalidWand(.manaPool)` for a mana pool whose
maximum or regeneration differs from the wand's (a restore rebuilds the pool
from the wand), `invalidWand(.stats)`, `(.capacity)`, `(.slotCount)`,
`(.activeSlot)` or `(.cooldown)` for a wand the format cannot hold,
`invalidWand(.installedParts)` for a wand holding an installed-part record,
`unknownBlueprintId` for a slot spell outside the registry,
`invalidGold(field)` for gold the Gold row above rejects, a drop that is not
gold or an amount above `UInt32.max` (`invalidGold(.amount)`), and
`invalidKilledSpawns(field)` for a killed record the Killed row above rejects.

Decode holds the input for the whole parse: the worst case is the 316,483,041-byte
input plus the 168 MiB store it rebuilds.

### Saved, derived and dropped

- **Saved:** seed, tick, random state, start, focus; the resident chunk set,
  each chunk's external-write flag and the content of every flagged or changed
  one; the queued commands; the next tick's brush strokes and painted blast;
  the character's position, grounded, vertical velocity and remainder,
  landing impact velocity, fall start, landed-this-tick, landing fall distance
  and levitation energy; the vitals (health, outcome, cause of death and last
  damage cause) and the used sanctuary rooms; the wand loadout (capacity,
  active slot, cast delay, recharge, mana maximum, regeneration, spread, and
  per slot the blueprint id, remaining cooldown and modifier flag) and the
  current mana; the store's chunks, storage
  order, bound and reverted count; the liquid flow field, published until the
  first step after the restore; every live debris particle and the next debris
  id, so debris ids continue after a resume; the queued material
  throws; the run's gold total, every live gold drop with its amount, position and remaining ticks, and the next pickup
  id, so a collected drop is not paid again; the killed record of the creature
  population in kill order, so a killed planned creature stays dead and does
  not pay again.
- **Derived on restore:** the generator, the spawn (from the start), a fresh
  pre-generator, the shipped install budget and ceilings; the simulation's
  world rect, phased schedule on the worker count the caller passes to
  `decode(_:workers:)`, chunk tables and slots, occupancy and acting counts,
  and dirty rects (every restored chunk starts fully dirty); each stroke's
  clip and character body and the blast's power, rebuilt by the brush API;
  the published snapshot and an empty last step report; character id 1 and
  default perks; the world's `ownerBody` (the character's body), which
  the next step sets before the world ticks; each wand spell's blueprint,
  resolved from `RecipeRegistry` by its saved id; the living creatures: the
  population starts with none, and the first step populates every eligible
  chunk from the plan, without the spawns in the killed record and those near
  the character ([world streaming](world-streaming.md), "Restore"). The
  residency inputs are not run state: the caller's camera supplies them on
  every step after the restore as before it.
- **Dropped:** in-flight projectiles, rigid bodies, entity commands,
  last-explosion and blast-flash state, projectile paths, audio playback,
  contact candidates, fire cadence and scheduling scratch (per-chunk touched
  and moved stamps); the rest of the creature population (`StreamedCreatures`:
  creatures, next creature id, spawn identities, populated chunks, death
  ticks and creature tick counters). A successful encode never holds a
  queued creature blast, since a queued explosion is refused. Saving with a projectile in flight succeeds and the
  restored run has none
  (`StreamedRunCodecTests/testSaveWithProjectileInFlightDropsIt`). Projectile and
  body ids restart at 1, so `castSpell` returns different ids after a resume; ids enter
  neither the digest nor the encoding. A queued explosion is not dropped: the
  encoder refuses the run (`invalidBrush`). The wand's cast state, next slot
  index, modifier queue, pending aim offsets and cast events are not saved,
  and its random stream is reseeded from the run's seed as wand 0, so a cast in
  flight restarts idle at slot 0 and the wand's cast stream after Continue can
  differ from an uninterrupted run. The wand's perks are not saved (the
  encoder refuses any). The replay header carries no wand state either: a
  replay recorded from a resumed run starts from the seed's starting wand.

Full dirty rects after a restore change nothing. The phased pass builds an
acting chunk's work from the acting cells of each tile at phase start and
ignores its dirty rect, so both runs visit the same acting cells; a non-acting
chunk holds only non-acting materials, so the wider rect only adds cells whose
step changes nothing.

### Resume claim

A run saved between steps while none of the dropped state listed above is live,
decoded on any worker count and advanced with the same inputs and a fresh
camera, matches the run that was never saved, wand included (the wand's slots,
cooldowns and mana tick on as in the uninterrupted wand,
`StreamedRunWandSaveTests/testResumeWithEditedWandMatchesUninterruptedRun`): equal per-step installs,
evictions, digest, vitals and `stateDigest`, and equal final digest,
character, focus, resident set, store and encoding
(`StreamedRunSaveResumeTests/testResumeMatchesUninterruptedRun`:
one worker uninterrupted, four after the decode, saved while a chunk is
stored, a flagged and an unflagged-but-changed chunk are resident, priority
installs are pending, the character is airborne with spent levitation, and a
paint, a brush stroke and a painted blast are queued). A hurt run and a dead
run resume the same way (`StreamedRunVitalsTests/testDamagedLivingRunRoundTrips`,
`testDeadRunResumes`). Lost state is only the dropped list above.

The creature population counts as live once any creature has spawned or the
simulated region holds a planned spawn. Once a creature has spawned, the
restore still keeps vitals, character, killed record, snapshot digest and
encoding, and rebuilds creatures from the plan, without the killed spawns and
those near the character;
`stateDigest` differs, as it includes the population
(`StreamedCreaturesTests/testCreatureDamagedRunRoundTrips`,
`testRestoreDropsCreaturesAndRepopulatesFromPlan`). Before any creature has
spawned, the restore keeps the saved state exactly, `stateDigest` included.

The decoder requires the simulated window, not the whole priority residency.
A save of a run whose priority steps the Visibility guarantee covers (see
[world streaming](world-streaming.md), Visibility) holds that run's resident
set, so the steps after a restore keep the protected set resident as the
uninterrupted run does. A hand-edited file that holds less decodes but carries
no guarantee: its next `advance` can throw `activeRegionNotResident`, and a
`stream` or priority `recenter` catches it up.

### Version bumps

`formatVersion` changes with any layout or meaning change of these bytes. A
longer longest blueprint id in `RecipeRegistry` changes the wand section's
largest size and so `maximumEncodedByteCount`, which is part of the format
contract: it bumps the format version
(`StreamedRunWandSaveTests/testMaximumBlueprintIdByteCountValue` pins it).
`StreamedWorldGenerator.terrainVersion` changes with any change to
`simulationChunkContent` output (kind 0 entries regenerate on load, so old
saves would silently restore different terrain); the generator fingerprint
test (`StreamedWorldGeneratorFingerprintTests`) is re-pinned with it. Decode
rejects other versions and never migrates.
