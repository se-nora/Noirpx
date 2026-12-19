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
