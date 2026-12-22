---
id: ragdoll-wand-detach
title: Hits knock the wand and hat away
status: todo
priority: 9
complexity: 5
track: noita
depends: [ragdoll-hat-detach, player-knockback]
blocked-by: []
areas: [character, ragdoll, rendering, renderer]
runner: claude
group: ragdoll-attachments
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): being bitten, shot or blasted knocks the wand out of the
witch's hand as well as the hat off her head.

## Scope

- The wand is held or free, visually only. A free wand is a small body on the detached-body path that
  `ragdoll-hat-detach` built, with the same cosmetic rule, return conditions and drawing. Casting, cast origin,
  mana, cooldowns and inventory do not change, and the visual wand is never a `PickupEntity`, loot or an
  inventory item. It is back in her hand on any tick a cast fires, so no published frame shows a cast with an
  empty hand.
- Triggers for both pieces: blasts reaching the body, knockback from `player-knockback`, and hits (a creature
  bite or a projectile reaching the player). Hazard and status damage ticks detach nothing.
- A piece leaves away from the source. Where knockback or a hit does not yet expose its direction, add it as a
  tick output that is not saved and not in any digest; damage and knockback rules stay as they are. Both
  `CaveRun` and `StreamedRun`.
- If `ragdoll-wand-light` has merged, the wand-tip light follows the free wand.
- Non-goals: a dropped wand that stops casting (it would need saved state and a `rulesVersion` bump), wind,
  pushing materials.

## Acceptance

- Forcing the wand off in one of two otherwise identical runs leaves projectiles, mana, cooldowns, inventory,
  loot, `sessionDigest`, `stateDigest` and save bytes equal on every tick.
- A knockback or hit from the right sends both pieces left, and from the left sends them right. A hazard or
  status damage tick leaves both attached.
- A blast reaching the body takes off the wand and the hat.
- A cast fired while the wand is free shows it held on that tick's published frame.
- For the wand, as for the hat: identical joints across replays; comes to rest and falls when its floor goes;
  never inside a blocking cell; recovered by overlap after 30 ticks or after 1800 ticks; held again on leaving
  the simulated region, level change, sanctuary, restart and load without a smeared frame; drawn away from the
  witch in Metal and CPU capture within 2/255; no per-tick allocation; no version bump.
- Showcase scenario: a hit knocks the wand and hat away, they come to rest, and a cast brings the wand back; a
  test confirms this within the time box, and the rendered MP4 path is part of the QA evidence.
