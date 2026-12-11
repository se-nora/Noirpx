---
id: remove-damage-protection-window
title: Remove the damage protection window; Noita-like damage and bites
status: inprogress
priority: 1
complexity: 5
track: noita
runner: claude
depends: [creature-projectile-player-damage]
blocked-by: []
areas: [sim-rules, character, persistence-core, entities]
---

## Why

Owner decision (2026-12-09): "it should hurt on every tick, the protection
window has to go instead". Cave Run makes the player immune for 30 ticks after
any hit, so a hit just before landing cancels even a lethal fall.

Owner direction (2026-12-09): this is meant to be a cruel game; "adjust those
damages to be similar to noita".

Owner decision (2026-12-09): creature contact becomes separate bites with a
pause per creature; "creature damage should be defined by the creatures. some
creatures may even be harmless in melee".

## Scope

- Remove `CaveRun.damageProtectionTimer` and every gate on it: contact,
  explosion, falling ice, material, fall, and the creature projectile damage
  added by `creature-projectile-player-damage`. Hard cutover, including the
  saved field (bump the save format as `docs/interfaces/save-format.md`
  requires), tests and docs.
- Damage below 1 HP accumulates exactly (integer fixed point, thousandths of
  an HP), is deterministic and is saved. Displayed health stays whole HP.
- Material damage is per body cell touching it, every tick, summed over
  materials, and ignored when fewer than 2 damaging cells touch the body.
  Per cell per tick: lava 0.142 HP, acid 0.236 HP. Fire is not per cell: any
  contact costs 0.033 HP per tick.
- Each species defines its own attack values in HP, in the species catalog:
  melee bite damage, bite pause in ticks, and projectile damage. Zero melee
  damage means harmless to touch. This replaces damage units for hits on the
  player.
- Melee is a bite: on contact a creature bites at once, then cannot bite again
  for its pause. The pause belongs to that creature, never to the player, and
  is saved. Different creatures bite independently and their damage adds up. A
  worm is one creature: one bite per pause however many segments overlap.
  Berserk doubles the bite; a blocked attack still does nothing.
- Starting values (bite HP / pause ticks / projectile HP; 0 = none):
  crawler 6/20/7, basher 14/30/14, scuttler 6/20/7, bounder 6/20/7,
  skitter 6/20/7, emberwing 6/20/7, slimeskimmer 6/20/7,
  crystalstalker 14/30/7, spitling 0/0/14, chargeshade 14/30/0,
  burstback 0/0/7, turretmoth 0/0/14, healmender 0/0/0, cowardmite 0/0/0,
  suicidegrub 0/0/0, smallworm 6/20/0, largeworm 17/30/0, broodmaw 14/30/0,
  broodmite 6/20/0, splitwing 6/20/0, splitling 0/0/0. A species' zero follows
  its current zero damage units.
- Explosion: 6 HP per cell of blast radius, at most 45 HP, to a body within
  the radius; nothing outside it. Replaces `(power - distance)` units.
- Falling ice: 10 HP per damage unit.
- Fall damage: unchanged (set by the owner in `fall-damage-accumulation`).
- One-off events always apply and events in the same tick add up.
- Immunity perks keep working. The max-health perk bonus stays 30 HP.
  Sanctuary still takes no damage.
- Check consumers that react to each hit (damage flash, sound, HUD, death
  cause) still behave with damage on every tick.
- Update the protection-timer wording in the `streamed-run-vitals-core` goal.
- Beacon Run has its own cooldown and is not reachable from the app: unchanged.
- Out of scope: staying on fire after leaving the flame (see
  `player-status-effects`).

## Where the numbers come from

Noita gives the player 100 HP. Lava and acid hurt every frame, linearly in
touching cells, about 380 and 640 HP per second when submerged
(<https://noita.wiki.gg/wiki/Min%C3%A4>); the per-cell rates above give the
same submerged totals for a 5 x 9 body. Burning costs 2% of max HP per second
(<https://noita.wiki.gg/wiki/On_Fire>). Early melee hits are 5 to 10 HP at
least 20 frames apart (up to 17.5 HP for stronger ones) and early shots about 6 to 7 HP (enemy data files).
Thrown TNT, dynamite and bombs cost the player about 18, 22 and 44 HP. The
explosion formula, its radius cutoff, the 2-cell minimum and the falling-ice
value are our own choices fitted to those, not Noita rules.

## Acceptance

- Submerged in lava a 100 HP player dies on tick 16, in acid on tick 10.
- Touching fire costs 1 HP about every 30 ticks and never nothing over a
  second.
- A crawler touching continuously costs 6 HP at once and again every 20 ticks.
- Two crawlers touching on the same tick cost 12 HP.
- A species with 0 bite damage never lowers health by touching.
- Save and restore during a bite pause gives the same next bite tick.
- A radius-3 explosion costs 18 HP.
- A lethal fall kills even when the player was hurt on the tick before landing.
- No `damageProtectionTimer` left outside history and save migration notes.
- Save and restore while standing in a hazard gives the same health as an
  uninterrupted run.
- A showcase scenario shows health falling tick by tick in a hazard.
- `scripts/checks.sh <worktree> --full` passes.

## Result

Merge summary: the Cave Run damage protection window is gone. Every damage
source now subtracts its own HP each time it applies: lava and acid per cell,
fire at about 1 HP per 30 ticks, creature bites with a per-creature pause of 20
ticks, and flat explosion damage by blast radius. Health is stored in
thousandths of HP and shown rounded up. Save format is v6 and the rules version
is 22; older saves are rejected with an explicit error. A lethal fall now kills
even when the player was hurt the tick before (the new test fails on the old
code). New showcase scenario: `hazard-damage-ticks`, with the health number in
its caption (an opt-in caption field; other scenarios keep theirs).

Decisions taken while specifying:
- The rules version bump also rejects Beacon v1 saves (version 21). Beacon Run
  is not reachable from the app and its behaviour is unchanged.
- Creature explosion damage is unchanged and still reads the last explosion of a
  tick; only the player takes damage from every explosion.
- Which shots already hurt the player is neither saved nor digested.
- A level change keeps the health fraction; a full heal clears it.

Moved reference values: two `CreatureDefensesTests` digests, the
`testPhasedReplayCrossSeed_256x128` golden (health only: 6 HP bites every 20
ticks instead of one 30 HP hit followed by protection) and the 14 older
scenario fingerprints (the digest now holds health in thousandths and the bite
pause).

Unverified:
- Nobody has watched the showcase video; falling health is covered by tests.
- Health loss and the damage flash were not seen in the running app (no
  headless route puts the player in a hazard).
- The behaviour inside the 14 re-recorded scenarios was not inspected.
- Balance and feel, physical iPhone, touch input and live audio.
