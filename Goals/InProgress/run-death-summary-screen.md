---
id: run-death-summary-screen
title: Death summary lists the run's perks and final wand
status: inprogress
priority: 26
complexity: 3
track: noita
depends: [sanctuary-perk-choice]
blocked-by: []
areas: [ui, hud, game-presentation]
---

## Why

The death summary (`HUDLayout.summaryOverlay` in
`Sources/GamePresentation/HUDLayout.swift`) shows level and biome, depth, gold,
time, kills, cause of death, session best and modifiers, with Return to Title
and New Run. It says nothing about the build the player died with: which perks
were taken and which wand and spells were in hand. Those are the two facts a
player compares between runs, and the snapshot already publishes both
(`SnapshotBundle.activePerks`, `SnapshotBundle.activeWand`). Perks only become
obtainable in the app with `sanctuary-perk-choice`, which is why this goal
follows it.

## Scope

Files: `Sources/GamePresentation/HUDLayout.swift` (`summaryOverlay` and the
state it reads), `Sources/GamePresentation/` tests, `Sources/HUDRender/UICatalog.swift`
(the existing `death-summary` entry), `docs/interfaces/hud.md`.

1. The summary gains a "Perks" line listing the active perks by display name in
   acquisition order, or "none".
2. The summary gains a "Wand" line: wand name and its spell slots in slot order
   (empty slots omitted), or "none" when the run has no wand.
3. Long lists wrap or truncate with a count ("+3 more") inside the overlay
   bounds at the smallest supported HUD size; nothing overlaps the buttons.
4. The `death-summary` catalog entry shows a run with two perks and a wand with
   three spells; a second entry shows the empty case.

Non-goals:
- A new summary screen, a `RunSummary` type, or changes to the existing lines
  and buttons.
- Run history persisted across launches and a title-screen history view.
- A "restart with the same seed" button.
- Damage dealt and damage taken totals (no counters exist in `CaveRun`).

Assumption: the lines read the snapshot captured at death, the same one the
other summary lines use; no simulation change is needed.

## Acceptance

- `swift test` green; existing summary overlay tests pass unmodified apart from
  added expectations.
- GamePresentation test: a summary state with perks [A, B] and a wand with three
  spells yields text lines containing both perk names in order and the three
  spell names in slot order.
- GamePresentation test: no perks and no wand yields "Perks: none" and
  "Wand: none".
- GamePresentation test: with every `PerkType` active and a full wand, every
  summary element rectangle lies inside the overlay and none intersects a button
  at the smallest supported size.
- `HUDRender --catalog <dir>` writes both `death-summary` pictures; paths in the
  QA evidence.
- macOS app builds and launches.
- Showcase scenario: exempt in practice, the sandbox has no death summary
  (scenarios end at the time box and do not present run overlays); `## Result`
  says so and cites the catalog pictures instead.

## Result

The death summary now lists `Perks:` and `Wand:` after `Modifiers:`.

- Perks: display names from `PerkText.name`, in `PerkType` declaration order,
  or `none`. Deviation from "acquisition order": nothing publishes that order
  (the snapshot holds a `Set`, the save sorts it), so declaration order is the
  documented fallback. Equal sets give identical text.
- Wand: the active wand's spell names in slot order, empty slots omitted, or
  `none`. No capacity or stat numbers.
- Lists wrap to the panel's measured text width (`BitmapFont.textWidth`, no
  glyph count hardcoded): perks take at most 3 lines, the wand at most 2, and a
  cut list ends in `+N more`. The panel height now fits its content
  (`HUDLayout.summaryOverlay`), so with every perk and a full wand it holds 14
  lines at 480x270 with the buttons clear. Intended picture drift: the
  `death-summary`, `died` and `streamed-died` pictures change.
- `DisplayListState.activePerks` carries `SnapshotBundle.activePerks`
  (`GameModel`); `docs/interfaces/hud.md` describes the section.
- Catalog: `death-summary` (2 perks, 3-spell wand with a gap) and
  `death-summary-empty` (`Perks: none`, `Wand: none`). Pictures:
  `build/launch/catalog-2/death-summary.png` and
  `build/launch/catalog-2/death-summary-empty.png`.
- Showcase scenario: exempt. The sandbox has no death summary (scenarios end at
  the time box and do not present run overlays); the catalog pictures above
  stand in.

Checks: `RunSummaryTests` 12 passed, `UICatalogTests` 7 passed,
`AppleHostTests/GameModelDisplayStateTests` 10 passed (xcodebuild
`-only-testing`), `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0
(3902 xctest passed, 65 swift-testing passed, warning gate PASS). Code review
APPROVE; QA accept with limits; PO ACCEPT.

Unverified:
- How the wrapped `+N more` layout looks (13 perks, 8-spell wand): asserted only
  by unit tests with exact strings, no picture.
- Canvases shorter than 270 px: the panel height is not clamped and can pass
  the canvas, as before. 480x270 is verified to fit, not a documented minimum.
- iOS and a physical device (rendering, touch targets, phone legibility).
- A real app run that dies holding perks: the headless `died` and
  `streamed-died` routes reach only `Perks: none` (`Wand: Water Jet` and
  `Wand: Ice Shard, Steam Cloud`); the mapping is covered by
  `testDisplayStateCarriesTheRunsPerks`. The visual check is recorded
  UNVERIFIED because no headless route shows both lists empty.

Follow-ups: publish ordered perk acquisition in the snapshot and list it in
that order; a headless route or seam to die with perks; a catalog entry for the
long-list case; clamp the panel for canvases under 270 px and document the
minimum HUD size; show the secondary wand and a wand name or stat line.
