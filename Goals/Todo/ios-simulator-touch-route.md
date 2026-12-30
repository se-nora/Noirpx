---
id: ios-simulator-touch-route
title: Drive touch input in the iOS Simulator from a script
status: todo
priority: 45
complexity: 5
epic: tooling
depends: []
blocked-by: []
areas: [app-host, tooling]
runner: claude
refinement-costs: 1.60
refinement-costs-architect: 0.45
refinement-costs-manager: 1.08
refinement-costs-po: 0.07
---

## Why

docs/manual-verification-report.md leaves the iOS touch rows unverified because
no touch injection route exists: `simctl` has no touch command. PLAN.md pillar
5 (responsive input) cannot be checked on iOS without one; touch-wand-casting
needs it for its evidence.

## Scope

- A UI-testing (XCUITest) target and shared scheme in `Noirpx.xcodeproj`, and
  one script that runs it on a chosen Simulator and saves screenshots. XCUITest
  goes through real UIKit hit testing and needs no code in the app; a debug hook
  would bypass that layer and is not the fallback.
- Prove it on today's behaviour: start a run, hold a movement button, drag in
  the world.
- The script launches the app muted, keeps the Simulator from taking focus and
  closes only what it started.
- Register the suite with `check-test-inventory.py`. Add it to
  `checks.sh --full` only (the merge checks build no iOS app) once it passes
  reliably without taking focus; otherwise list it as exempt with the reason.
- Update docs/manual-verification-report.md (its long-press cast row is obsolete)
  and document the command in docs/game-states.md.

Out of scope: changing touch controls, physical devices, performance figures.

Unproven at refinement time: that XCUITest runs here without taking focus, and
that the HUD accessibility elements can be found (coordinates are the fallback).
It has no known way to hold two independent fingers. If XCUITest cannot work,
deliver that finding with the evidence.

## Acceptance

- One command starts a Cave Run by touch and saves before and after screenshots
  of the character moving and of a world drag's effect.
- Tap, drag and a press of a given length each reach the app, shown by a log or
  a visible state change.
- An unavailable Simulator or a gesture that did not arrive gives a nonzero exit
  and a clear message.
- The Result says which report rows the route can and cannot cover.
- No new warnings.

## Result

Written at delivery.
