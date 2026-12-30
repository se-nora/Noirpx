---
id: streamed-perks-core
title: Streamed sanctuary perk rules, effects and save
status: todo
priority: 22
complexity: 7
runner: claude
track: noita
depends: [world-continuous-descent, sanctuary-perk-choice, streamed-run-gold, player-harm-step, streamed-run-harm-rules, run-owns-wand]
blocked-by: []
areas: [sim-rules, persistence-core, streaming]
group: streamed-sanctuary-perks
---

## Why
PLAN.md pillar 4 (descent and run structure). `StreamedRun` holds no perks, so
the in-world sanctuaries only heal. This goal lets a streamed run take one of
three perks per sanctuary, makes each one work and keeps it through saving;
`streamed-perks-panel` puts it on screen.

## Scope
- `Session/StreamedRun.swift` holds the run's perk set (the only stored truth
  for effects) and a record per sanctuary room: the offers and the one taken.
  A record exists exactly when the room's heal bit is set. Character fields,
  effective maximum health, damage scale and `WandPerkValues` are derived from
  the set, so nothing applies twice after a load. The run holds its live wand
  (`run-owns-wand`) and sets the wand's perk values itself, on a take and on load.
- Offers: `SanctuaryPerkChoice.generate` with the run seed, `level = room.index
  + 1` and the perks held, drawn on the tick of the first entry and stored, not
  regenerated. An offer since acquired elsewhere is unavailable and is not
  redrawn. Fewer than three offers, or none, is legal.
- Altar zone on the hall floor, columns `centerX +/- 12` (to tune), derived in
  `World/StreamedSanctuary.swift`. `sanctuaryIndex` covers the whole room
  interior, undercroft included, so it is not the zone. The shop counter
  (`streamed-shop-core`) keeps to 24 or more columns from `centerX`, away from
  the exit hole; whichever of the two goals lands second adds a test over all
  rooms and both sides that the zones are disjoint, inside the hall and clear of
  the hole.
- One atomic take call with a typed refusal: playing, in that room's zone,
  nothing taken there, offered and not held. It draws no random numbers.
- Effects, all offerable perks (`Session/Perks/`; `PerkEffect.apply` takes a
  `CaveRun`, so it cannot be called here): immunities and damage scale, passed as the
  one value the shared harm steps take (`player-harm-step`; no immunity check in
  `StreamedRun`), the player's own damage (`StreamedCreatures.swift` passes
  `false` for that rule), gold
  pickup and payout (`StreamedGold.swift`; mined gold stays unscaled, as in Cave
  Run), levitation, maximum health for heal and take, mana regen derived rather
  than written into the wand, and wand cost and recharge.
- Order: entry heals to the effective maximum, taking comes after. Vitals
  validation requires `lastDamageCause` to be nil exactly at the maximum, so a
  cap that lands a damaged player on the new maximum clears it.
- Save: `Persistence/StreamedRunCodec.swift` takes the next free version and
  refuses older saves. `StreamedRunSaveLimits.swift` accepts the perk-dependent
  values it refuses today (wand perk values, maximum health, levitation), so the
  perk section is read before the character.
- Perks and records enter the state digest only once the run holds a perk, so
  existing goldens hold.
- PLAN.md (gap table and sanctuary section),
  `docs/interfaces/world-streaming.md` and `docs/interfaces/save-format.md`.
  If `streamed-run-player-statuses` has not landed, PLAN.md records that Fire
  Immunity and Explosion Immunity cover less than in Cave Run, because a streamed
  run has no statuses yet.
- One time-boxed streamed showcase scenario; the sandbox runner gets what it
  needs to take a perk.
- Non-goals: any app or HUD wiring, perks for gold, new or retuned perks, player
  statuses, changing Cave Run.

## Acceptance
- A test takes one perk in each of the seven sanctuaries of a streamed run; all
  stay active after leaving far enough to evict the rooms, and after save and
  load.
- A take in a sanctuary already used, outside the altar zone, of a perk not
  offered or already held, or after the run ended returns a typed refusal and
  changes nothing.
- An untaken choice shows the same offers after leaving, taking a perk elsewhere
  and save and load. An offer acquired elsewhere cannot be taken; with all three
  held, that sanctuary offers nothing.
- For the same seed, level and held perks the offers equal Cave Run's.
- A test over every offerable `PerkType` shows an observable effect in a
  streamed run, with Cave Run's numbers where the system exists, and fails for a
  new offerable perk without one. Fire Immunity blocks streamed lava, acid and
  fire contact damage; Gold Magnet and Blood Money change streamed gold.
- First entry heals to the perk-adjusted maximum. A damaged player capped at
  exactly the new maximum still saves and loads.
- After save and load, maximum health, mana regen, wand cost and recharge equal
  their values before it.
- A run that took no perk keeps the existing digest goldens; the same takes give
  equal digests on one and on several workers.
- A save of the previous version, and a perk section with a duplicate, unknown
  or never-offerable perk, or a record that disagrees with the heal bits, is
  refused; terrain version is unchanged.
- Cave Run perk tests pass unmodified.
- Once streamed runs take run modifiers (`streamed-run-seed-and-modifiers`;
  whichever goal lands second adds this): in a `noSanctuary` run no perk record
  is ever created and a take returns a typed refusal. A record then no longer
  follows from crossing a room, matching the heal bit that stays clear.
- A `streamed-sanctuary-perks` showcase scenario takes a perk at the altar and
  shows its effect within its time box, a test asserts both, and its fingerprint
  is recorded.

## Result

Written at delivery.
