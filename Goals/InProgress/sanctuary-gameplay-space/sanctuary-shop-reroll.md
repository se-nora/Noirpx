---
id: sanctuary-shop-reroll
title: One paid shop reroll per sanctuary
status: inprogress
priority: 21
complexity: 4
track: noita
depends: [sanctuary-shop-mix]
blocked-by: []
areas: [sim-rules, app-host, ui, hud]
group: sanctuary-gameplay-space
runner: claude
---

## Why

A seeded shop can roll nothing useful for the current build, and then the gold
collected on the level buys nothing. One reroll per visit for a small fixed
price turns a dead shop into a decision (spend 10 gold for a second look or keep
it for the next sanctuary) without making the shop a slot machine.

## Scope

Systems: `Sources/SimulationCore/Session/` (`SanctuaryState`,
`SanctuaryShopInventory`, `CaveRun`),
`Sources/SimulationCore/Spells/SanctuaryShopGenerator.swift`,
`Sources/GamePresentation/` (`DisplayActionTag`, sanctuary panel),
`AppleHost/GameModel.swift`, `AppleHost/SimulationWorker.swift`,
`Sources/HUDRender/UICatalog.swift`, `docs/interfaces/hud.md`.

1. **Rule.** One `CaveRun` method rerolls the shop: only in the sanctuary, only
   while the visit's reroll is unused, only with at least 10 gold. It deducts 10
   gold, replaces every unsold offer with a fresh one of the same kind, and
   marks the reroll used. Refusals are typed (not in sanctuary, already used,
   insufficient gold) and change nothing.
2. **Determinism.** The generator takes a reroll index next to seed and level;
   index 0 is the inventory of entry. The rerolled inventory depends only on
   seed, level and index, not on what was bought before the reroll.
3. **Bounds.** Sold offers stay sold: a reroll never restocks a bought slot. The
   free perk choice is not rerolled. Rerolled perk offers still exclude active
   perks and the free choice.
4. **State.** Whether the reroll is used lives in the sanctuary state, so it
   resets on the next visit.
5. **Host and panel.** A worker command and a `DisplayActionTag` case; the
   panel shows a "Reroll (10 gold)" control, disabled when used or
   unaffordable. `UICatalog` gains the panel with the reroll used.
6. **Save.** If a run can be saved in the sanctuary when this goal is built, the
   used flag and reroll index are saved and round-trip tested; otherwise the
   parent goal's acceptance covers it.

Non-goals: more than one reroll, a rising price, rerolling single offers,
rerolling the free perk choice.

## Acceptance

- `swift test` green.
- SimulationCore test: a reroll with 10 or more gold deducts exactly 10,
  changes the unsold offers, keeps the count per kind, and keeps every price in
  its range.
- SimulationCore test: a second reroll, a reroll with 9 gold and a reroll
  outside the sanctuary return their refusals and leave the run equal to
  before.
- SimulationCore test: after buying one wand, a reroll yields two wand offers,
  not three.
- SimulationCore test: two runs with the same seed that buy different offers
  before rerolling get the same rerolled candidates for the slots both still
  have.
- SimulationCore test: the next sanctuary allows a reroll again.
- AppleHostTests: the reroll tag in the sanctuary changes the published offers
  and gold; outside it is ignored.
- `HUDRender --catalog <dir>` writes the reroll-used picture; path in the QA
  evidence. macOS app builds and launches.
- Showcase scenario: the sandbox cannot host a sanctuary; `## Result` says so
  and cites the picture.

## Result
