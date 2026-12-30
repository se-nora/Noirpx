---
id: creature-ranged-infighting
title: Let ranged and special creatures fight hostile creatures
status: todo
priority: 41
complexity: 6
epic: creatures
depends: [creature-factions-and-packs, creature-flee-when-hurt]
blocked-by: []
areas: [entities, creature-ai]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

Two factions share some caves, but only biters fight each other. A shooter next
to a hostile brood ignores it and fires at the player. Every hostile creature
should take part, so a player can use the fight. PLAN.md pillar 3 (Hostile
caves).

## Scope

Target choice: the modes below use the rule melee biters use in
`CreatureTick.selectTarget` (living hostile lock, else the nearest of player and
hostile creatures within `detectionRadius`, ties to the player, then the lower
id) and take locks from `alertPackMates`. Extend the per-mode property that
`creature-flee-when-hurt` adds; it stays exhaustive, so a new `AttackMode` must
choose.

| Mode | Species today | Against a hostile creature |
|---|---|---|
| `aimedBolt`, `burst`, `stationaryTurret` | spitling, burstback, turretmoth | shoots it |
| `caster` | hexmage | casts at it and keeps `preferredMinimumDistance` from it |
| `chargeDash` | chargeshade | dashes at it and bites on contact |
| `suicideBlast` | suicidegrub | winds up within 4 cells of it, as for the player |
| `allyHealer` | healmender | never targets it and no longer heals it |
| `melee`, `cowardFlee` | the rest | unchanged |

- Line of sight: the three shooting modes and `caster` use a chosen creature
  target only on ticks when they see its center. Otherwise they drop the lock
  and aim for that tick as if no creature were there, so a hostile creature
  behind a wall never keeps a shooter from firing at the player. This is at most
  one sight line per such creature and tick.
- Aim: shots at a creature go to its center. Shots at the player keep today's
  aim point, so existing shots do not move. A burst keeps its coarse directions.
- `chargeDash` compares its own lower row with the target's real lower row, not
  with the character-sized stand-in that `CreatureTick` builds.
- If the target dies during a wind-up, the attack finishes against the target
  chosen on that tick.
- Healing reaches living creatures within 8 cells that are not hostile to the
  healer by `CreatureRelations`. The healer keeps following the player as today.
- Friendly fire is unchanged: `rules.creatureFriendlyFire` stays off, and shots
  and blasts already carry their owner.

No save or digest layout change; lock and wind-up are already saved. Bump
`SaveCodec.rulesVersion` once.

Non-goals: enrage, new species, brood shooters, changed ranges or damage,
smarter burst angles, streamed packs, path search for more kinds.

## Acceptance

- [ ] A test loops over `AttackMode.allCases` and pins which modes pick a
      creature target.
- [ ] Spitling, burstback, turretmoth and hexmage each fire at and damage a
      broodmaw on their row in clear sight. A cavern creature in the line of
      fire takes no damage while friendly fire is off.
- [ ] With a broodmaw behind a wall and the player in sight, a spitling fires at
      the player.
- [ ] Without a hostile creature near, the shots of every mode at the player are
      identical to before (origin, target, tick).
- [ ] A chargeshade dashes at and bites a broodmite on its row. It does not wind
      up for one more than 1 row above or below.
- [ ] A suicidegrub explodes beside a broodmaw and hurts it. A cavern creature
      in the same blast is unhurt.
- [ ] A healmender heals a hurt cavern creature and not a hurt brood creature
      beside it. It never holds a lock.
- [ ] A target that dies during the wind-up leaves no stuck wind-up and no lock.
- [ ] A frozen or stunned shooter does not fire.
- [ ] The documented bound on `targetCandidateEvaluations` counts the new modes,
      and its test at full population passes.
- [ ] A Cave Run save taken during a wind-up at a creature resumes to the same
      per-tick `sessionDigest`. Same seed and inputs give the same digests with
      one worker and with several.
- [ ] `SaveCodec.rulesVersion` is bumped. Every moved golden or fingerprint is
      re-recorded and named in `## Result`.
- [ ] A showcase scenario shows a cavern shooter hurting a brood creature that
      attacks it, with a test that pins both events inside the time box.
- [ ] "Creature relations and pack alerts" in
      `docs/interfaces/cave-world-and-cave-run.md`,
      `docs/interfaces/creatures.md`, `docs/interfaces/save-format.md` and the
      relations decision in PLAN.md state the rule, and the PLAN.md residual
      about healers restoring hostile creatures is gone.
