---
id: gold-pickup-tests-check-reach
title: Make the gold pickup tests check how far she reaches
status: todo
priority: 60
epic: testing
depends: [larger-witch-body]
blocked-by: []
areas: [tests-infra]
runner: claude
complexity: 2
---

## Why

Some gold tests place the gold inside the witch's body, so they pass whatever her collect radius is. They did so
before she grew, too. Found in the code review of `larger-witch-body`.

- `PerkTests/testPerkGoldMagnetRadius` puts gold at x + 1 and x + 2 from her left edge, and gives the run with the
  perk five gold cells and the run without it four. "More gold with the perk" holds without the perk doing anything.
  Its comment also calls her 2 cells tall.
- `GoldPickupTests` speaks of adjacent gold in several tests; three of them place it at x + 3, inside her.

## Scope

- Place the gold from her position, `FixtureCharacter.width` and `height`, outside her body at the distance the test
  is about: beside her, diagonal to a corner, and 2 cells away.
- Give the runs with and without the perk the same gold, and assert the exact amount each collects.
- Correct names and comments that do not say what the test measures.
- Non-goals: any change to the collect radius or the perk.

## Acceptance

- With the perk's multiplier set to 1, `testPerkGoldMagnetRadius` fails. With the collect radius set to 0, the
  adjacency tests in `GoldPickupTests` fail. `## Result` says how that was checked.
- No change under `Sources/`.

## Result
