---
id: creature-bodies
title: Creatures with real bodies, ragdoll deaths and severable limbs
status: todo
priority: 10
complexity: 2
epic: creatures
depends: [creature-anatomy, creature-figures, creature-individuals, boss-as-creature, creature-ragdoll-remains, creature-remains-decay, creature-knockouts-and-freezing, creature-joint-severing, witch-knockouts-and-severing]
blocked-by: []
areas: [entities]
runner: claude
group: creature-bodies
---

## Why

All creatures should have visuals, be animated ragdolls and have severable limbs (project owner).

Decided by the project owner:

- A creature can lose a limb, stay alive and be weaker for it.
- Every joint can be severed, not just whole limbs: a leg with a hip and a knee can come off at either.
- A living creature can be stunned or knocked unconscious, and then goes limp.
- A frozen creature's body freezes too, and falls like a solid object.
- Corpses and limbs are part of the world. They bleed while they have blood left, dry out, rot, and burn slowly near fire.
- Old saves may stop loading; the game is in development.
- There is no "the boss". A boss is a sturdier creature under the same rules.
- Kinds differ in strength and in the force needed to sever a limb.
- No two spawned creatures are identical: size, legs, strength and other stats vary, noticeably but not extremely.
- The witch gets the same treatment, in a goal after her own ragdoll goals.

## Scope

Parent umbrella goal. The sub-goals in `depends` deliver it in that order. Approved assumptions:

1. **Blasts get weaker towards their edge**, for every body, the witch included (owner, 2026-12-30: the damage system
   is consistent for everything alive). `creature-burn-rate` makes a blast cost `min(45, 6 x radius)` HP; close to the
   centre it keeps that amount and it falls off towards the rim, so a blast can knock out or maim without always killing.
2. **Level 8 keeps its closed arena, locked exit and reward.** An ordinary Facet Regent creature guards it. The health bar
   stays and works for any kind marked to show one.
3. **The witch can lose limbs too.** A lost leg slows her, a lost wand arm slows casting, and a limb grows back after about a minute.
4. **Blood puddles on the ground stay as they are today.** Bodies and limbs dry out, puddles do not.

### Rules

All numbers are first values, tuned in the goal that adds them.

**Bodies.** Eight body plans cover all 25 kinds. Each kind adds its own sizes, colours and details.

| Plan | Kinds | Jointed parts besides head and trunk |
|---|---|---|
| Crawler | crawler, basher, scuttler, crystalstalker, broodmaw, broodmite, cowardmite, splitling, minion | legs, jaw |
| Hopper | bounder, skitter | legs, jaw |
| Winged | emberwing, spitling, burstback, turretmoth, healmender, splitwing | wings, jaw or spitter; healmender: feelers |
| Upright | chargeshade, hexmage, summoner | arms, legs |
| Finned | slimeskimmer | fins, tail, jaw |
| Grub | suicidegrub | legs |
| Worm | smallWorm, largeWorm | every segment |
| Regent | facetRegent | crystal arms |

**Individuals**

| Trait | Range around the kind's normal value | What it changes |
|---|---|---|
| Size | 85 to 115 % | drawn size, health, blood; the collision box in whole cells, so only kinds about 4 cells or wider change it |
| Legs, wings, fins | 80 to 120 % | drawn length and thickness, movement speed |
| Strength | 75 to 130 % | bite and shot damage, force needed to knock it out or sever a joint; stronger ones have visibly thicker limbs and jaws |
| Colour | slight shade shift | looks only |

- Traits are set at spawn from the run's seed, so the same seed gives the same creatures. Worms also vary in length.
- Health is counted in thousandths, as the witch's is (`creature-health-thousandths`). With 2 or 3 whole points a 15 %
  difference would disappear; in thousandths a tough crawler takes one shot more than a weak one. The average creature stays
  as strong as today.

**Stunned, unconscious, frozen**

| State | Cause | Body | Lasts |
|---|---|---|---|
| Stunned | a blast that hurts it, or electricity while wet (both as today) | goes limp and falls | 60 ticks, as today |
| Unconscious | one projectile, blast or bite that takes about half its maximum health, more for strong individuals | goes limp and falls | 180 ticks |
| Frozen | frost while wet, or ice contact while wet (as today) | locks in its current pose and falls as one solid piece: it tips, slides and lands | 120 ticks, as the witch; fire thaws it |

- The hit or blast that caused it also throws the body. Later blasts push it again. Flyers drop out of the air.
- It cannot move or attack in any of the three. Today a stunned creature can still attack.
- It really is where it lies: hits, fire and acid use the cells its fallen body covers, and it wakes up there.
- Afterwards it gets up over about 20 ticks. For 90 ticks after that, a new stun only stops it from moving, so blasts cannot
  keep it down forever. Freezing always works.
- If there is no room to stand, it stays down until there is, for at most 300 ticks. Then it stands at the last place it fitted.
- Frozen wins over limp. If it is still stunned when it thaws, it goes limp. A creature that dies frozen stays stiff until it thaws.
- A worm inside solid ground stops where it is; in the open it falls like the others.

**Severing**
- Every joint is a possible cut. Cutting one takes off everything beyond it: a hit at the knee takes the lower leg, a hit at
  the hip takes the whole leg. What is left can be cut again higher up.
- Projectiles, blasts and creature bites damage the nearest joint still attached. Fire, acid, poison and fully resisted or
  absorbed hits do not. Creature health and damage taken do not change.
- **Force needed:** each joint has a toughness, from the kind, the thickness of the joint and the individual's strength. Damage to
  it adds up, but a hit below a fifth of the toughness leaves no mark.

| Strength | Kinds | Basic shots to part a thin joint, a thick joint |
|---|---|---|
| Frail | skitter, scuttler, cowardmite, splitling, minion, slimeskimmer | 1, 1 |
| Ordinary | all others | 1, 2 |
| Sturdy | basher, burstback, crystalstalker, turretmoth, broodmaw, summoner | 2, 3 |
| Massive | largeWorm, facetRegent | 6, 10 |

- On a standing creature the joint is chosen from the hit cell and a fixed region of the collision box, never from the drawn
  pose. On a fallen body it is the joint nearest to the hit.
- **Neck and spine:** cutting these would kill, so they only part on the killing hit or on a corpse.
- **Legs, wings, fins:** movement slows by the share of their segments that is gone; with none left it crawls at a quarter speed.
- **Jaw, spitter, arms, feelers:** the pause between attacks grows by the share that is gone, up to double. Once every one has
  lost its working end (hand, jaw, tip), the attack stops, healing, summoning and casting included, and the creature flees.
- **Worms:** cut at any segment behind the head, the worm goes on shorter.
- Joints also give way while it is limp or frozen.

**Death and loose parts**
- The killing hit throws the body away from its source and parts the struck joint. A blast can part several.
- Corpses and loose parts can be cut again at any joint they still have.

| Stage | When | What you see |
|---|---|---|
| Bleeding | until its blood is gone | drips cells of the kind's own fluid from each cut, about one every half second |
| Dry | about 20 seconds after it bled out | darker and duller; burns faster |
| Rotting | from about 1 minute | sags and greys, flesh thins, bone shows |
| Gone | about 3 minutes | falls apart into bone cells |

- **Blood:** each creature has a limited supply, the blood cells its kind leaves today. A stump on a living creature uses it up too,
  at no health cost. A severed part takes its share. A creature that has bled out leaves a corpse that does not bleed.
  Kinds without blood never drip.
- **Fire:** a body next to fire chars segment by segment, about 10 seconds for a fresh body and 5 for a dry one, with small flames
  that can spread, and leaves ash and bone. Lava and acid take about 2 seconds. Loose corpse cells burn slower too.
- Loose corpse cells also rot away. Bone stays.
- A creature leaves at most 24 cells in total, as today; the much larger Regent at most 60.
- At most 64 bodies and parts lie around at once. Past that, the oldest falls apart into cells. A body at rest costs no physics until something disturbs it.

Closing pass after the sub-goals: the interface docs state these rules once, and nothing left over from the split remains.

## Acceptance

- All sub-goals are merged.
- `docs/interfaces/` states the rules above with their tuned values.
- 162 living creatures plus 64 bodies, once all standing or resting and once all falling, compared with today against the 8 ms p95 tick budget. Local Mac numbers only, not iPhone evidence.
