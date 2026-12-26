---
id: wand-part-save-codec
title: Save codec round-trips carried parts + assembled wand part identity
status: inprogress
priority: 42
complexity: 5
track: noita
depends: [wand-part-types-and-stats, wand-part-loot-drops, wand-sanctuary-assemble-ui]
blocked-by: []
areas: [persistence-core]
runner: claude
group: wand-component-assembly
---

## Why

Saves must persist wand parts so that reloading a save produces the same wand (same parts + seed → identical digest). Currently WandSaveState stores only stats and spell slots, not part identity. Without part persistence, assembled wands lose their component identity on reload.

## Scope

**WandPartSaveState (SimulationCore/Persistence/):**
- `WandPartSaveState`: `partType: WandPartType`, `statDeltas: WandStatDeltas`, `flags: WandPartFlags`, `partId: String`
- New top-level array in v5 save: `carriedParts: [WandPartSaveState]` (parts in player inventory, not yet assembled)

**WandSaveState extension:**
- Add `partIds: [String?]` (exactly 3 slots: [coreId?, gripId?, emitterId?]) to track which parts are assembled into this wand
- Preserves part identity for replay verification

**SaveCodec v5 changes:**
- Encode/decode `carriedParts` array
- Encode/decode `WandSaveState.partIds`
- Bump `rulesVersion` to 15
- Bump `digestVersion` (SimulationSnapshot.digestVersion) because wand part identity affects digest

**Tests:**
- SaveCodec round-trip test: wand with parts + carried parts → decode → identical state
- Digest equality: same parts + seed → identical digest across save/load
- SaveFormatValidationTests updated for new rulesVersion/digestVersion
- Replay test: save → load → assemble different parts → different digest

## Acceptance

- `WandPartSaveState` defined and serializable
- `carriedParts` array in save format
- `WandSaveState.partIds` (3 slots: core, grip, emitter)
- Save/load round-trip preserves parts: `decode(encode(state)) == state`
- DigestVersion and rulesVersion bumped appropriately
- All tests pass: `swift test --parallel -c release`

## Non-Goals

- Runtime part state at cast time (wand stats already capture part effects)
- Part inventory persistence outside wand save state (carriedParts covers it)

## Note from wand-part-types-and-stats

The codec must encode `WandPart.SaveState` in full, including `tier` and the `WandPartType` raw byte (the sketch above omits both).

## Note from wand-part-loot-drops

- Wand part pickups on the ground are already saved (pickup drop kind 3 in
  `SaveCodec`). What remains is `CaveRun.carriedParts` (at most
  `maxCarriedParts`, carried across levels, currently lost on reload) and the
  part ids.
- The rules version is already past the "15" in Scope; take a fresh one.
- Flip the test that pins a restored run to an empty `carriedParts`.

## Note from wand-sanctuary-assemble-ui

Assembly does not record the installed parts on a wand, so there is nothing for
`WandSaveState.partIds` to read yet: add that record here. Save enough to
rebuild each installed part, not only its id; `wand-part-swap-installed` hands a
replaced part back to the carried parts.
