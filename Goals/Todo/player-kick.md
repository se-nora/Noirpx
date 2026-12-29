---
id: player-kick
title: Player kick is blocked while frozen, through the shared status gate
status: todo
priority: 55
complexity: 2
track: noita
depends: [player-status-effects, character-kick]
blocked-by: []
areas: [character]
runner: claude
refinement-costs: 1.79
refinement-costs-architect: 0.59
refinement-costs-manager: 1.20
---

## Why

A frozen player cannot attack, but `CaveRun.kick(facing:)` reads no status, so
once a host calls it (`character-kick-input`) a frozen player could still kick
rigid bodies. The kick reads the same gate as wand casts and flask throws
(`CaveRun.playerAttackBlocked`, from `StatusSlots.attackBlocked`). PLAN.md
pillar 5 (player survival kit).

## Scope

- `CaveRun.kick(facing:)` in `Sources/SimulationCore/Session/CaveRun.swift`
  returns `false` while `playerAttackBlocked` is set, queues no impulse and
  starts no cooldown. A stunned player can kick (stunned blocks movement only).
  `StatusSlots` does not change.
- `docs/interfaces/cave-world-and-cave-run.md`: the kick section and the text on
  what frozen stops include the kick.
- Reuse `assertKickRejected(facing:prepare:)` in the character kick tests.
  `kickReadyTick` and the flask are outside `sessionDigest`, so assert the
  cooldown directly.
- Showcase: none. No host or `SandboxStep` reaches the kick;
  `character-kick-input` owns the kick scenario. Write that in `## Result`.
- Out of scope: the kick itself, host input (`character-kick-input`), knockback
  on the player (nothing gives the player one), new statuses, the PLAN.md
  "Survival kit" row (it lists what a player can do, and no host can kick yet).

## Acceptance

- A test: a frozen player's kick calls during the status duration return `false`,
  enqueue no impulse and start no cooldown; on the first tick after expiry the
  same call kicks.
- A test: a stunned player can kick.
- A test named for intent, looping over `CreatureStatus.allCases`: the kick is
  accepted exactly when `playerAttackBlocked` is false, so the kick holds no
  status table of its own.
- The interface doc states that frozen stops the kick.
- The existing character-kick and status-effect tests pass unmodified.
