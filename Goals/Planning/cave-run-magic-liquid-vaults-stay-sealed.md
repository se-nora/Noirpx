---
id: cave-run-magic-liquid-vaults-stay-sealed
title: Keep Cave Run magic liquid vaults sealed until they are opened
status: planning
priority: 38
track: noita
depends: []
blocked-by: []
areas: [sim-rules, worldgen]
---

## Why

PLAN.md pillar 4 (descent and run structure). A sealed reward should last until
the player digs it out. By the code, a Cave Run vault of magic liquid does not:
`MagicLiquidBehavior` turns an adjacent cell (rock becomes sand) on each turn and
the liquid empties itself after 8 turns. This was read from the code and has not
been observed in a run. `CaveWorldGenTests.testVaultsAreSealedRewards` checks the
generated state only.

`vault-spell-glyph` (Todo) assumes that the walls of an intact vault last, so this
goal is ordered just ahead of it.

## Scope

- Reproduce first: simulate untouched vaults and find out when Cave Run starts to
  act on them.
- Then make an untouched vault keep its walls and its reward. Refinement settles
  whether the liquid's behaviour or the vault's reward changes. Removing the
  reward takes away something players can find, and changing the behaviour
  affects magic liquid everywhere, so this may need the project owner's decision.

Out of scope: Streamed Run vaults (`streamed-sealed-vaults`, gold only).

## Acceptance

- A test on the daily seeds shows every untouched Cave Run vault unchanged after
  it has been simulated.
