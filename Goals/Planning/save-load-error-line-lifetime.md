---
id: save-load-error-line-lifetime
title: Clear the load error line once its slot is deleted or saved to
status: planning
priority: 31
track: noita
depends: [save-corrupted-content-mark]
blocked-by: []
areas: [app-host, ui]
runner: claude
---

## Why

After a damaged save fails to load and the player deletes that slot, the title
screen still shows "Failed to load run from slot N ..." above the now empty
slot. The wording of the line belongs to `save-error-player-messages`; this goal
is about how long it stays.

## Scope

- The load-failure status line clears, or is replaced by the delete or save
  result, when the slot it names is deleted or successfully saved to
  (`GameModel`, AppleHost).
- Out of scope: the message text and font glyphs, the corrupted mark itself.

## Acceptance

- A draft for the refinement pass: after a confirmed delete of a slot whose load
  failed, the title screen shows no load-failure line for that slot; errors that
  name another slot stay.

## Result

Written at delivery.
