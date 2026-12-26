---
id: ios-simulator-touch-route
title: Drive touch input in the iOS Simulator from a script
status: planning
priority: 45
complexity: 5
track: infra
depends: []
blocked-by: []
areas: [app-host, tooling]
runner: claude
---

## Why

docs/manual-verification-report.md leaves the iOS touch rows unverified because
no touch injection route exists: `simctl io` has no touch verb.
touch-adapter-host-wiring needs one for its evidence.

## Scope

- Compare the available routes in refinement (for example an XCUITest target or
  a debug-only hook in the app) and pick one. None has been shown to work yet.
- One command that boots a chosen Simulator, launches the app muted, performs
  tap, drag and long press at given points, saves screenshots and closes only
  what it started.
- Prefer a route that passes through UIKit hit testing. If the chosen one does
  not, say what it leaves unproven.

Out of scope: changing touch controls, physical devices, performance figures.

## Acceptance

- The command starts a Cave Run by touch, and screenshots show it.
- Tap, drag and a press of a given length each reach the app, shown by a log or
  a visible state change.
- An unavailable Simulator or a gesture that did not arrive gives a nonzero
  exit and a clear message.
- Any debug-only hook is absent from Release builds.
- The command is documented in docs/game-states.md.

## Result

Written at delivery.
