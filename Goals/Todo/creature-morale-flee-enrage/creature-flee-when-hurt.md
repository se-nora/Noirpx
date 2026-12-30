---
id: creature-flee-when-hurt
title: Make weak creatures run away when hurt
status: todo
priority: 40
complexity: 6
epic: creatures
depends: [creature-factions-and-packs]
blocked-by: []
areas: [entities, creature-ai]
group: creature-morale-flee-enrage
runner: claude
---

## Why

Only creatures that cannot attack ever run away, they run only from the player,
they stop at the first bump, and they never calm down. A small biter fights to
the death. Prey that breaks off and bites when trapped makes the caves feel
alive. PLAN.md pillar 3 (Hostile caves).

## Scope

Who flees:
- Any species with `fleeHealthThreshold` above 0, whatever its attack mode.
  `cowardmite`, `splitling` and `summoner` keep 0.5. `scuttler` gets 0.5 and
  `crawler` gets 0.4, so both flee at 1 health. These two are the common small
  walkers; armored, brood, flying and ranged kinds stay at 0 and never flee.
- "Hurt" means living, at or below the threshold (today's comparison in
  `Creature.updateAttackState`) and without the `.berserk` status.

When:
- A hurt creature in `.chase` or `.attack` goes to `.fleeing` in the same tick.
- A hurt creature in `.idle` or `.wander` notices a target only within its
  `detectionRadius`. Standing in its territory does not count, and a pack alert
  may set its lock and `provoked` but leaves its state alone.
- Fleeing ends in `.wander` when the threat is farther than
  `loseInterestRadius` or there is no target, and in `.chase` when the creature
  is no longer hurt. There is no timer: a threat that keeps up keeps it running,
  and one that returns within `detectionRadius` starts it again.
- Fleeing changes neither `provoked` nor the lock.

From whom:
- From its current target, player or creature, as `CreatureTick.selectTarget`
  picks it. Species with `AttackMode.cowardFlee` now pick creature targets by
  the same rule as melee biters, so they also run from a hostile faction, and
  `alertPackMates` gives them locks. Put the choice in one exhaustive property
  of `AttackMode` read by both places; every other mode keeps today's answer.

How it moves and when it bites:
- On its move tick it steps away from the target with `Creature.pathMove`
  (a walk, else a one-row hop, never onto a hazard), hopping up before down.
  All fleeing species are ground walkers. No path search.
- A fleeing creature does not bite. The exception is a cornered one: its last
  flee move left it in place. Read that from `velocity` being zero once
  `stateTicks` has reached `moveInterval`; both are saved, so no field is
  added. A cornered biter in contact bites with its normal damage and pause. It
  stays in `.fleeing` and runs as soon as a step is free.

No save or digest layout change. This changes the rules, so bump
`SaveCodec.rulesVersion` once.

Non-goals: enrage (`creature-pack-enrage`), a flee speed bonus, fleeing by
flyers or shooters, new poses (`CreaturePosture.fleeing` exists), sound, and the
summoner's tuning (`creature-summoner-cave-placement` leaves it alone too).

## Acceptance

- [ ] A test loops over every species: hurt and in chase, exactly the five
      species above flee, and all others keep their state.
- [ ] A hurt scuttler in contact with the player stops biting and its distance
      to the player grows on open floor. The same holds against a broodmaw.
- [ ] A hurt creature crosses a one-row bump while fleeing and does not step
      into acid, fire or lava.
- [ ] A hurt scuttler against a wall with the player in contact bites at its
      normal damage and pause, and runs again when the way is free.
- [ ] Fleeing ends in `.wander` beyond `loseInterestRadius`, starts again within
      `detectionRadius`, and ends in `.chase` after a heal above the threshold.
- [ ] A hurt streamed member with the player in its territory but outside its
      `detectionRadius` does not chase. A pack alert does not turn a hurt mate.
- [ ] A frozen or stunned hurt creature does not move, and flees afterwards. A
      hurt creature that dies leaves its normal remains and loot.
- [ ] `testCowardFleesBelowHealthThreshold` and
      `testCowardDoesNotFleeAboveThreshold` pass unmodified.
      `testNonMeleeMateGetsNoLockAndMovesAsOnAPlayerAlert` uses a kind that
      still picks no creature.
- [ ] The documented bound on `targetCandidateEvaluations` counts the added
      modes, and its test passes.
- [ ] A Cave Run save taken mid-flee and while cornered resumes to the same
      per-tick `sessionDigest`. Same seed and inputs give the same digests with
      one worker and with several.
- [ ] `SaveCodec.rulesVersion` is bumped. Every moved golden or fingerprint is
      re-recorded and named in `## Result`.
- [ ] A showcase scenario shows a biter that is hurt, runs and bites when
      cornered, with a test that pins each event inside the time box.
- [ ] `docs/interfaces/creatures.md`, `docs/interfaces/save-format.md`, "Creature
      relations and pack alerts" in `docs/interfaces/cave-world-and-cave-run.md`
      and the relations decision in PLAN.md state the rule.
