---
id: run-modifiers-summary
title: Show active modifiers in death summary
status: inprogress
priority: 3
track: noita
depends: [run-modifiers-core]
blocked-by: []
areas: [ui, gameplay]
group: seed-entry-run-customization
---

## Why

The death summary should tell the player which modifiers were active for the run, so the run outcome is interpretable (e.g. died on hardcore with health=1).

## Scope

**Changes:**
- `Sources/GamePresentation/HUDLayout.swift` (`summaryLines`): append active modifier names to the death summary lines.
- `DisplayListState`: expose current modifier config from `SnapshotBundle` session state (or derive from CaveRun).
- HUDRender: pass modifier config into DisplayListState.

**Non-goals:**
- Modifier-specific summary styling beyond text labels

## Acceptance

- [ ] Death summary lists active modifiers (e.g. "Modifiers: hardcore, pacifist")
- [ ] Summary shows "none" when no modifiers active
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds

## Result

Active modifiers are shown in the death summary via presentation-only plumbing of `RunModifiers` from `CaveRun.modifiers` → `SnapshotBundle.runModifiers` → `DisplayListState.runModifiers` → `HUDLayout.summaryLines`. No renderer/simulation contract changes; `RunModifiers` stays an immutable `OptionSet` value inside `SnapshotBundle`.

Changes (8 files, +129/-0):
- `Sources/SimulationCore/Session/RunModifiers.swift`: added `modifierNames` computed property (declaration order: hardcore, noSanctuary, pacifist)
- `AppleHost/SnapshotBundle.swift`: added `runModifiers: RunModifiers` field + init param + `.none` default in `empty`
- `AppleHost/GameModel.swift`, `Sources/HUDRender/main.swift`, `Sources/CaptureComparison/main.swift`: pass modifier value into `DisplayListState` (`.none` for Beacon Run)
- `Sources/GamePresentation/DisplayListState.swift`: added `runModifiers` field (default `.none`)
- `Sources/GamePresentation/HUDLayout.swift`: appends "Modifiers: ..." line to death summary overlay
- `Tests/GamePresentationTests/RunSummaryTests.swift`: 3 tests — none, single, multiple modifiers

Verified: `swift test --parallel -c release` passes (24 tests incl. 3 new `RunSummaryTests`); Xcode macOS Debug build succeeds; architecture review APPROVE; code review APPROVE; QA ACCEPT WITH LIMITS.

Unverified dimensions: none — all acceptance criteria met.
