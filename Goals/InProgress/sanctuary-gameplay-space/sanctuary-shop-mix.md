---
id: sanctuary-shop-mix
title: Sanctuary shop sells three wands, two filled flasks and three perks
status: inprogress
priority: 22
complexity: 6
track: noita
depends: [sanctuary-perk-choice, perk-expansion]
blocked-by: []
areas: [sim-rules, app-host, ui, hud, survival-kit]
group: sanctuary-gameplay-space
runner: claude
---

## Why

Gold is the run's only currency and the sanctuary shop is the only place to
spend it. The shop offers three to five spells and a single wand
(`SanctuaryShopInventory.spellOffers`, `wandOffer`), so most visits present one
real decision and gold piles up unspent. A shop with several wands, liquids for
the flask and perks for sale gives gold three competing uses on every visit and
makes the amount collected on a level matter.

## Scope

Systems: `Sources/SimulationCore/Session/SanctuaryShopOffer.swift`,
`SanctuaryShopInventory.swift`, `SanctuaryPurchaseResult.swift`,
`Sources/SimulationCore/Spells/SanctuaryShopGenerator.swift`,
`CaveRun.purchaseSanctuaryOffer(_:)`, `Sources/GamePresentation/`
(`DisplayActionTag`, sanctuary panel), `AppleHost/GameModel.swift`,
`AppleHost/SimulationWorker.swift`, `Sources/HUDRender/UICatalog.swift`,
`docs/interfaces/hud.md`.

1. **Offer kind.** An offer carries exactly one payload: spell, wand, flask
   fill (material and cell count) or perk. The payload is one enum with
   associated values and replaces the optional `spell` and `wand` fields;
   purchase, panel and save code switch over it exhaustively.
2. **Inventory.** One ordered offer list replaces `spellOffers` plus
   `wandOffer`. Each visit generates, deterministically from run seed and
   sanctuary level:
   - 3 wands, price 50 to 200 gold;
   - 2 flask fills, price 30 to 100 gold, materials drawn from the liquids the
     flask can hold;
   - 3 perks, price 100 to 300 gold, drawn from perks that are neither active
     nor in this visit's free choice;
   - the spell offers the shop has today, unchanged in count and price.
   A category with too few candidates (for example no perks left) yields fewer
   offers, never a duplicate.
3. **Purchase.** `purchaseSanctuaryOffer` handles each kind: a wand replaces the
   carried wand, a spell goes into the wand as today, a flask fill replaces the
   carried flask's contents with that material at the offered count (capped at
   capacity), a perk is applied through `selectPerk`. Insufficient gold and
   unknown ids are refused as today; a bought offer disappears.
4. **Tags.** One indexed buy tag over the offer list replaces
   `.buySanctuarySpell(index)` and `.buySanctuaryWand`; `GameModel`, the worker
   command, the panel and `docs/interfaces/hud.md` change in the same cutover,
   with no alias for the old tags.
5. **Panel.** The sanctuary panel groups offers by kind with name, price and an
   affordable or not state; `UICatalog` shows a full shop and a shop after
   purchases.
6. **Save.** If a run can be saved in the sanctuary when this goal is built
   (`sanctuary-run-save` merged), the save block stores the new offer kinds,
   with round-trip tests per kind and a decode refusal for an unknown kind. If
   not, the parent goal's acceptance covers it.

Non-goals:
- The free perk choice (`sanctuary-perk-choice`) and the reroll
  (`sanctuary-shop-reroll`).
- New perk types, wand parts or flask mechanics; a second flask slot.
- Price balancing beyond the stated ranges; selling items back.

Assumptions:
- Spells stay on sale next to the new categories. The shop mix names wands,
  flasks and perks; removing spells would take away the only spell source
  between levels.
- A "flask" offer is a fill for the one flask the player carries, because a run
  has a single flask and no flask inventory.
- Priced perks and the free choice coexist: the free choice is the baseline
  every player gets, priced perks are what gold adds on top.

## Acceptance

- `swift test` green.
- SimulationCore test: for 100 seeds times 5 levels, each inventory has 3 wand,
  2 flask and 3 perk offers (given enough perks) with every price inside its
  range, no duplicate offer id, and no perk that is active or in the free
  choice.
- SimulationCore test: the same seed and level produce an equal inventory.
- SimulationCore test per kind: buying deducts the price, applies the item
  (wand replaced, spell in wand, flask contents equal the offer capped at
  capacity, perk in `activePerks`) and removes the offer; with too little gold
  the run is unchanged.
- Test named for intent: a bought perk is not offered by a later sanctuary's
  shop or free choice.
- AppleHostTests: the indexed buy tag buys the offer at that index for each
  kind; an out-of-range index is ignored.
- `grep -rn "buySanctuarySpell\|buySanctuaryWand\|wandOffer\|spellOffers"` over
  Sources, AppleHost, Tests and docs returns no hit outside history records.
- `HUDRender --catalog <dir>` writes the two shop pictures; macOS Release
  `--headless` screenshots show the shop before and after one purchase of each
  kind. Paths in the QA evidence.
- macOS app builds and launches.
- Showcase scenario: the sandbox cannot host a sanctuary; `## Result` says so
  and cites the pictures.

## Result

The sanctuary shop offers one ordered list of offers, each a spell, a wand, a
flask fill or a perk. Each visit generates the list deterministically from the
run seed and the sanctuary level: 3 wands (50 to 200 gold), 2 flask fills (30
to 100 gold), 3 perks (100 to 300 gold) and the spells the shop already sold.
One indexed tag `buySanctuaryOffer:<i>` replaced `buySanctuarySpell` and
`buySanctuaryWand` with no alias; the closure grep has no hits. The save format
is version 7 (flag 0x0007) and decoding refuses an unknown offer kind. The panel
orders offers by kind with kind-prefixed titles and no headers. `UICatalog` has
a full shop and a shop after purchases, and the headless route
`sanctuary-shop-bought` buys one offer of each kind.

Checks run in the pass:

- Focused suites green: SanctuaryShopTests 18, SpellPin 1,
  SanctuarySaveCodecTests 60, PerkChoice 17, SanctuaryTests 30, PanelLayout 34,
  PerkPanel 16, UICatalog 9, AccessibilityVoiceOver 20.
- `scripts/checks.sh --quick` exit 0: xctest 3994 passed 47 skipped,
  swift-testing 65, warning gate 0.
- Hosted AppleHost tests: 70 run, 0 failures, before the final rename commit.
- Delivery runs `--checks full`.

Pictures:

- /Users/nora/Noirpx-worktrees/sanctuary-shop-mix/build/launch/shop-before2/sanctuary-perk-taken.png
  shows the full shop with 11 offers and Gold 2.
- /Users/nora/Noirpx-worktrees/sanctuary-shop-mix/build/launch/shop-after2/sanctuary-shop-bought.png
  shows 7 offers and Gold 604, which is 1002 minus 398 for a spell (91), a flask
  (74), a perk (166) and a wand (67).
- /Users/nora/Noirpx-worktrees/sanctuary-shop-mix/build/launch/catalog2/sanctuary-panel.png,
  /Users/nora/Noirpx-worktrees/sanctuary-shop-mix/build/launch/catalog2/sanctuary-panel-bought.png
  and
  /Users/nora/Noirpx-worktrees/sanctuary-shop-mix/build/launch/catalog2/sanctuary-shop-phone.png
  are the `HUDRender --catalog` pictures.

Showcase scenario: none. The sandbox cannot host a sanctuary, so the pictures
above stand in.

Unverified dimensions:

- The visual check is recorded UNVERIFIED. The before and after pictures come
  from separate headless runs and the gold is cross-checked by arithmetic only.
  The catalog pictures have no headless manifest. One picture covers four
  purchases, not one per kind.
- The Max Health perk effect is not seen on screen; core tests cover it.
- The hosted AppleHost suite was not re-run after the two-line rename in
  587a1478e; the full checks run it.
- Phone layout: the kinds split across 3 columns, the left edge clips the MAP
  and PAL touch buttons, and a faint wand label shows through the panel backing
  (an accepted trade-off in `docs/interfaces/hud.md` and PLAN.md). The 13-offer
  worst case is covered by layout tests only.
- macOS keyboard: only the first 6 rows have buy keys (G H J K L U), so flasks
  and perks are click-only on macOS, and hotkey labels show only on the left
  column of the two-column shop.
- No device, touch ergonomics or device performance evidence.

Follow-ups: `sanctuary-shop-keyboard-reach` and `sanctuary-shop-phone-layout`.
`sanctuary-shop-narrow-portrait` covers portrait canvases only and does not
overlap the phone-layout goal.
