---
id: spell-hit-damage
title: Give each spell its own hit damage, dealt once per creature
status: planning
priority: 37
complexity: 6
track: noita
depends: []
blocked-by: []
areas: [spells, sim-rules, entities, streaming, sandbox-scenarios]
runner: claude
---

## Why

PLAN.md pillar 2 (Spellcraft): which spell is in the wand should decide how hard
it hits. Today it does not. `Sources/SimulationCore/Session/CreatureTick.swift`
takes the damage of a hit from the victim, `CreatureSpecies.projectileDamage`,
and adds only the modifier bonus. That has three odd results:

- Ten species have the value 0: chargeshade, healmender, cowardmite,
  suicidegrub, smallworm, largeworm, broodmaw, broodmite, splitwing and
  splitling. A shot without a damage modifier takes no health from them. Six of
  the ten are in the Cave Run roster (`CaveBiomeRoster.swift`): chargeshade,
  healmender, cowardmite, suicidegrub, broodmaw and splitwing.
- basher, spitling and turretmoth lose 2 per hit where a crawler loses 1.
- A hit counts on every tick the path touches the body. A firebolt moves 1 cell
  per tick, so it hits a 4 cell wide body on about 4 or 5 ticks. A magic missile
  moves 4 cells per tick and hits on 1 or 2. The slower shot does more damage by
  accident. These counts follow from speeds and widths; they were not measured.

The boss already counts each shot once (`BossEncounter.takeHits`).

## Scope

- A base hit damage on `ProjectileBlueprint`, set for every projectile spell in
  `RecipeRegistry.swift` and for every creature shot blueprint. It replaces
  `CreatureSpecies.projectileDamage`, which is deleted with its uses in tests
  and docs.
- One shot hurts one creature at most once in its flight, for player and
  creature shots. The memory of who was hit is derived run state and ends with
  the shot. It is not saved, because shots in flight are not.
- Damage of a hit is the spell's base damage plus the modifier bonus. Glass
  cannon still doubles the player's own hits. Defense profiles, armor, damage
  types, statuses and provoking keep their rules.
- First values: before changing anything, record casts to kill for each spell
  against each rostered species. Choose the values so that a plain firebolt
  kills a crawler in no more casts than before. Assumption: spells with a
  higher mana cost hit harder, except where a blast or the material they leave
  is the point of the spell.
- Same rule in Cave Run and the Streamed Run, which share `CreatureTick`.
- `SaveCodec.rulesVersion` goes up by one from its value on `main`, and the
  streamed version if its own rule asks for it.
- Update `docs/interfaces/spells-crafting.md`, `creatures.md` and the glass
  cannon formula in `cave-world-and-cave-run.md`.
- Showcase: three different spells, one cast each, at three equal creatures that
  lose visibly different health, then a plain spell that kills a cowardmite.
- Non-goals: shots stopping at creatures (`shots-go-off-at-creatures`),
  steering (`homing-shots-steer`), damage against the player
  (`creature-shot-damage-tuning`), the boss's flat damage per shot, explosion
  damage, the values of `damage_plus` and `heavy_shot`, new spells, species
  health, new HUD numbers.

If `homing-shots-steer` merges first, its hit uses the spell's value. If this
goal merges first, that goal reuses the once per creature memory.

## Acceptance

- [ ] A test loops over every projectile spell without a modifier flag and finds
  a stated base damage. A spell meant to do none is listed by name with a reason.
- [ ] A test loops over every species: a plain firebolt lowers the health or
  armor of each one that is not immune to its damage type.
- [ ] A firebolt that crosses a 4 cell wide body lowers its health on exactly one
  tick, and so does a magic missile.
- [ ] One shot through two creatures in a row hurts each of them once.
- [ ] Two different spells take different health from the same species, equal to
  their blueprint values after the defense profile.
- [ ] `damage_plus`, `heavy_shot` and glass cannon give the documented sums for
  one hit, with creature shots not doubled by glass cannon.
- [ ] Damage to the player and to the boss is unchanged.
- [ ] One test in Cave Run and one in the Streamed Run show the same damage.
- [ ] Two runs with the same seed and inputs give the same digest.
- [ ] No use of `CreatureSpecies.projectileDamage` is left in sources, tests or
  docs.
- [ ] `## Result` holds the casts to kill table before and after, and says which
  species became easier or harder.
- [ ] The showcase shows the different damage within its time box.
