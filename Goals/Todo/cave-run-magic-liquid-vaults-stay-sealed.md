---
id: cave-run-magic-liquid-vaults-stay-sealed
title: Keep Cave Run magic liquid vaults sealed until they are opened
status: todo
priority: 38
track: noita
depends: [boss-arena-daily-seeds]
blocked-by: []
areas: [sim-rules, worldgen, persistence-core, sandbox-scenarios]
runner: claude
complexity: 5
refinement-costs: 8.02
refinement-costs-architect: 3.08
refinement-costs-manager: 4.39
refinement-costs-po: 0.55
---

## Why

PLAN.md pillar 4 (descent and run structure). A sealed reward should last until
the player digs it out. By the code, a Cave Run vault of magic liquid does not:
once its chunk is simulated, `MagicLiquidBehavior` turns an adjacent cell on
each turn (rock becomes sand) and the liquid empties itself after 8 turns, so
the player can arrive at a broken box with nothing in it. This was read from the
code and has not been observed in a run; `CaveWorldGenTests.testVaultsAreSealedRewards`
checks the generated state only. After this goal the vault and its reward are
still there when the player digs to it.

`vault-spell-glyph` (Todo) assumes that the walls of an intact vault last, so
this goal is ordered just ahead of it.

## Scope

Assumption: magic liquid walled in entirely by magic liquid and `.solid` rock is
dormant. One open or non-rock neighbour wakes it, and it then behaves as today.

- Reproduce first: a test on the daily seeds that simulates untouched vaults and
  fails on the unchanged code.
- The rule, in `Sources/SimulationCore/Materials/MagicLiquidBehavior.swift`
  (`resolve`), before the turn is counted: a cell acts only if one of its eight
  neighbours that the step may visit is neither magic liquid nor `.solid`
  (empty counts). Otherwise it does nothing and its turn counter stays. A
  neighbour outside the active region does not wake it. No new material, stored
  flag or wake-up bookkeeping.
- Generation, in `World/CaveWorldGenerator.swift` and `World/VaultGenerator.swift`:
  keep buried acid, gunpowder and magic liquid doses (`placeAcid`,
  `placeGunpowder`, `placeMagicLiquid`) at least one cell away from a vault's
  ring, and keep vaults 16 cells from the spawn the layout finally uses, so the
  spawn safety margin cannot turn a reward into rock. Do not exempt vaults from
  that margin.
- A showcase scenario `magic-liquid-vault` in
  `Sources/SandboxScenarios/Scenarios/` with its `SandboxCatalog.all` line,
  fingerprint and duration rationale.
- Rules and digest versions, docs (`docs/interfaces/cave-world-and-cave-run.md`,
  `materials-reactions.md`, `world-streaming.md`, and `save-format.md` or
  `INTERFACES.md` where they state the versions).

The rule applies to magic liquid everywhere. What players will notice: doses
buried in rock and Streamed Run rock pockets now last until opened, and in a
rock basin the covered cells wait, so a pool drains more slowly and layer by
layer. Liquid painted or cast onto flat rock behaves as before. Removing the one
check undoes all of this.

"Untouched" means no player, creature or command acted. Explosions, the large
worm, digging and the gold magnet can still take from a vault.

`material-thermal-model` also edits `MagicLiquidBehavior`: whichever merges
second keeps the walled-in check ahead of the turn counter.

Out of scope: Streamed Run vaults (`streamed-sealed-vaults`, gold only); the
transmutation cycle and the 8-turn limit; new materials; what an opened magic
liquid vault is worth to the player. If the goal can only be met by changing how
exposed liquid behaves, removing a reward or adding a lining material, stop and
report.

## Acceptance

- Reproduction: on the unchanged code the new vault test fails, and `## Result`
  states the tick at which Cave Run first changes an untouched vault. If it never
  does, stop and report instead of changing behaviour.
- On the five daily seeds at the app's world size, every vault's ring and reward
  are cell for cell unchanged after 120 ticks with all chunks active and no
  player, creatures or commands. The test checks that both gold and magic liquid
  vaults were among them. A one-off 600-tick run shows the same and is reported
  in `## Result`.
- On the same worlds, a buried dose with only rock around it is unchanged,
  including its turn counter.
- Focused tests: one empty neighbour (a diagonal one included) or one non-rock
  neighbour wakes a cell, with the same target and counter result as before; a
  partly used cell sealed again keeps its counter, also through save and
  restore, and resumes when opened; 1, 2 and 4 workers agree.
- A sealed vault opened with an existing spell or dig starts transmuting;
  `## Result` reports how many ticks it lasts after opening.
- On the daily seeds no acid, gunpowder or magic liquid dose lies within one cell
  of a vault ring, every reward is intact at generation, and both gold and magic
  liquid rewards still generate. Each spacing change has a test, and `## Result`
  says which failure it prevents; drop one that prevents none.
- Showcase: on hand-built rock, a sealed pocket of magic liquid beside an exposed
  puddle. The puddle transmutes its rock and is used up while the pocket stays
  intact; the pocket is then breached and only after that its walls turn and the
  liquid is used up. A test shows both fit the scenario's time box.
- The Cave rules version and the digest version each move by one from their
  values on `main`, so older saves are rejected, and `## Result` says so.
  Recorded digests and fingerprints are re-recorded only where the move is traced
  to this change, and existing tests that had to be edited are listed with the
  reason. Checks, the acting-cell budget tests included, pass.

## Result

Written at delivery.
