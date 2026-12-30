---
id: hand-dig-rules
title: Make the hand dig respect hardness, gold and frozen
status: todo
priority: 44
complexity: 4
epic: player
depends: []
blocked-by: []
areas: [sim-rules, character]
group: terrain-tier-followups
runner: claude
---

## Why
PLAN.md pillar 5 (player survival kit) and pillar 1 (living material world). `CaveRun.dig(at:)` removes any cell that is not indestructible: metal, glass, lava and gold included. No host calls it yet; `character-dig-input` gives it to the player, so its rules come first.

## Scope
- The hand dig is a digger with a fixed power of 90, the hardness of `solid`. It removes a cell only if `Material.isDiggable(_:digPower:)` accepts it. Reason: hardness already decides what diggers break, and 90 is the lowest power that still carves the rock the levels are made of. So it digs rock, soft terrain, sandstone and volcanic rock; it does not remove dense rock, glass, metal, liquids, gas or fire.
- Gold is never removed by a dig. Reason: gold is loose material the player collects by touching it (`CaveRun.collectGold`), and a dig must not destroy it uncredited.
- A dig is refused while a frozen status stops the player's casts and flask throws (the `CaveRun` property beside `playerMovementBlocked`), as `player-kick` does for the kick.
- The power is one named constant in `Sources/SimulationCore/Session/CaveRun.swift`. A refused dig returns `false` and enqueues nothing. Reach, body, sanctuary wall, tick timing and command budget rules stay.
- Add `SandboxAction.dig(CellPosition)` to `Sources/SandboxScenarios/SandboxScenario.swift` and its Cave Run runner; a streamed scenario rejects it at validation. Add one scenario (file in `Sources/SandboxScenarios/Scenarios/`, line in `SandboxCatalog.all`) that carves rock to open a pocket, with one dig on dense rock and one on gold that change nothing. Its length covers only those events.
- Bump `SaveCodec.rulesVersion` to the next value, re-record save fixtures and fingerprints that move.
- Update the Dig section of `docs/interfaces/cave-world-and-cave-run.md`. Update the tests in `Tests/SimulationCoreTests/CharacterDigTests.swift` that pin the old rules (dug gold).
- Out of scope: input, dig sound, dig speed or cooldown, tool tiers, the digging bolt, blasts.

## Acceptance
- [ ] A test over every material shows the dig accepts exactly the cells `isDiggable` accepts at power 90, gold excluded.
- [ ] Dense rock, glass, metal, lava, water and gold cells in reach are unchanged after a dig and a tick.
- [ ] A dig while frozen changes nothing and succeeds again after the thaw.
- [ ] A scripted dig run gives the same digest on replay and at different worker counts.
- [ ] A scenario test shows the pocket opens within the time box and the dense rock and gold cells remain; the MP4 path is in the QA evidence.

## Result

Written at delivery.
