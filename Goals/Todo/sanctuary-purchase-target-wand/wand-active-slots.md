---
id: wand-active-slots
title: A bought wand takes a free wand slot
status: todo
priority: 12
complexity: 5
epic: spells-and-wands
depends: [active-wand-switch]
blocked-by: []
areas: [sim-rules, persistence-core, app-host, hud]
runner: claude
group: sanctuary-purchase-target-wand
---

## Why

PLAN.md pillar 4. Buying a wand destroys the one held. With four active slots
(owner, 2026-12-30: "only 4 wands can be active at once") a bought wand is kept
beside the others.

## Scope

- Four positional active wand slots, two filled at the start.
- A bought wand goes to the first free slot; the selection does not change. With
  no free slot the purchase is refused before gold is spent, and the shop row
  says why.
- Base mana regeneration moves onto each wand (it replaces the index-matched
  `baseWandManaRegen`). A new wand gets a run-wide random stream number, so it
  keeps its stream when it later moves.
- The run and its save carry the limits they started with. The save codec's
  `maximumWandCount` (8 today, `Sources/Persistence/SaveCodec.swift`) becomes a
  safety ceiling derived from the allowed limits, with a test.
- Owner, 2026-12-30: "the active slots should also be configurable as I want to
  play with the numbers". The active wand count can be overridden by a launch
  argument for new runs; later slot goals add their counts to the same
  mechanism. An invalid or too large value is refused with an error naming the
  argument and its range. Keys 1-9 then 0 follow the count; slots past the tenth
  are click or tap only.

Non-goals: stored slots, moving or dropping wands, the streamed run.

## Acceptance

- Two purchases fill slots 3 and 4. A third is refused and gold and the offer
  are unchanged.
- Empty slots survive save and load in place.
- A run started with another count (for example 3, or 6) behaves by that count
  with no other code change; a saved run keeps its own count.
- A bad override value is refused with the error, not clamped.
- The mana perk applies once to every wand, also after load.

## Result

Written at delivery.
