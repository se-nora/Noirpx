---
id: save-slots-ui-title
title: Title screen "Continue" + 3-slot load list
status: planning
priority: 9
complexity: 4
track: noita
depends: [save-load-game-model, save-slots-ui-pause, main-menu-title-screen]
blocked-by: []
areas: [app-host, ui]
group: run-save-resume
---

## Why

Players need to resume a saved run from the title screen. The main menu gains a "Continue" entry that lists the 3 save slots with metadata; tapping an occupied slot loads it via `GameModel.loadRun` and resumes gameplay in `.playing`. Empty slots are shown disabled.

## Scope

**In scope (AppleHost + GamePresentation UI components):**
- Title screen: add "Continue" entry (depends on `main-menu-title-screen` for the title surface).
- Continue view: 3 slot cards with the same metadata layout as the pause picker (seed, level/biome, depth, gold, playtime, date, health/wand preview).
  - Occupied + valid slot: tap → `GameModel.loadRun(slot:)` → transition to `.playing`.
  - Empty slot: disabled/"Empty".
  - Corrupted slot: show red "Corrupted" badge, blank metadata, no load; delete handled in `save-corrupted-handling`.
- Refresh `GameModel.saveSlots` when the title/continue screen appears.
- UI built with the existing `GameUI` component tree.

**Out of scope:**
- Pause-side save flow (separate goal `save-slots-ui-pause`)
- Corrupted-slot delete action (separate goal `save-corrupted-handling`)
- Codec/store/worker internals (parent goals)
- The rest of the title menu (owned by `main-menu-title-screen`)

## Acceptance

- [ ] Title screen shows "Continue"; disabled/hidden when no valid slots
- [ ] Continue lists 3 slots with metadata; empty slots disabled
- [ ] Tapping an occupied slot loads the run and resumes `.playing` at the saved tick/state
- [ ] Corrupted slot shows red "Corrupted" badge with blank metadata and cannot be loaded
- [ ] `saveSlots` refreshes on screen appearance
- [ ] Manual macOS Debug: launch → Continue → slot → run resumes (tick, health, gold, creatures, mana preserved)
- [ ] `swift test --parallel -c release` passes; Xcode macOS Debug build succeeds

## Re-validate

Moved back to Planning because the goal file is out of date with the code.
The refinement pass must re-validate it against current `main` before it
returns to Todo: check whether the work is already delivered, rewrite Scope
and Acceptance to what is actually left, and set `complexity` again. If
nothing is left, drop it (`Goals/Dropped/<yyyy-MM-dd>.<id>.md` with a
`## Drop reason`) and remove it from its parent's `depends` in the same merge.

Found during the 2026-12-04 queue review:
- The file carries a premature `## Result` ("Merge summary pending. Title-side load flow delivered.") although it was never merged; clear it.
- `title-continue-flow` (merged 0.187.0) already added `saveSlots`, `refreshSaveSlots`, `loadRun` and a Continue slot picker on the title screen; narrow this goal to what that left.

## Result

Merge summary pending. Title-side load flow delivered.