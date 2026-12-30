---
id: spell-hit-damage
title: Give each spell its own hit damage, dealt once per creature
status: todo
priority: 37
complexity: 6
epic: spells-and-wands
depends: []
blocked-by: []
areas: [spells, sim-rules, entities, streaming, sandbox-scenarios]
runner: claude
refinement-costs: 3.21
refinement-costs-architect: 1.46
refinement-costs-manager: 1.75
---

## Why

PLAN.md pillar 2 (Spellcraft): which spell is in the wand should decide how hard
it hits. Today it does not. `Sources/SimulationCore/Session/CreatureTick.swift`
takes the damage of a hit from the victim, `CreatureSpecies.projectileDamage`,
and adds only the modifier bonus. That has these results:

- Ten species have the value 0: chargeshade, healmender, cowardmite,
  suicidegrub, smallworm, largeworm, broodmaw, broodmite, splitwing and
  splitling. A shot without a damage modifier takes no health from them, so
  they never catch fire from a plain hit either. Six of the ten are in the Cave
  Run roster (`CaveBiomeRoster.swift`): chargeshade, healmender, cowardmite,
  suicidegrub, broodmaw and splitwing.
- basher, spitling and turretmoth lose 2 per hit where a crawler loses 1.
- A hit counts on every tick the path touches the body. A firebolt moves 1 cell
  per tick, so it hits a 4 cell wide body on 5 ticks. A magic missile moves 4
  cells per tick and hits on 2. The slower shot does more damage by accident.
- The modifier bonus is summed over the shots of a tick and then multiplied by
  the number of hits: two `damage_plus` shots landing on one tick deal
  (1+10)*2 = 22, not 12.

A fire hit that takes health also sets the creature burning. After
`shared-status-and-contact-rules` burning costs a creature what it costs the
witch: 5 HP per second for 180 ticks, 14.94 HP per ignition. That still kills
every species with 8 health or less that is not fire-immune, over seconds; worms
survive it.

The boss already counts each shot once (`BossEncounter.takeHits`). These
findings come from reading the code; nothing was measured.

## Scope

- A base hit damage on `ProjectileBlueprint`, set for every projectile spell in
  `RecipeRegistry.swift` by the table below. Creature shots, payload children and
  draw-many copies are registry spells and use the same value (once
  `creature-burn-rate` lands, a creature shot deals the shooter's
  `shotHitPoints` to whatever it hits). It replaces
  `CreatureSpecies.projectileDamage`, which is deleted with its uses in sources,
  tests and docs.
- One shot hurts one creature at most once in its flight, for player and
  creature shots. The memory is keyed by projectile and creature, is derived run
  state, ends with the shot and is not saved. Payload children and draw-many
  copies are shots of their own and hit separately. A splitter's children count
  as new creatures.
- Each hit deals base damage plus that shot's own modifier bonus. Glass cannon
  counts the player's own hits twice. Hits of one damage type landing on one
  creature in one tick are added first, then go through the defense profile and
  armor once, as today. Statuses are applied once per hit instead of on every
  tick of contact. Burning rate and duration stay. The ten species can now be
  ignited, provoked and alerted by plain shots; that is intended.
- First values (rule: 0.3 x mana, rounded with halves up; half of that for
  `lava_lob`, whose lava ignites; 1 for the blast spells; 0 for `dig_bolt`,
  whose digging flight records no path):

  | Spell | Mana | Base damage |
  | --- | --- | --- |
  | firebolt | 10 | 3 |
  | waterjet | 8 | 2 |
  | steam_cloud | 8 | 2 |
  | ice_shard | 10 | 3 |
  | acid_spray | 12 | 4 |
  | blood_boil | 15 | 5 |
  | golden_touch | 18 | 5 |
  | lava_lob | 20 | 3 |
  | magic_missile | 22 | 7 |
  | gunpowder_blast | 25 | 1 |
  | bomb | 30 | 1 |
  | dig_bolt | 20 | 0 |

  Assumption: firebolt takes the lowest value that still kills a crawler by
  contact in one cast. Waterjet and steam cloud become much weaker against
  armor, and a bomb that flies through a crawler no longer kills it by contact
  (its blast still does; `shots-go-off-at-creatures` brings the blast to the
  creature).
- Before changing anything, record for each spell and each rostered species the
  contact damage of one crossing and the casts to kill, with burning and blasts
  in separate columns.
- Same rule in Cave Run and the Streamed Run, which share `CreatureTick`.
- `SaveCodec.rulesVersion` goes up by one from its value on `main`. The streamed
  format version does not change, because the layout does not.
- Update `docs/interfaces/spells-crafting.md`, `creatures.md` and the glass
  cannon formula in `cave-world-and-cave-run.md`.
- A projectile spell added by another goal (`skip-bolt-spell`, `rootwall-spell`,
  `bouncing-fuse-charge`, `creature-flask-throwers`) needs a base value: a named
  0 where that goal states no contact damage. Whichever merges second adds it.
- Showcase: three chargeshades (5 health, no armor), two casts each. Waterjet
  leaves its target alive, ice shard kills with the second cast, magic missile
  with the first. Then one waterjet kills a cowardmite. Creatures have no health
  bar, so the difference must show as deaths.
- Non-goals: shots stopping at creatures (`shots-go-off-at-creatures`),
  steering (`homing-shots-steer`), damage against the player
  (`creature-shot-damage-tuning`), burning rate, making digging shots hit
  creatures, the boss's flat damage per shot, explosion damage, the values of
  `damage_plus` and `heavy_shot`, new spells, species health, new HUD numbers.

If `homing-shots-steer` merges first, its hit uses the spell's value. If this
goal merges first, that goal reuses the once per creature memory.

## Acceptance

- [ ] A test loops over every projectile spell without a modifier flag and finds
  the base damage of the table. A spell meant to do none is listed by name with a
  reason.
- [ ] A test loops over every species: a plain firebolt lowers the health of
  each one whose fire multiplier is not 0, and leaves emberwing unhurt.
- [ ] A firebolt crossing a basher takes 3 health on the contact tick and
  nothing more by contact; later losses equal the burning damage alone.
- [ ] A magic missile crossing a 4 cell wide body lowers its health on exactly
  one tick.
- [ ] One shot through two creatures in a row hurts each of them once.
- [ ] A payload child hits a creature its carrier already hit.
- [ ] Two different spells take different health from the same species, equal to
  their blueprint values after the defense profile.
- [ ] One physical hit on a basher takes armor first, and no non-zero base value
  rounds to 0 on an armored species.
- [ ] `damage_plus`, `heavy_shot` and glass cannon give the documented sums for
  one hit, and two `damage_plus` shots landing on one tick deal 2 x (base + 5).
  Creature shots are not doubled by glass cannon.
- [ ] Damage to the player and to the boss is unchanged.
- [ ] One test in Cave Run and one in the Streamed Run show the same damage.
- [ ] Two runs with the same seed and inputs give the same digest.
- [ ] No use of `CreatureSpecies.projectileDamage` is left in sources, tests or
  docs.
- [ ] `## Result` holds the table of contact damage and casts to kill before and
  after, and says which species became easier or harder.
- [ ] The showcase shows the different damage within its time box.
