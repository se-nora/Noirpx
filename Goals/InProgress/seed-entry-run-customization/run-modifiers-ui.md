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
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds
