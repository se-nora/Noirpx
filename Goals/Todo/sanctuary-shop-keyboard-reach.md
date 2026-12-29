---
id: sanctuary-shop-keyboard-reach
title: X pages the sanctuary shop buy keys so every offer is reachable from the keyboard
status: todo
priority: 24
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [ui, hud, input, app-host]
runner: claude
refinement-costs: 2.06
refinement-costs-architect: 0.70
refinement-costs-manager: 1.36
---

## Why
PLAN.md pillar 4 (descent and run structure). After `sanctuary-shop-mix` the shop lists spells (3 to 5) before wands, flask fills and perks, but only the first 6 offers have buy keys (G H J K L U). Flasks and perks sit past those rows, so on macOS they can be bought only with the mouse. Key hints also show only on the left column of the two-column shop.

## Scope
Paging: `G H J K L U` buy the rows of the active page, and `X` advances to the next page and wraps.

- Pages come from a pure function in `GamePresentation` over `SanctuaryShopInventory` that returns offer indices per page. Six offers or fewer: one page with everything, and `X` is not claimed. More: spells, then wands and flask fills, then perks; empty pages are dropped. The split uses `SanctuaryShopGenerator.maximumCount(of:)`, so a purchase never moves a kind to another page while the shop is paged. No page exceeds five offers.
- Keep that function free of `SanctuaryVisit`, `inSanctuary`, `playerScreenRect` and the panel buttons, so the streamed shop can reuse it.
- Path: `SanctuaryPanelKey.nextPage`, a `.sanctuaryShopPage(Int)` action tag, `GameModel.sanctuaryShopPage` and a `DisplayListState` field that presentation clamps (precedent: `sandboxListPage`). Includes tag encode and decode and `HUDAccessibility`.
- The page returns to 0 on entering or leaving a sanctuary, new run, load and reroll. A purchase keeps it, clamped. While the perk page covers the offers, `X` and the buy keys do nothing.
- All rows stay drawn. Rows on the active page show their key; the others leave a blank of equal width, so the panel does not move. The header shows `[X] Keys 1/3` only with several pages and no touch controls; it must fit when Reroll shares the header.
- Add `x` (key code 7) to the key list in `AppleHost/Headless/HeadlessCommand.swift`, which lacks it.
- Update `docs/interfaces/hud.md`, `docs/interfaces/host-and-input.md` and `docs/game-states.md`. Document, do not fix, that on Dvorak `X` sits on the physical key the monitor claims first for Pour.
- Offers, prices, `buySanctuaryOffer:<i>`, simulation and saves do not change.
- `streamed-shop-panel` edits the same component. If it lands first, its panel pages the same way, with `X` claimed only while it is open.
- Out of scope: touch and gamepad input, phone layout (`sanctuary-shop-phone-layout`), portrait (`sanctuary-shop-narrow-portrait`).

Rejected: more keys (13 offers need seven more, and only S, X and Z are free letters; punctuation varies by layout); a row cursor (the arrows, A, D and W still move the character and Return is Continue).

No showcase scenario fits, because the panel is hidden during scenario playback; say so in `## Result`.

## Acceptance
- With 13 offers, a test buys the offer at every index using only `X` and the six buy keys, through `SanctuaryPanelKey(character:)` and `actionTag`.
- The panel rect and row rects are identical on every page.
- Host tests show the page returns to 0 on enter, leave, new run, load and reroll, is kept and clamped across a purchase (including the drop from seven offers to six), and that `X` and the buy keys do nothing while the perk page covers the offers.
- `X` claims nothing when the panel is hidden or the shop has six offers or fewer, and the existing keys behave as before.
- Headless macOS captures of each page of a 13-offer shop together show a key on every row. With touch controls no key hint is printed.
- Existing sanctuary panel and input tests pass.

## Result

Written at delivery.
