---
id: interface-sounds
title: Menu, inventory, map and crafting actions make interface sounds
status: planning
priority: 34
track: noita
depends: []
blocked-by: []
areas: [audio, app-host, host]
runner: claude
---

## Why

No button, panel or refusal makes a sound on either platform. The only playback
calls in `AppleHost/GameModel.swift` are the listener, stingers, ambience and
music. The `ui/` takes (confirm, back, error, inventory open and close, map
open, grid place) are recorded and marked "needs a hook" in `docs/sfx-plan.md`.

## Scope

In, host only, mouse, keys and touch alike:

- confirm on an accepted menu or panel choice, back on closing or cancelling;
- inventory open and close, map open;
- grid place on putting a flask or item into a crafting cell;
- error on an attempt the game refuses and that is silent today (a craft the
  grid cannot make, a purchase the player cannot make).

Sounds obey the effects volume and mute, and play while the game is paused.

Out: `ui/menu_move` (no moving menu highlight was found; it belongs with
whatever adds one), perk choice and level complete (music stingers already),
any layout or behaviour change, anything in `Sources/SimulationCore`.

## Acceptance

First cut:

- Host tests: each listed action plays exactly its one key once.
- A key press or tap that changes nothing and is not a refusal plays nothing.
- A refused craft and a refused purchase each play `ui/error` and no confirm.
- Resume from the pause menu is heard while the run is still paused.
- With mute on or effects volume at zero, no interface sound is audible.
- Every `ui/` key used is in the audio manifest with a gain; running the bundle
  script again changes nothing.
- Showcase exempt (audio only). Audible quality is not claimed.
