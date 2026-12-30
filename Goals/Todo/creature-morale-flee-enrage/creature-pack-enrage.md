---
id: creature-pack-enrage
title: Enrage pack mates when one of them dies
status: todo
priority: 40
complexity: 6
epic: creatures
depends: [creature-flee-when-hurt, creature-windup-cue]
blocked-by: []
areas: [entities, creature-ai, rendering, renderer]
group: creature-morale-flee-enrage
runner: claude
---

## Why

Killing one creature of a pack changes nothing for the others. A short, visible
rage makes the order of kills matter. PLAN.md pillar 3 (Hostile caves).

## Scope

Rule:
- When a creature with a `packId` dies, every living creature with the same
  `packId` whose center is within `Creature.packAlertRadius` (32 cells,
  Chebyshev) gets the existing `.berserk` status for 300 ticks (5 seconds, a
  named constant). A second death refreshes it to 300; it never stacks.
- Any cause counts: player, creature, terrain, or a suicidegrub's own blast.
  Death of age (`CreatureSpecies.lifetimeTicks`) does not.
- The signal is the list of deaths that `CreatureTick.advance` processes this
  tick, read at the end of the tick beside `alertPackMates`. It does not read
  `Creature.diedThisTick`, so it does not depend on
  `creature-died-flag-one-tick`. A mate that dies in the same tick is not
  enraged. The rage acts from the next tick.
- Rage alone does not start a chase or choose a target. Pack alerts do that.

Effect:
- A bite does double damage, as `.berserk` already does.
- Attacks with a wind-up set half of `attackCooldown` (integer division) when
  they finish. Most Cave Run packs are flyers that shoot, so a bite bonus alone
  would rarely show. Wind-ups keep their length, so the warning stays fair.
  A caster's wand keeps its own pace.
- An enraged creature is not "hurt" in the sense of `creature-flee-when-hurt`,
  so it does not flee.
- The status source is a new last `StatusSource` case, `packDeath`.

Look: an enraged flag on `RenderCreature`, taken from the published statuses,
drives a steady red tint through the path that `creature-windup-cue` adds. It is
distinct from the hit flash, the frozen tint and the wind-up cue, and a wind-up
stays readable on an enraged creature. The exact color is a first choice.

Statuses are already saved and hashed, so there is no save or digest layout
change. Bump `SaveCodec.rulesVersion` once. The rule needs only `packId`: it
works in Cave Run now and in the streamed world once `streamed-creature-packs`
gives mates an id.

Non-goals: movement speed, packs for more species, sound, a HUD element, other
uses of `.berserk`.

## Acceptance

- [ ] A mate at 32 cells is enraged and one at 33 is not. A creature of the same
      species with another `packId` or none is not. The status lasts 300 ticks
      and is gone after that.
- [ ] Tests cover death by player shot, creature bite and lava. Death of age
      gives no rage. Two mates that die in one tick enrage a third once.
- [ ] A bite does double damage while enraged and normal damage afterwards.
- [ ] A test loops over every species that survives its wind-up attack and has
      an `attackCooldown` above 0: the cooldown set after the attack is halved
      while enraged and full otherwise.
- [ ] A hurt enraged scuttler chases, and flees when the rage has ended.
- [ ] A frozen or stunned mate is enraged and still does not act.
- [ ] A Cave Run save taken mid-rage resumes to the same per-tick
      `sessionDigest`. Same seed and inputs give the same digests with one
      worker and with several.
- [ ] A headless render test shows that an enraged creature differs from the
      same creature idle, hit-flashed, frozen and winding up. Metal and CPU
      agree within 2/255. Other creatures draw unchanged.
- [ ] `SaveCodec.rulesVersion` is bumped. Every moved golden or fingerprint is
      re-recorded and named in `## Result`.
- [ ] A showcase scenario kills one pack mate and shows the other enraged,
      attacking and calm again, with a test that pins each event.
- [ ] `docs/interfaces/creatures.md`, `docs/interfaces/save-format.md`, "Creature
      relations and pack alerts" in `docs/interfaces/cave-world-and-cave-run.md`
      and the relations decision in PLAN.md state the rule.
