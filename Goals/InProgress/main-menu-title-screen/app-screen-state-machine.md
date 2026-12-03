---
id: app-screen-state-machine
title: AppScreen state machine in GameModel and HostView
status: inprogress
priority: 1
track: noita
depends: []
blocked-by: []
areas: [app-host]
group: main-menu-title-screen
---

## Why

The app currently has no screen state — it launches directly into a Cave Run. A title screen, settings screen, and death summary all need a shared `AppScreen` state machine so HostView can switch views and the simulation worker knows when to tick. Serves the PLAN.md Noita pillar of a polished cave-run experience with proper front-end flow.

## Scope

**Changes:**
- `AppleHost/GameModel.swift`: Add `enum AppScreen { case title, .playing, .paused, .settings, .died }` and `@Published var appScreen: AppScreen = .title`. Initialize to `.title` (not `.playing`). `restart()`/`newRun()` set `.playing`. `update(at:)` only writes input/ticks when `.playing`. Add `openSettings()`, `quit()`, `setTitleSeed(_:)`, `startTitleRun(seed:)`, `returnToTitle()` methods.
- `AppleHost/HostView.swift`: Switch on `model.appScreen`:
  - `.title` → title screen view (Metal HUD via MetalSurface or SwiftUI placeholder for now)
  - `.playing` → existing MetalSurface + HUD
  - `.paused` → MetalSurface + pause overlay (from pause-settings-menu)
  - `.settings` → Settings screen (from pause-settings-menu)
  - `.died` → MetalSurface + death summary overlay (modified to return to title)
- `AppleHost/SimulationWorker.swift`: Already pauses via `pause-worker-flag`; ensure it only advances when `GameModel.appScreen == .playing`.

**Non-goals:**
- Title screen UI content (title-screen-hud)
- Pause/settings overlay UI (pause-settings-menu sub-goals)
- Seed entry UI (title-seed-entry)
- Death summary button behavior (title-death-return)

## Acceptance

- [ ] `GameModel.appScreen` exists and defaults to `.title` on init
- [ ] `restart()` and `newRun()` set `.playing`
- [ ] `HostView` body switches on `appScreen` with distinct branches
- [ ] Simulation worker does not tick when screen is `.title`, `.paused`, `.settings`, or `.died`
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds; app launches to `.title` branch (placeholder OK)

## Result

Merge summary: Added AppScreen state machine (title/playing/paused/settings/died) to GameModel with @Published var defaulting to .title, HostView switch on appScreen with 5 distinct branches, and SimulationWorker tick guard via setSimulationPaused(isPaused:). init() no longer auto-starts a run; restart()/newRun() set .playing; update(at:) returns early unless playing; new methods openSettings/quit/setTitleSeed/startTitleRun/returnToTitle added.

Checks: swift test --parallel -c release PASS (24 tests, 2 suites). xcodebuild Debug macOS arm64 build SUCCEEDED. App launched to title screen placeholder with no error text.

Unverified dimensions: Runtime title→playing→title state transitions beyond manual launch verification; MetalSurface rendering at title screen (skipped intentionally, placeholder used); worker thread pause/resume timing under load.
