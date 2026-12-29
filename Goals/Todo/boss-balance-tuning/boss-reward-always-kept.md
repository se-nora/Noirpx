---
id: boss-reward-always-kept
title: Always give the player the boss reward
status: todo
priority: 32
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [sim-rules, persistence-core]
runner: claude
group: boss-balance-tuning
---

## Why

Defeating the level-8 boss can give nothing. A player who walks or falls into
the exit after the kill without touching the reward leaves it behind, and with
24 wand parts carried the core part cannot be picked up at all (PLAN.md
pillar 4).

## Scope

One rule: a boss reward always reaches the player.

- When a level completes, every boss reward still lying in the world is paid
  through the ordinary `collect`, then its pickup and id are removed, so it is
  paid once, also across save and load. The band rule and
  `requestLevelComplete` share this.
- A boss reward ignores the carried-part limit (`CaveRun.maxCarriedParts`, 24),
  on touch and at completion. Ordinary parts are still refused at 24 or more.
- The save limit on carried parts (`RunSaveState.swift`, `SaveCodec.swift`,
  the comment in `SaveError.swift`) becomes 24 plus the parts in one boss
  reward, derived from `bossRewardDrops`. The byte layout does not change.
- The direct grant in `advanceBoss` for a player already on the exit band goes:
  completion later in the same tick covers it.
- Bump `rulesVersion` by one; older saved runs are refused as with every rules
  change. Re-record the version pins in the save tests.
- Docs: `docs/interfaces/cave-world-and-cave-run.md` (defeat and reward,
  pickups), `docs/interfaces/save-format.md` (wand parts block, rules version).
- If `boss-as-creature` has landed first, the same rule applies to its guarded
  arena's reward.

Non-goals: fight balance (`boss-balance-tuning`), pickup cues and sounds,
ordinary loot lying in the world (still left behind), raising the limit for
ordinary parts, the streamed run's guard.

## Acceptance

- Tests: kill from the main floor, then walk, and separately fall, into the exit
  without touching the reward. The next level or sanctuary has the full gold
  payout and the core, with and without `.noSanctuary`.
- Test: kill from the exit band with 24 parts carried. Gold is paid and 25 parts
  are carried.
- Test: with 24 parts, touching the core collects it while an ordinary part is
  still refused.
- Test: `requestLevelComplete()` after the defeat pays the same reward.
- Test: the reward is paid exactly once: after a touch, at completion, and after
  saving and loading between defeat and exit. Dying on the tick that would
  complete the level pays nothing.
- Test: a 25-part run saves and loads unchanged; 26 parts are refused on encode,
  decode and restore (replaces the current rejection of 25 in
  `WandPartSaveTests`).
- The `boss-facet-regent` fingerprint is unchanged.
- No showcase scenario: the payout lands on the tick the level ends, so there is
  nothing to watch. `## Result` says so, and states in one line that the boss's
  core can be a 25th carried part, so the owner can reverse it.

## Result

Not started.
