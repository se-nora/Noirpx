---
id: character-dig-kick-touch
title: Add DIG and KICK touch buttons on iOS
status: todo
priority: 46
complexity: 4
track: platform
depends: [character-dig-input, character-kick-input, touch-cast-button, touch-adapter-host-wiring]
blocked-by: []
areas: [ui, hud, app-host, input-adapters-ios]
runner: claude
---

## Why
PLAN.md pillar 5 (responsive input). After the macOS goals, iPhone players still cannot dig or kick.

## Scope
- Two HUD buttons beside FIRE, following the owner's decision that actions are buttons and touching the world only aims: DIG is held to dig at the current touch aim, KICK is one tap, one kick.
- New `DisplayActionTag` cases with coding and `HUDAccessibility` names, in `TouchControlsComponent` as `touch-cast-button` does for FIRE. Entries in `Sources/HUDRender/UICatalog.swift`.
- The buttons write the same `InputSnapshot` fields as the keys. No worker or core change. Add touch bindings for `InputAction.dig` and `.kick` if the adapter wiring uses them.
- A cancelled touch, pause and backgrounding release DIG and drop a pending kick.
- No new scenario: no simulation or world change.
- Out of scope: gamepad, button layout options.

## Acceptance
- [ ] A test shows DIG held digs at the touch aim and stops on release or cancel; KICK kicks once per tap.
- [ ] A world touch alone neither digs nor kicks.
- [ ] Both hit regions are at least 44 pt and overlap no other HUD region in portrait and landscape.
- [ ] UI catalog pictures show both buttons; neither is drawn after the run has ended.
- [ ] A simulator capture shows the buttons on iOS. The Result lists what was not observed on a device.

## Result

Written at delivery.
