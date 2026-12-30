---
id: shot-creatures-hunt-back
title: A creature the witch shoots comes after her
status: todo
priority: 38
complexity: 5
epic: creatures
depends: [creature-flee-when-hurt]
blocked-by: []
areas: [entities, creature-ai, persistence-core]
refinement-costs: 7.01
refinement-costs-architect: 2.60
refinement-costs-manager: 3.93
refinement-costs-po: 0.48
---

## Why

A creature notices her only within its `detectionRadius` or its territory
(`Creature.swift`, `noticesPlayer`), and being hit changes neither. Most radii
are 15 to 50 cells, the view's long edge is 509 cells and shots have no range
limit unless a blueprint sets one. A hit makes a neutral creature `provoked`
and alerts pack mates, but the creature that was hit is left as it was
(`alertPackMates` skips the victim). She can stand off and kill it while it
wanders. A hit must bring it, and the pack it alerts, after her. PLAN.md
pillar 3 (Hostile caves).

## Scope

Stated choices (not owner directions, each cheap to change): the hunt lasts
1800 ticks (30 seconds), long enough for a basher to cross about 200 cells, and
a hunter ignores other creatures until it ends.

- Trigger: a living creature that takes damage from her projectile or her own
  blast, by the existing test that sets the player as `AlertSource.player`
  (`CreatureTick.swift`; scaled damage above zero, so an armor-absorbed hit
  counts and an immune hit does not). It hunts her for 1800 ticks. Another such
  hit restarts the time.
- If it was idle or wandering, it is in `.chase` at the end of the hit tick.
  A wind-up, attack or stun finishes as today. The time runs down also while
  frozen or stunned.
- While hunting it targets her, drops any creature lock, and does not give up
  for distance. Afterwards today's rules apply, including the give-up delay.
  Melee kinds otherwise prefer a hostile creature over a distant player
  (`selectTarget`), so the hunt has to override the target, not only the delay.
- Living pack mates that her hit already alerts (`Creature.packAlertRadius`)
  hunt for the same time, also when the hit kills the victim.
- Stationary turrets never hunt and never leave their place, as victim or mate
  (today a pack alert can set one to `.chase`).
- A creature that is hurt, as `creature-flee-when-hurt` defines it, starts no
  hunt, and starting to flee ends one.
- Attack and movement rules are unchanged.
- The remaining time is state: in the digest of both runs through a tail
  written only while it is above zero, and saved in the Cave Run save with the
  other creature relation state. Streamed saves hold no creatures, and
  unloading a creature ends its hunt. Bump `SaveCodec.rulesVersion` once.
- Update `docs/interfaces/creatures.md`,
  `docs/interfaces/cave-world-and-cave-run.md`, `docs/interfaces/save-format.md`
  and the creature relations decision in PLAN.md.
- Non-goals: searching at a last seen position, new paths, climbing, jumping or
  streamed pathing (`streamed-creature-pathing`; do not wait for it), changed
  detection radii, speeds, damage, attack range or line of sight, sounds and
  visual cues, hunts from fire or acid cells, burning or poison ticks,
  gunpowder chain blasts (they have no owner) or other creatures.

## Acceptance

Tests use hand-built layouts.

- [ ] On a flat open floor, an idle basher shot from 60 cells away is in
      `.chase` at the end of the hit tick and at least 30 cells closer 300
      ticks later.
- [ ] A basher shot from 200 cells on a flat open floor gets within its
      detection radius before the hunt ends.
- [ ] With her kept beyond `loseInterestRadius` after a hit at tick T, it is
      still chasing at T+1800 and wandering by T+1861. A second hit restarts
      the time.
- [ ] Her blast starts a hunt, and so does a hit that armor absorbs. An immune
      hit, burning, lava, a gunpowder chain blast, another creature's shot or
      bite and a hit on a hurt creature start none.
- [ ] A creature that starts to flee stops hunting.
- [ ] A neutral creature shot from afar is provoked and hunts.
- [ ] A melee creature with a hostile creature inside its detection radius, or
      already locked on one, targets her while hunting and picks targets as
      today afterwards.
- [ ] A ranged kind and a caster kind hunting from afar approach on a flat
      floor and fire only once she is in range and in sight.
- [ ] Pack mates within the alert radius hunt, also when the hit kills the
      victim; mates beyond it do not. A turret, as victim or mate, does not
      move.
- [ ] A shot starts a hunt in the Cave Run and in the streamed run.
- [ ] A Cave Run save taken mid-hunt resumes to equal per-tick digests, and
      decoding rejects an out-of-range time or a time on a dead creature.
- [ ] Two streamed runs with equal inputs keep equal digests during a hunt,
      with one worker and with several.
- [ ] Digests of populations with no hunt do not change. Each golden or
      scenario fingerprint that moves is re-recorded and named in `## Result`.
- [ ] A showcase scenario `shot-creature-hunts-back`: a basher about 60 cells
      away takes one shot that sets nothing on fire and closes to within its
      detection radius, with a test that both happen within the time box.
- [ ] `## Result` states that streamed-run hunters can stall at one-cell bumps
      until `streamed-creature-pathing` lands.

## Result
