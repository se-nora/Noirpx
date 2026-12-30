---
id: creatures-fall-instead-of-dying
title: Creatures that lose the floor fall and take the witch's fall damage
status: todo
priority: 23
complexity: 7
epic: creatures
depends: [creature-health-thousandths, creature-flight]
blocked-by: []
areas: [entities, sim-rules, persistence-core, sandbox-scenarios]
group: creature-burn-rate
runner: claude
---

## Why

Project owner (2026-12-30): "the damage system should be consistent for
everything alive, creatures may have immunities too or modifiers that give them
resistances, creatures may not have unfair disadvantages".

A ground walker or hopper dies on the spot when the floor under it is dug or
burned away, or when one blocking cell enters its body
(`GroundWalkerStepper.deathRule`, `HopperStepper.deathRule`). The witch falls,
and only a long fall costs her health. Digging stays a way to hurt creatures
through the fall itself. It serves PLAN.md's reactive terrain pillar.

## Scope

- `Sources/SimulationCore/Session/`: a walker or hopper without a floor falls
  until it lands (`GroundWalkerStepper`, `HopperStepper`, `Creature.advance`).
  Any other falling mode already on `main` (a climber that lost its hold, a
  swimmer out of liquid) lands under the same rule.
- Landing costs what it costs the witch, through the same code
  (`PlayerVitals.fallDamage`: the safe height, the rate per cell and the extra
  rate for very high falls). The creature's resistances and armor apply as they
  do to that damage type on any hit.
- Terrain kills a creature only where it would kill the witch. A blocking cell
  in its body does not kill it by itself, and no move takes it into a blocking
  cell. This covers flyers as well, replacing the body-cell death that
  `creature-flight` gives them. Check what the witch does when cells enter her
  body and give creatures the same.
- The fall distance is part of saved creature state. Bump
  `SaveCodec.runFormatVersion`, `digestVersion` and `rulesVersion`. No
  migration.
- Showcase: a scenario in `Sources/SandboxScenarios/Scenarios/` and its
  `SandboxCatalog.all` line, with one short and one long drop.
- Non-goals: downed and stunned bodies (`creature-knockouts-and-freezing`),
  burrowing worms, flyers' own movement, swimming, fall damage values, the
  witch's movement.

## Acceptance

- [ ] Removing the floor under each walking and hopping species kills none of
      them by itself.
- [ ] A creature dropped from the safe fall height or less loses nothing; from
      higher it loses what the witch loses for the same fall, after its own
      resistances and armor. A fall long enough to kill the witch at full health
      kills a creature of equal or lower health.
- [ ] A walker with one blocking cell in its body stays alive, and leaves it when
      a side is free.
- [ ] A creature that lands keeps hunting; a save made mid-fall continues
      identically, and one and several workers give equal digests.
- [ ] The showcase shows a short drop that costs nothing and a long drop that
      costs health within its time box, a test asserts both, and the MP4 path is
      in the QA evidence.
- [ ] Moved pins and fingerprints are listed with the reason, and
      `docs/interfaces/creatures.md` states the falling rule.

## Result

Written at delivery.
