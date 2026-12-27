---
id: sanctuary-shop-compact-layout
title: Compact sanctuary shop layout that fits the reroll on small phones
status: inprogress
priority: 23
complexity: 5
track: noita
depends: [sanctuary-shop-reroll]
blocked-by: []
areas: [ui, hud]
runner: claude
---

## Why

The shop's Reroll button sits in a 44 px header row, and the panel shows it only
where it still clears the player, the wand slot strip and the Pause and Map
buttons. A shop of five or six offers is at capacity on a small phone (the
iPhone SE in landscape and portrait, an iPhone in landscape, the 3x phone and
the iPad in portrait with insets), so the taller header row fails the clearance
tests there and the button is absent: those players cannot reroll at all. The
reroll is a core rule that every device should reach.

## Scope

Systems: `Sources/GamePresentation/SanctuaryPanel.swift`,
`Sources/HUDRender/UICatalog.swift`, `docs/interfaces/hud.md`.

1. **Layout.** A compact shop arrangement that makes room for the reroll row
   inside the safe area, for example three-column offers, a compact header, or
   both. It must clear the player, the wand slot strip and the Pause and Map
   buttons, and every control keeps a 44 pt touch target.
2. **Presence.** The Reroll button is shown on every screen the clearance tests
   cover. Where the current layout already shows it, its geometry may change
   only if a pinned rectangle in those tests is re-derived in the goal's
   `## Result`.
3. **Docs.** `docs/interfaces/hud.md` describes the compact arrangement and no
   longer lists any screen without the button.

## Acceptance

1. In `SanctuaryPanelLayoutTests`, the absent-reroll cases (`rerollAbsent` in
   `testRerollIsShownExactlyWhereItsPanelClearsThePlayer`) flip to present and
   the set is removed.
2. The existing clearance tests stay unmodified and green.
3. Catalog pictures for the iPhone SE in landscape and in portrait show the
   shop with the Reroll button; they are opened and described in the goal's
   `## Result`.
4. `scripts/checks.sh <worktree> --quick` is green with zero new warnings.

## Result

The sanctuary shop now draws Reroll on every screen (dim when already used,
unaffordable, or while the perk page is up). It stays in the header where that
clears the player. Otherwise it joins the button rows: the end of an existing
row, then one compact row, then a row of its own. Offer rows shrink to 44 pt
only where that wins clearance. `docs/interfaces/hud.md` describes this.

### Changed pins (Scope item 2)

- 3x portrait, six offers (`SanctuaryPanelLayoutTests` and
  `SanctuaryPerkPanelTests`): (26,126,182,292) -> (26,156,182,262). Reroll
  added; offer rows cut from 32 to 27 px (44 pt) to clear the wand strip.
- 3x portrait, five offers: relative "six-offer height minus one row" assertion
  -> literal (26,158,182,260). Rows stay 32 px at five offers.
- iPad portrait (both files): (44,126,252,254) -> (8,126,325,254). Widened so
  Reroll joins a button row; height unchanged.
- Absent-reroll tests are removed or replaced, `testFullShopStaysInsideSafeArea`
  only gained assertions, and the pins and assertions of
  `testPanelFallsBackWhereNothingClearsThePlayer` changed.
- `InGameComponents.swift`: the wand strip's component frame is 6 logical px
  wider than before (drawing unchanged) and is measured at full cooldown.

### Catalog pictures

- iPhone SE landscape (667x375): six offers in two columns at the lower right,
  two wand titles cut with ".."; Assemble Wand, Edit Wand, Continue and a lit
  "Reroll 10 gold" share one row. The perk panel is on the left, in place of
  the wand strip as before, and no touch button is covered.
- iPhone SE portrait (375x667): 11 offers in two columns, one title cut
  ("Perk: Fire Immu.."); the same four buttons share one row. The wand strip
  and top buttons are clear; the panel covers the middle of the screen, where
  the player stands.

### Known limits

- Inset 3x portrait and iPad portrait: Reroll is present but the panel still
  covers the player, as before this goal. Scope item 1 is not fully met there;
  `sanctuary-shop-narrow-portrait` owns the rest.
- iPhone SE portrait with 11 offers also covers the player, as before.
- Some window sizes matching no checked device cover the player only because of
  Reroll's own row (ranges in `docs/interfaces/hud.md`).
- iPhone 8 Plus portrait with 11 or 12 offers covers the wand strip (that phone
  cannot run iOS 18, which the app requires).
- iPad mini portrait with 3 or 4 offers: Reroll is 44 pt high but smaller than
  `buttonSide`.
- The 852x393 full shop covers the PAL button's right edge and the spell name,
  identically on main; `sanctuary-shop-phone-layout` owns it.
- Review note left in place: `TouchControlsComponent.topLeftArea` repeats the
  column and right-edge arithmetic of `topLeftRight`.

### Evidence

- `scripts/checks.sh <worktree> --quick`: exit 0; XCTest 5045 passed, 56
  skipped; Swift Testing 67 passed; no new warnings. Focused tests 84/84.
- macOS Release build succeeded and launched muted; the process was stopped
  and confirmed gone (no saved log).
- Visual check recorded UNVERIFIED because of the inherited 852x393 overlap
  above.
- Headless macOS runs at 667x375 and 375x667: clicking the button-row Reroll
  changed the offers and took 10 gold, then the button was dim. These runs show
  key hints, not touch controls, and the panel covers the room centre in both.
- No showcase scenario: HUD panel only; scenarios record the simulation and
  show no HUD panels.

### Unverified

- Touch ergonomics on a physical iPhone or iPad. In the compact row Reroll sits
  a few px from Continue, so a mistap could spend 10 gold or leave the shop.
- 667x375 and 375x667 are the test conventions for the SE, not measured canvas
  sizes.
- Touch-control SE layouts were seen only in catalog renders, not in the
  running app.
