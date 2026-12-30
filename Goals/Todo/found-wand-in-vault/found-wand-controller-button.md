---
id: found-wand-controller-button
title: Take a found wand with a game controller
status: todo
priority: 52
epic: spells-and-wands
depends: [found-wand-swap, gamepad-host-wiring]
blocked-by: []
areas: [input-adapters, app-host, hud]
runner: claude
complexity: 2
group: found-wand-in-vault
---

## Why
PLAN.md pillar 6 (readable presentation) and pillar 2. The take action of
`found-wand-swap` must work on every input the game supports. The controller
adapter is an empty stub today, so this waits for it.

## Scope
- Bind take to X on the controller, through the same action as the key and the
  prompt. While a controller is in use, the prompt shows the X label.
- If the gamepad goals gave X another use, the spec settles which button takes
  and says so in `## Result`.
- Non-goals: any other binding.

## Acceptance
- [ ] A test with controller input takes the wand once per press and takes it
  back on the next press; holding does not repeat.
- [ ] With no wand in reach the button does nothing new, and no other binding
  changes.
- [ ] The prompt shows the controller label, with a `UICatalog.swift` entry.

## Result
Not started.
