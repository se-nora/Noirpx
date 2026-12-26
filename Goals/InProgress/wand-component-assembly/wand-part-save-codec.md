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

## Result

Every run save made before this version (rules 34 or earlier, Beacon Run v1
saves included) is now rejected. There is no migration.

Run saves now keep the carried wand parts and the three parts each assembled
wand was built from, so both survive a reload.

Differences from the goal text:

- The record is `Wand.installedParts`, three full `WandPart.SaveState` values.
  There is no `partIds` list and no separate `WandPartSaveState` type.
- It is stored in an optional block behind header flag 0x0040, after the boss
  encounter block, in run save format 10 (not "v5"). `rulesVersion` is 35, not
  15.
- `digestVersion` stays 23: the record is folded into `sessionDigest`, not into
  `SimulationSnapshot.digest`.
- Tests ran through `scripts/checks.sh`, not a named
  `SaveFormatValidationTests` suite or `swift test --parallel -c release`.

Limits:

- A streamed run stores neither carried nor installed parts, and its encoder
  refuses a wand that holds a record.
- `sessionDigest` does not fold `carriedParts`, so a matching digest says nothing
  about them. Equality tests cover them.
- The assembly seed is not saved, so the record cannot reproduce the wand's
  stats after leaving the sanctuary. The saved stats are authoritative.
- A restored wand has no `Wand.flags`: the record keeps each installed part's
  flags, but restore does not rebuild the wand's union of them
  (`wand-part-flag-drops`).
- A part id that is not UTF-8 is rejected, but the error names `.coursePosition`
  (`save-string-error-field`).

Save fixture re-recorded for the rules bump: byte count and session digest
unchanged, byte hash moved with the version bump.

No showcase scenario: this is persistence only, and scenarios neither save nor
load. The `wand-part-flags` scenario's fingerprint was re-recorded: its wand
comes from the assembly planner, so it now holds a record that `sessionDigest`
folds. With that fold disabled every committed fingerprint matched.

Evidence, after rebasing onto main at 56dff39cb: code review approved, and
`scripts/checks.sh --quick` passed on the reviewed commit (4977 XCTest passed,
55 skipped, 0 failures, 65 swift-testing passed, package build with no new
warnings). An earlier run with `NOIRPX_WARNING_GATE=1` also built the macOS and
iOS Simulator apps with no new warnings.

QA skipped: persistence only, no app-host, UI or rendering path in the diff, and
the review and test results cover each acceptance criterion.

Not verified: any run of the app since the rebase, what the app shows for a
rejected rules-34 save, the installed record as a player sees it (no screen
shows it), and anything on a physical device.
