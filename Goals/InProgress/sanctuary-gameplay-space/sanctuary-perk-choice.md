---
id: sanctuary-perk-choice
title: Each sanctuary offers one free perk out of three
status: inprogress
priority: 22
complexity: 6
track: noita
depends: [level-complete-transition-wiring]
blocked-by: []
areas: [sim-rules, app-host, ui, hud, survival-kit]
group: sanctuary-gameplay-space
runner: claude
---

## Why

Perks are the run's long-term build choices, and the simulation core has all the
parts: `PerkType`, `PerkGenerator.generate(seed:level:unlockedPerkPool:)`
returning three seeded offers, and `CaveRun.selectPerk(_:)` applying one. No
host code calls `selectPerk`, no command or action tag reaches it, and no screen
shows an offer, so a player can never obtain a perk. The sanctuary between
levels is where the choice belongs: one free pick per visit, the same for a
given seed and level.

## Scope

Systems: `Sources/SimulationCore/Session/` (`SanctuaryState`, `CaveRun`,
`Perks/`), `AppleHost/SimulationWorker.swift` and `AppleHost/GameModel.swift`
(command and action tag), `Sources/GamePresentation/` (`SnapshotBundle`,
`DisplayActionTag`, the sanctuary panel component delivered by
`level-complete-transition-wiring`), `Sources/HUDRender/UICatalog.swift`,
`docs/interfaces/hud.md`.

1. **State.** The `SanctuaryState.inSanctuary` payload carries the perk choice
   of this visit: the three offers and whether one was taken. It is generated in
   `enterSanctuary` by `PerkGenerator` from `PerkType.allCases` minus the run's
   active perks, with the run seed and sanctuary level. Fewer than three perks
   left yields that many offers; none left yields an empty choice.
2. **Rule.** One `CaveRun` method takes a perk from the current choice: it
   succeeds only in the sanctuary, only for an offered perk, only once per
   visit, and then applies it through the existing `selectPerk`. Every other
   call returns a typed refusal and changes nothing. Leaving the sanctuary
   without choosing forfeits the choice.
3. **Host.** A worker command and a `DisplayActionTag` case carry the pick from
   the HUD to the rule; `GameModel` handles the tag only in the sanctuary.
4. **Panel.** The sanctuary panel shows the three perks with name and one-line
   effect, marks the taken one and disables the others after a pick. The perk
   text comes from one exhaustive switch over `PerkType`.
5. **Catalog and docs.** `UICatalog` gains the sanctuary panel with an open
   choice and with a taken perk; `docs/interfaces/hud.md` lists the new tag.
6. **Save.** If a run can be saved in the sanctuary when this goal is built
   (`sanctuary-run-save` merged), the choice state is part of the saved
   sanctuary block with a round-trip test. If not, nothing is persisted here and
   the parent goal's acceptance covers it.

Non-goals:
- New perk types (Todo `perk-expansion`).
- Perks sold for gold and the shop reroll (`sanctuary-shop-mix`,
  `sanctuary-shop-reroll`).
- A perk altar the player walks to (`sanctuary-gameplay-space`).
- Perk icons.

Assumptions:
- The pool is every `PerkType` not yet active; there is no perk unlock
  progression.
- Runs with the no-sanctuary modifier get no perk choice, because the choice
  lives in the sanctuary.

## Acceptance

- `swift test` green.
- SimulationCore test: for a fixed seed, entering the sanctuary after level 1
  twice yields the same three offers; a different level yields the offers
  `PerkGenerator` returns for that level.
- SimulationCore test: taking an offered perk adds it to `activePerks`; a second
  take in the same visit, a take of a perk not offered, and a take outside the
  sanctuary each return their refusal and leave the run equal to before.
- SimulationCore test: an active perk is never offered again; with all perks
  active the choice is empty and the panel shows no perk section.
- SimulationCore test: `exitSanctuary()` after a pick keeps the perk active on
  the next level; after no pick, `activePerks` is unchanged.
- AppleHostTests: the action tag in the sanctuary produces a bundle whose
  `activePerks` contains the perk; the same tag outside the sanctuary is
  ignored.
- GamePresentation test: the panel lists three perk entries with tags before a
  pick and no perk tags after it.
- `HUDRender --catalog <dir>` writes both new pictures; paths in the QA
  evidence. macOS Release `--headless` screenshots show the panel before and
  after a pick.
- macOS app builds and launches.
- Showcase scenario: the sandbox cannot host a sanctuary (scenarios run one
  authored world and have no level transition); `## Result` says so and cites
  the catalog pictures and headless screenshots.

## Result

Each sanctuary visit now offers one free perk out of three, drawn
deterministically from the run seed and the run level, never from active
perks. A take applies once through `CaveRun.takeSanctuaryPerk`; a second take, a
perk not offered and a take outside the sanctuary are refused and leave the run
unchanged. Leaving keeps a taken perk and changes nothing otherwise. The choice
is saved with the sanctuary (save format v7 header flag bit 1, no version bump;
older sanctuary saves regenerate an open choice). The panel is a separate
`SanctuaryPerkPanelComponent` placed per screen, so the shop's geometry is
unchanged (pinned by tests). Keys Y/I/O and a click or tap on a row take a perk.

Also changed (scope extension, reviewed): `SimulationWorker.applyNewRun` now
sets `wandController.perkValues`; before, the Quick Hands and Spell Efficiency
perks had no effect in the host app. Runs without perks are unchanged.

Showcase scenario: none. The sandbox cannot host a sanctuary (scenarios run one
authored world and have no level transition). Evidence instead:
- Catalog pictures (`HUDRender --catalog`): `build/launch/catalog/sanctuary-perk-choice.png`,
  `sanctuary-perk-taken.png`, `sanctuary-perk-choice-phone.png`.
- macOS Release headless screenshots: `build/launch/sanctuary-perk-choice-before.png`
  (three offers, keys Y/I/O) and `build/launch/sanctuary-perk-choice-after.png`
  ("Perk taken", Quick Hands taken, others dimmed).

QA ran (PARTIAL, no blocker); PO accepted with limits. Verification: unit run
356 passed, hosted subset 64 passed, `checks.sh --quick` green; delivery runs
`--checks full`. Visual check recorded UNVERIFIED (phone catalog picture has no
headless manifest).

Unverified dimensions:
- Keys I and O are covered by unit tests only; the app run used Y.
- No real click or tap on a perk row, nothing on a physical device (hit-region
  geometry is unit-tested).
- The iPhone portrait shop page showing the perks was never seen in a picture.
- The empty-choice panel (all perks active) has no picture.
- A taken perk's save and load through the running app is covered by codec and
  hosted tests only.
- The iOS Simulator app was built, not launched.
- Open nits: stale comment at `Sources/GamePresentation/SanctuaryPanel.swift:348`
  ("never below the top of the safe area"); unwrapped sentence at
  `docs/interfaces/hud.md:609`.
