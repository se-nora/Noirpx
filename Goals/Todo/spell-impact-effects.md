---
id: spell-impact-effects
title: Ice and water impacts take heat away, and every spell impact has a purpose
status: todo
priority: 39
complexity: 5
epic: spells-and-wands
depends: [projectile-impact-light-publication, material-thermal-model]
blocked-by: []
areas: [sim-rules, spells]
runner: claude
refinement-costs: 2.49
refinement-costs-general-purpose: 2.35
refinement-costs-manager: 0.14
---

## Why

Owner rule (2026-12-29): effects are welcome, but none may be without a purpose. A magic effect gives
light, adds heat, takes heat away or does whatever fits its type. Most impacts already do; an ice shard
does not take heat from anything. Owner on ice (same day): it should freeze water and warm up by doing
so, and harden lava only in a way that makes sense. material-thermal-model brings that exchange of
heat; this goal makes the spells use it. Serves PLAN.md pillars 1 and 2.

## Purpose per spell

"Today" is what the code does (`RecipeRegistry`, `Simulation.advanceProjectiles`, the material
behaviours). Every footprint replaces the cells it covers, except indestructible ones. "Light" comes
from projectile-impact-light-publication.

| Spell | Impact today | Purpose | Work here |
|---|---|---|---|
| firebolt | 3x3 fire; spreads to flammable cells, melts ice, boils water | gives heat, ignites, light | test |
| lava_lob | 3x3 lava and 4 fire cells; heats, ignites, boils water | gives heat, ignites, light | test |
| blood_boil | 3x3 blood and 4 fire cells; blood is flammable and burns | gives heat, ignites, light | test |
| steam_cloud | 13 steam cells; melts ice, condenses to water | gives heat, leaves water | test |
| ice_shard | column of 5 ice; takes no heat | takes heat away, freezes | **very cold ice** |
| waterjet | column of 5 water; fire boils it and burns on | puts out fire, wets | **cooled liquids**, test |
| acid_spray | ring of 8 acid; dissolves corrodible cells | dissolves matter | test |
| golden_touch | row of 7 gold | makes gold | test |
| magic_missile | 1 magic liquid cell; changes its neighbours' material, then is used up | transmutes, light | test |
| bomb, gunpowder_blast | blast, radius 4, power 140 | breaks terrain, heats neighbours, light | none, tested today |
| dig_bolt | digs in flight; nothing where it stops | digs | none, shows no impact effect |

The modifier spells have no projectile of their own and never hit anything.

## Scope

- No special freezing, hardening or fire-extinguishing rule: everything an ice shard or a waterjet does
  to heat follows from material-thermal-model.
- `SpellFootprintCell` gains an optional starting temperature. ice_shard places its ice at -150 °C
  (first value); all other cells keep their material's normal start.
- Where an ice_shard or waterjet cell lands on a liquid, the liquid stays and exchanges heat with that
  cell until both are level; the spell's cell is used up. Today it replaces the liquid, which would turn
  lava into ice for free. Make this a property of the footprint, not a check on spell ids. Other spells
  and other materials keep today's replacement.
- Adjust the -150 °C only if a shard does not visibly freeze water; report the measured counts of
  water frozen and lava hardened per shard.
- Bump `SaveCodec.rulesVersion` and `SimulationSnapshot.digestVersion` as `docs/interfaces/save-format.md`
  asks for a rule change. No migration code. Re-record only the goldens and scenario fingerprints that
  move, and list them with the reason.
- Put the purpose table in `docs/interfaces/spells-crafting.md`.

**Delivery order:** keep this one goal and wait for material-thermal-model. What does not need it is
only tests of effects that already exist; the visible part, light, ships earlier in
projectile-impact-light-publication.

**Out of scope:** the heat model itself (material-thermal-model), the player's temperature
(player-body-temperature), wet and frozen creatures (material-stains-and-coatings,
creature-knockouts-and-freezing), blast sparks (blast-sparks-ignite), dig_bolt's terrain tiers
(digging-bolt-terrain-tiers), homing and trails (flags that no code acts on today), new draw-only
particles.

## Acceptance

- One test per table row except the two marked "none" fires the real spell and shows its purpose in the
  world: heat or ignition, dissolved rock, gold, a changed material, or cooling.
- A test loops over the registry: every spell that can hit something has a footprint, a blast or
  digging, so a new spell without a purpose fails.
- An ice shard into a small 20 °C pool freezes some of its water, and the shard's ice is warmer
  afterwards by the heat it took.
- An ice shard into a large pool of fresh lava leaves it lava, cooler by what the shard took. Repeated
  shards into a small lava pool harden it, and never faster than the heat removed allows.
- An ice shard and a waterjet each put out burning wood they touch.
- Same-seed replay is identical, and a run saved and restored after an ice impact continues with the
  same digests as the uninterrupted run.
- 32 ice shards hitting in one tick are measured against the 8 ms p95 tick budget (local Mac figures
  only, not iPhone evidence).
- Showcase: a firebolt sets a wooden beam alight and an ice shard puts it out; a shard freezes part of a
  pool; several shards harden a small lava pool. A test pins each event inside the time box. Its MP4
  path is part of the QA evidence.
- `scripts/checks.sh --full` passes.

## Result
