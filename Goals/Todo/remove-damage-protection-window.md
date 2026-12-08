---
id: remove-damage-protection-window
title: Remove the damage protection window; damage applies every tick
status: todo
priority: 1
complexity: 3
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

## Scope

- Remove `CaveRun.damageProtectionTimer` and every gate on it: contact,
  explosion, falling ice, material, fall, and the creature projectile damage
  added by `creature-projectile-player-damage`. Hard cutover, including the
  saved field (bump the save format as `docs/interfaces/save-format.md`
  requires), tests and docs.
- Continuous sources (material overlap, creature and worm contact) hurt on
  every tick. Keep their damage per second: what was 30 HP per damage unit
  every 30 ticks becomes 1 HP per damage unit every tick. This rate is an
  assumption made when writing the goal, not an owner decision; without it
  fire would kill from full health in 4 ticks.
- One-off events (explosion, falling ice, projectile hit, fall) keep their
  damage per event and always apply. Events in the same tick add up.
- Immunity perks keep working. Sanctuary still takes no damage.
- Check consumers that react to each hit (damage flash, sound, HUD, death
  cause) still behave with a hit on every tick.
- Update the protection-timer wording in the `streamed-run-vitals-core` goal.
- Beacon Run has its own cooldown and is not reachable from the app: unchanged.

## Acceptance

- Standing in lava, fire or acid lowers health on every tick; 100 HP lasts 100
  ticks.
- Creature contact lowers health on every overlapping tick at its damage units.
- A lethal fall kills even when the player was hurt on the tick before landing.
- No `damageProtectionTimer` left outside history and save migration notes.
- Save and restore while standing in a hazard gives the same health as an
  uninterrupted run.
- A showcase scenario shows health falling tick by tick in a hazard.
- `scripts/checks.sh <worktree> --full` passes.

## Result
