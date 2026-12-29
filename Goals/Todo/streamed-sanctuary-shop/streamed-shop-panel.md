---
id: streamed-shop-panel
title: Shop counter and panel in the streamed sanctuaries
status: todo
priority: 21
complexity: 6
runner: claude
track: noita
depends: [streamed-shop-core]
blocked-by: []
areas: [app-host, simulation-worker, hud, ui]
group: streamed-sanctuary-shop
---

## Why
PLAN.md pillar 4 (descent and run structure). The player can spend streamed-run
gold: standing at a counter in an in-world sanctuary opens the shop, as walking
into Noita's Holy Mountain shows its wares, and walking away closes it while the
world keeps running.

## Scope
- The counter drawn as an overlay over the zone from `streamed-shop-core` (no
  terrain change).
- `AppleHost/SimulationWorker.swift`: the existing buy and reroll commands get a
  streamed branch; they are guarded by `caveRun` today. Commands drain while
  paused, so a purchase republishes the snapshot, and applying one must not reset
  the scheduler or step count.
- A separate streamed-shop snapshot field. Publishing `inSanctuary` would also
  switch crafting, wand editing, the boss bar and music.
- A streamed variant of `SanctuaryPanelComponent`
  (`Sources/GamePresentation/SanctuaryPanel.swift`): the character moves and the
  camera follows, so placement cannot assume Cave Run's fixed room. No Continue,
  Assemble Wand or Edit Wand. Purchase cue as in Cave Run.
- A headless route that reaches the counter with gold (`grant-gold` works only in
  Cave Run today), listed in `docs/game-states.md`; a `UICatalog` entry;
  `docs/interfaces/hud.md`.
- Non-goals: rules or save changes, wand editing, flask and perk offers, a new
  interact input, the Cave Run panel's layout (the `sanctuary-shop-*` goals).

## Acceptance
- Headless screenshots show the counter, the open panel, and gold and wand after
  a purchase.
- A host test shows the panel opens on entering the zone and closes on leaving,
  while ticks advance and movement still works with it open.
- Click and tap both buy and reroll, and the Cave Run buy keys act only while the
  panel is open; a purchase plays its cue.
- A layout test shows the panel does not cover the character from anywhere in the
  zone, at the macOS default and at 852x393 and 667x375 landscape phone sizes. A
  size where no touch-size layout can clear them is pinned by a test and named in
  `## Result`. `HUDRender --catalog` pictures show the panel.
- Save & Quit then Continue keeps sold offers sold.
- Once streamed runs take run modifiers (`streamed-run-seed-and-modifiers`;
  whichever goal lands second adds this): in a `noSanctuary` run no counter is
  drawn and no shop panel opens.
- The `streamed-sanctuary-shop` showcase scenario is re-rendered with the counter
  visible, its MP4 path in the QA evidence, or `## Result` says why the scenario
  renderer cannot draw it.
- The macOS app builds and launches muted, the iOS build passes, with no new
  warnings.

## Result

Written at delivery.
