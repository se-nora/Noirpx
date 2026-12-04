---
id: run-modifiers-ui
title: Run modifier checkboxes on New Run screen
status: inprogress
priority: 3
track: noita
depends: [title-seed-entry, run-modifiers-core]
blocked-by: []
areas: [ui, app-host]
group: seed-entry-run-customization
---

## Why

Players need to toggle modifiers before starting a run. Checkboxes live on the New Run / seed entry screen alongside the seed field and Random button.

## Scope

**Changes:**
- `Sources/GamePresentation/DisplayList.swift`: add action tags for modifier toggles (e.g. `.titleModifierToggle(modifierId)`).
- `Sources/GamePresentation/DisplayListState.swift`: add `modifiers: RunModifiers` field (import from SimulationCore).
- `Sources/GamePresentation/HUDLayout.swift`: add modifier checkbox rows (hardcore, noSanctuary, pacifist) to the seed entry screen layout.
- `AppleHost/GameModel.swift`: track pending modifier config and pass to `newRun(seed:modifiers:)`.

**Non-goals:**
- `noGold` / `blind` (deferred)
- Save persistence (run-modifiers-save)

## Acceptance

- [ ] Checkbox per modifier (hardcore, noSanctuary, pacifist) renderable in DisplayList
- [ ] Toggling updates pending modifier config in GameModel
- [ ] Start button passes modifier config into `newRun(seed:modifiers:)`
- [x] Checkbox per modifier (hardcore, noSanctuary, pacifist) renderable in DisplayList — TitleSeedEntryTests.testModifierCheckboxesRendered ✓
- [x] Toggling updates pending modifier config in GameModel — handleActionTag(.titleModifierToggle) flips bits ✓
- [x] Start button passes modifier config into `newRun(seed:modifiers:)` — startTitleRun passes pendingRunModifiers then resets to .none ✓
- [x] `swift test -c release` passes — 371 tests, 0 failures (TitleSeedEntryTests: 14/14)
- [x] Xcode macOS Debug build succeeds — BUILD SUCCEEDED

## Result

Merged run-modifier checkboxes (hardcore, noSanctuary, pacifist) onto the New Run / seed-entry screen. DisplayList gains `.titleModifierToggle(RunModifiers)` action tag with JSON round-trip; DisplayListState carries `pendingRunModifiers`; HUDLayout renders 3 checkbox rows between seed value and keypad; GameModel toggles bits via symmetric difference and passes them into `newRun(seed:modifiers:)` then resets to `.none`. All 371 swift tests pass; macOS Debug build succeeds.

Unverified dimensions:
- Physical iPhone touch ergonomics of checkboxes (out of scope per AGENTS.md routine validation)
- Release build Metal shader fix is a separate issue, not introduced by this goal
