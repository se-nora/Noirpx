---
id: wand-part-types-and-stats
title: Wand part types (core/grip/emitter) and deterministic stat composition
status: inprogress
priority: 26
complexity: 4
track: noita
depends: [wand-casting-core]
blocked-by: []
areas: [spell-system]
runner: claude
group: wand-component-assembly
---

## Why

Noita wands are assembled from parts (core, grip, emitter) where each part contributes to wand stats (capacity, cast delay, recharge time, mana, spread). Noirpx wands currently have stats as flat fields with no part composition. Adding part types with stat contributions is the foundation for the build-craft loop.

## Scope

**Core types in SimulationCore/Spells/:**
- `WandPartType` enum: `core`, `grip`, `emitter`
- `WandPart` struct: `partType: WandPartType`, `tier: UInt8` (0-2 for common/rare/legendary), `statDeltas: WandStatDeltas`, `flags: WandPartFlags`, `partId: String` (stable ID for save/replay)
- `WandStatDeltas` struct: additive stat deltas (capacityDelta: Int8, castDelayDelta: Int16, rechargeDelta: Int16, manaMaxDelta: Int8, manaRegenDelta: Int8, spreadDelta: Int8)
- `WandPartFlags` OptionSet: `.alwaysCast`, `.manaFree`, `.noSpread`, `.chainCast` (extensible for future modifiers)
- Deterministic stat contribution tables per type×tier (pure functions, no RNG)
- `WandPart.SaveState` for serialization (type, tier, statDeltas, flags, partId)
- `composeWand(parts: [WandPart], baseSeed: UInt64) -> Wand` — pure, deterministic function

**Stat contribution design:**
- Core primarily affects capacity and mana
- Grip primarily affects cast delay and recharge time
- Emitter primarily affects spread and mana regen
- Tiers multiply base contributions (tier 0 = 1×, tier 1 = 1.5×, tier 2 = 2×, rounded)
- Seed-derived variance (±10% on numeric stats, using SplitMix64 from baseSeed + partId.hash)

**Tests:**
- Unit tests verifying stat contributions per type×tier
- Determinism test: same parts + seed → identical Wand (bit-identical stats)
- Different parts → measurably different stats (capacity, recharge, spread differ)
- Boundary tests: tier clamping, capacity limits (1-8)

## Acceptance

- `WandPartType`, `WandPart`, `WandStatDeltas`, `WandPartFlags`, `WandPart.SaveState` defined in SimulationCore
- `composeWand(parts: [WandPart], baseSeed: UInt64) -> Wand` deterministic and tested
- Stat contributions per type×tier are documented and tested
- `WandPart.SaveState` is `Equatable, Sendable`
- All tests pass: `swift test --parallel -c release`

## Non-Goals

- Procedural part textures or visuals
- Part drop logic (belongs to wand-part-loot-drops)
- Sanctuary UI for assembly (belongs to wand-sanctuary-assemble-ui)
- Save codec integration (belongs to wand-part-save-codec)

## Result

Delivered in `Sources/SimulationCore/Spells/`: `WandPartType` (core/grip/emitter), `WandPartFlags`, `WandStatDeltas`, `WandPart` with nested `WandPart.SaveState` (Equatable, Sendable), the `WandPartStats` type x tier table, and `WandComposer.composeWand`, a deterministic composition with seeded +-10% variance (FNV-1a64 of the partId feeding SplitMix64, never the simulation RNG). The wand-part section of `docs/interfaces/spells-crafting.md` documents the contracts. `composeWand` is the static `WandComposer.composeWand` because `scripts/simcore-layout.sh` forbids column-0 free functions.

Evidence: code review APPROVE (opus). Tester PASS: WandPartTests 14 passed, WandTests 20 passed, WandFactoryTests 5 passed; `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0 (xctest 2592 passed 40 skipped, swift-testing 31 passed, simcore-layout PASS, warning gates PASS).

Showcase scenario exempt: the new types are not wired into gameplay yet. No UI catalog entry (no screens). `QA skipped: no visual areas or paths touched (area spell-system; diff touches no AppleHost/, Noirpx.xcodeproj/, Sources/GamePresentation/ or .metal), reviewer APPROVE and tester PASS give per-criterion evidence`.

Not verified: app launch and Debug launch (not applicable, no host change); the full suite (`merge-goal.sh` runs it).
