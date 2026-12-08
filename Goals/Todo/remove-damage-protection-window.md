---
id: remove-damage-protection-window
title: Remove the damage protection window; Noita-like damage rates
status: todo
priority: 1
complexity: 4
track: noita
runner: claude
depends: [creature-projectile-player-damage]
blocked-by: []
areas: [sim-rules, character, persistence-core]
---

## Why

Owner decision (2026-12-09): "it should hurt on every tick, the protection
window has to go instead". Cave Run makes the player immune for 30 ticks after
any hit, so a hit just before landing cancels even a lethal fall.

Owner direction (2026-12-09): this is meant to be a cruel game; "adjust those
damages to be similar to noita".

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
- Creature and worm contact: 0.25 HP per damage unit per tick (the strongest
  overlapping creature, as now).
- Creature projectile hit: 7 HP per damage unit.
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
least 20 frames apart and early shots about 6 to 7 HP (enemy data files).
Thrown TNT, dynamite and bombs cost the player about 18, 22 and 44 HP. The
explosion formula, its radius cutoff, the 2-cell minimum and the falling-ice
value are our own choices fitted to those, not Noita rules.

## Acceptance

- Submerged in lava a 100 HP player dies on tick 16, in acid on tick 10.
- Touching fire costs 1 HP about every 30 ticks and never nothing over a
  second.
- One creature of contact damage 1 touching continuously costs 15 HP per 60
  ticks.
- A radius-3 explosion costs 18 HP.
- A lethal fall kills even when the player was hurt on the tick before landing.
- No `damageProtectionTimer` left outside history and save migration notes.
- Save and restore while standing in a hazard gives the same health as an
  uninterrupted run.
- A showcase scenario shows health falling tick by tick in a hazard.
- `scripts/checks.sh <worktree> --full` passes.

## Result
