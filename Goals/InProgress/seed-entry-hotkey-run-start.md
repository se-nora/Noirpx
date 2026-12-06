---
id: seed-entry-hotkey-run-start
title: Close seed entry when a run starts from a hotkey
status: inprogress
priority: 2
complexity: 2
track: noita
depends: [seed-entry-run-customization]
blocked-by: []
areas: [app-host, ui]
---

## Why

Observed on `main` at 0.192.0 (macOS, Debug) while testing
`fix-title-screen-resolution`: on the title screen, New Run opens seed
entry. Pressing Escape and then N (the new-run hotkey) starts a run, but
the seed-entry overlay (Seed label, Hardcore / No Sanctuary / Pacifist
checkboxes, keypad, Random, Start) keeps drawing over the game.

`SeedEntryComponent` draws whenever `DisplayListState.seedEntryOpen` is
true, so a run start that does not clear `GameModel.seedEntryOpen` leaves
the overlay on screen and its hit regions active. It is not yet known
whether Escape closes seed entry at all or only N skips the reset.

## Scope

- Every way of starting a run (title New Run → seed entry Start, Daily Run,
  Continue/load, the N and R hotkeys) leaves `seedEntryOpen == false` and
  clears the seed-entry value. Prefer one place in `GameModel` that every
  run start goes through over resetting the flag at each call site.
- Escape on seed entry returns to the title screen.
- Non-goals: seed entry layout or modifier semantics.

## Acceptance

- [ ] Starting a run with N or R while seed entry is open shows no
      seed-entry overlay in game
- [ ] Escape on seed entry returns to the title screen
- [ ] Regression tests in `AppleHostTests/GameModelTitleScreenTests.swift`
      cover N, R, and Escape from seed entry
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds; the flow is checked in the app
