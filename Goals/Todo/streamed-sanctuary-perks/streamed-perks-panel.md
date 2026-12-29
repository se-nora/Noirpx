---
id: streamed-perks-panel
title: Perk altar and panel in the streamed sanctuaries
status: todo
priority: 22
complexity: 5
runner: claude
track: noita
depends: [streamed-perks-core, streamed-shop-panel]
blocked-by: []
areas: [app-host, simulation-worker, hud, ui]
group: streamed-sanctuary-perks
---

## Why
PLAN.md pillar 4 (descent and run structure). The player picks a perk in an
in-world sanctuary: standing at the altar shows the three offers, as in Noita's
Holy Mountain, and walking away closes them while the world keeps running.

## Scope
- The altar drawn as an overlay over the zone from `streamed-perks-core`, unused
  and spent looking different (no terrain change).
- `AppleHost/SimulationWorker.swift`: `takeSanctuaryPerk` gets a streamed branch
  (guarded by `caveRun` today) and updates the live wand controller's perk
  values, which are also set on load. Commands drain while paused, so a take
  republishes the snapshot, and applying one must not reset the scheduler or
  step count.
- Snapshot: a separate streamed perk-choice field (not `sanctuaryState`); active
  perks are the run's plus launch-granted ones, maximum health is the effective
  one.
- A camera-following panel reusing the rows of `SanctuaryPerkPanel` and the
  placement and command pattern from `streamed-shop-panel`.
- The perk stinger follows the active perk count
  (`AppleHost/MusicMomentDetector.swift`): it should play for a take and not
  when a saved run loads.
- A headless route to the altar, listed in `docs/game-states.md`; `UICatalog`
  entries; `docs/interfaces/hud.md`.
- Non-goals: rules or save changes, perks for gold, a HUD list of held perks,
  the Cave Run panel's layout.

## Acceptance
- Headless screenshots show the unused altar, the open panel and a spent altar.
  A spent altar opens no choice.
- A host test shows the panel opens on entering the altar zone and closes on
  leaving, while ticks advance and movement still works with it open.
- Click, tap and the Cave Run perk keys take an offer, also while paused; the
  keys act only while the perk panel is open.
- Wand cost, recharge, mana regen and the HUD's maximum health change at once on
  a take and are the same after Save & Quit then Continue.
- A take plays the perk stinger once; loading a run with perks plays none.
- Once streamed runs take run modifiers (`streamed-run-seed-and-modifiers`;
  whichever goal lands second adds this): in a `noSanctuary` run no altar is
  drawn and no perk panel opens.
- A layout test shows the panel does not cover the character from anywhere in
  the altar zone, at the macOS default and at 852x393 and 667x375 landscape
  phone sizes. A size where no touch-size layout can clear them is pinned by a
  test and named in `## Result`.
- `HUDRender --catalog` pictures show the streamed perk panel; Cave Run's perk
  pictures are unchanged.
- The `streamed-sanctuary-perks` showcase scenario is re-rendered with the altar
  visible, its MP4 path in the QA evidence, or `## Result` says why the scenario
  renderer cannot draw it.
- The macOS app builds and launches muted, the iOS build passes, with no new
  warnings.

## Result

Written at delivery.
