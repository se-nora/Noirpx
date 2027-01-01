---
id: headless-focus-loss-command
title: Drive focus loss in headless mode
status: todo
priority: 45
complexity: 3
epic: tooling
depends: []
blocked-by: []
areas: [app-host, tooling]
runner: claude
---

## Why

PLAN.md "Platform and lifecycle": a run pauses when the app stops being active. Headless mode
cannot send that event, so the visual check of `pause-on-focus-loss` could not drive it, and the
only other way takes the user's focus.

## Scope

- A headless command (`AppleHost/Headless/HeadlessCommand.swift`, `scripts/noirpx-headless send`)
  that delivers the app leaving and becoming active, through the same host entry points the app
  uses for the macOS window resign key and for the scene phase. No window is activated.
- README "Headless mode" lists the command.
- Out of scope: changing what the pause does.

No showcase scenario: tooling. Say so in `## Result`.

## Acceptance

- [ ] After `goto cave-run`, sending focus lost shows the pause menu, and `step` advances no tick.
- [ ] Sending focus gained afterwards leaves the pause menu up.
- [ ] A test covers both events through the command.

## Result

Written at delivery.
