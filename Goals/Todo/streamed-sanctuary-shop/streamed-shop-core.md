---
id: streamed-shop-core
title: Streamed sanctuary shop rules, stock and save
status: todo
priority: 21
complexity: 6
runner: claude
track: noita
depends: [streamed-run-gold]
blocked-by: []
areas: [sim-rules, persistence-core, streaming]
group: streamed-sanctuary-shop
---

## Why
PLAN.md pillar 4 (descent and run structure). Streamed runs collect gold
(`Sources/SimulationCore/Session/StreamedGold.swift` only credits it) with no way
to spend it. This goal gives each in-world sanctuary a stock that can be bought
from and survives saving; `streamed-shop-panel` puts it on screen.

## Scope
- A per-room shop record in `StreamedRun`, keyed by sanctuary room index and
  separate from the used-heal bit: reroll flag and which offers are sold, before
  and after the reroll.
- Offers come from `SanctuaryShopGenerator` with the level mapped from the room
  (`room.index + 1`), regenerated from seed and room rather than stored. Only
  spell and wand offers are sold; flask-fill and perk offers are left out, which
  must not change which spells and wands appear.
- A counter zone on the hall floor, on the side away from the exit hole, derived
  from `World/StreamedSanctuary.swift` geometry. `sanctuaryIndex` covers the
  whole room interior, undercroft included, so it is not the zone. It keeps to
  24 or more columns from `centerX`, leaving `centerX +/- 12` to the perk altar
  (`streamed-perks-core`); if that goal has landed, a test over all rooms and
  both sides shows the two zones disjoint, inside the hall and clear of the hole.
- One atomic purchase and reroll call: every check (playing, in the zone, offer
  unsold, affordable, room and reroll index match the request) passes before
  anything changes. A bought spell goes into the streamed wand (a full wand
  overwrites the selected slot, as `Spells/Wand.swift` does); a bought wand
  replaces the wand, with its mana pool matching so the run still saves.
- Save: the streamed format (`Persistence/StreamedRunCodec.swift`) takes the next
  free version and refuses older saves, as the gold change did. Offers are not
  stored, so a test pins them: a change to the recipe registry or generator has
  to bump the version.
- Shop state enters the state digest only once touched, so existing goldens hold.
- One time-boxed streamed showcase scenario; the sandbox runner gets what it
  needs to give gold and buy.
- Non-goals: any app or HUD wiring, wand editing, flask and perk offers, restock,
  changing Cave Run.

## Acceptance
- A test buys a spell and a wand in the counter zone of a streamed sanctuary:
  gold drops by exactly the Cave Run price and the wand changes accordingly.
- Buying outside the zone, short of gold, a sold offer, with a stale room or
  reroll index, or after the run ended returns a typed refusal and changes
  nothing.
- For the same seed and mapped level, spell and wand offers and prices equal
  Cave Run's.
- Reroll charges Cave Run's price once per room; a second reroll is refused.
- Gold, wand, sold offers and reroll survive leaving far enough to evict the
  room, and save and load; the resumed run's digest equals an uninterrupted one.
- The same purchases give equal digests on one and on several workers.
- A save of the previous version is refused,
  `docs/interfaces/save-format.md` says so, and terrain version and existing
  goldens are unchanged.
- Once streamed runs take run modifiers (`streamed-run-seed-and-modifiers`;
  whichever goal lands second adds this): in a `noSanctuary` run a room has no
  shop, and a purchase or reroll returns a typed refusal.
- A `streamed-sanctuary-shop` showcase scenario walks to the counter, buys a
  spell and casts it within its time box, a test asserts both, and its
  fingerprint is recorded.

## Result

Written at delivery.
