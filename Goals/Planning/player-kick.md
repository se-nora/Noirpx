---
id: player-kick
title: Player kick is blocked while frozen, through the shared status gate
status: planning
priority: 55
complexity: 3
track: noita
depends: [player-status-effects, character-kick]
blocked-by: []
areas: [character, sim-rules]
runner: claude
---

## Why

`player-status-effects` says a frozen player cannot kick, but no kick exists yet,
so the rule has no test and no code. `character-kick` (Todo) adds the player's
forward kick with its impulse on rigid bodies and movable material. When both
are merged the kick must read the same attack gate as wand casts and flask
throws (`StatusSlots.attackBlocked`), not a second table, and the status
interaction must be tested against the real kick.

## Scope

- The `kick` input of `CaveRun.advance` is ignored while `playerAttackBlocked`
  is set; a stunned player can kick (stunned blocks movement only). A blocked
  kick starts no cooldown.
- Out of scope: the kick itself (`character-kick`), knockback on the player
  (neither goal gives the player a knockback source today, so a blocked player
  receiving knockback stays untested until one exists), new statuses.
- Update the PLAN.md "Survival kit" row and `docs/interfaces/cave-world-and-cave-run.md`
  where they list what frozen stops.

## Acceptance

- A test: frozen blocks kick, through `StatusSlots.attackBlocked`: a frozen
  player given kick input for the status duration enqueues no impulse and starts
  no cooldown; the tick after expiry the same input kicks.
- A test: a stunned player can kick.
- Test named for intent: the kick does not re-derive the status rule (it reads
  `playerAttackBlocked`, the flag wand casts and flask throws read).
- The `character-kick` and `player-status-effects` tests pass unmodified.
- Replay determinism: same seed and inputs give the same `sessionDigest`.
