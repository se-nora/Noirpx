---
id: wand-part-replay-tests
title: Deterministic replay tests proving part assembly changes cast behavior
status: inprogress
priority: 36
complexity: 4
track: noita
depends: [wand-part-save-codec]
blocked-by: []
areas: [spell-system, sim-engine]
runner: claude
group: wand-component-assembly
---

## Why

The acceptance criteria for wand-component-assembly require measurable proof that assembling different parts changes cast behavior (e.g., capacity or recharge differs between two assemblies) and that save/load round-trips preserve this. This goal adds the focused deterministic replay tests that verify both.

## Scope

**SimulationCoreTests additions:**
- `WandPartAssemblyReplayTests.swift` with:
  - `testSamePartsSameSeedIdenticalWand()`: two identical part sets + same seed → bit-identical Wand stats
  - `testDifferentPartsDifferentStats()`: two different part sets (core A vs core B) → measurably different capacity/recharge/spread
  - `testAssemblyChangesCastBehavior()`: compose wand A (parts X,Y,Z) vs wand B (parts A,B,C) → simulate 10 casts each → different spell sequences / timing / mana usage
  - `testSaveLoadRoundTripPreservesParts()`: assemble wand with parts → save → load → verify `Wand.installedParts` (three full `WandPart.SaveState`) matches → identical stats (recomposing with `run.seed` reproduces them only while still in that sanctuary; leaving it changes the seed)
  - `testCarriedPartsPersisted()`: carry loose parts → save → load → carriedParts array identical

**Test vectors:**
- Fixture: 3 core parts (different tiers), 3 grip parts, 3 emitter parts
- Fixed seeds: 0x1234, 0x5678, 0x9ABC
- Deterministic replay: simulate 100 ticks per test case, compare digests

**GamePresentationTests additions:**
- `WandAssemblyHUDTests.swift`: verify assembleWand action exists in DisplayListState, gated to inSanctuary

## Acceptance

- All replay tests pass: same parts+seed → identical Wand; different parts → measurably different cast behavior
- Save/load round-trip preserves part identity and recomputed stats
- HUD test: assembleWand action gated to inSanctuary
- All tests pass: `swift test --parallel -c release`

## Non-Goals

- Implementation of part types, loot, assembly, or save codec (those are separate goals)
- Visual regression tests
- Performance benchmarks

## Note from wand-part-save-codec

`Tests/SimulationCoreTests/WandPartSaveTests.swift` already covers the save/load
and carried-parts tests named in Scope. What remains is the proof that different
parts change cast behaviour.

## Result

Added `Tests/SimulationCoreTests/WandPartAssemblyReplayTests.swift` (tests only,
no production change). On seeds 0x1234, 0x5678 and 0x9ABC it shows that the
same parts give the same cast log; a higher core tier gives more shots per
sequence; a higher grip tier shortens cast and recharge gaps; a higher emitter
tier changes aim offsets and raises mana regen; and the difference survives a
save and load.

Not added, because already covered: save/load and carried-parts tests
(`WandPartSaveTests`), and `WandAssemblyHUDTests.swift` (sanctuary gating is
covered by `SanctuaryPanelLayoutTests`, `WandAssemblyPanelLayoutTests`,
`WandAssemblyTests.testRefusalNotInSanctuary` and `WandAssemblyHostTests`).

No showcase scenario: tests-only pass. QA skipped: no visual area or path, and
the code review and tester results cover every criterion.

Unverified: the apps were not launched; the emitter test does not show a
tighter or centred group of shots; a mid-sequence save of an assembled wand is
not tested here.

Found while specifying, from reading the code and not measured: wand spread and
modifier jitter are off-centre (signed remainder in `WandController`). Filed as
`wand-spread-signed-remainder`.