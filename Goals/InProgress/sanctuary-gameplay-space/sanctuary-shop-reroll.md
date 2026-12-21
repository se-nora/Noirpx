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

The shop reroll works on macOS and on the larger layouts only. With a full shop
it cannot be reached on iPhone SE (landscape and portrait), iPhone in landscape
with insets, iPhone mini landscape with touch, SE portrait, 3x phone portrait
and iPad portrait. This is a gap in a core rule, not polish. The follow-up goal
`sanctuary-shop-compact-layout` (`Goals/Todo/sanctuary-shop-compact-layout.md`)
fixes it and should be run soon: the product owner asks for a priority above
23, ahead of other ui/hud work, and for it to add the missing tests and pin the
borderline case.

### What shipped

- SimulationCore: `CaveRun.rerollSanctuaryShop(unlockedSpellIds:)` returns
  `SanctuaryRerollResult` (rerolled, notInSanctuary, alreadyUsed,
  insufficientGold). `SanctuaryVisit.rerollIndex`, `isRerollUsed`,
  `rerollPrice` (10) and `maximumRerollIndex` (1).
  `SanctuaryShopGenerator.generate(... rerollIndex:)` and `rerolled(...)`;
  index 0 is byte-identical to the old generator, pinned by FNV digests.
- Save: v7 header flag bit 4 (0x0010) with one trailing u8 = 1, written only
  when the reroll was used, valid only together with bits 0, 1 and 2.
  `formatVersion` 7 and `rulesVersion` 32 are unchanged.
- GamePresentation: `DisplayActionTag.rerollSanctuaryShop`, accessibility label
  "Reroll shop", panel control.
- AppleHost: `SimulationCommand.rerollSanctuaryShop`, worker, GameModel guard,
  headless route `sanctuary-shop-rerolled`, hosted tests.
- UICatalog entries, docs, and the PLAN.md decision "One shop reroll per visit
  is a flag in v7" with the way back.

### Deviations from the goal text

- Scope item 2 ("depends only on seed, level and index"): rerolled perk offers
  also depend on the perks held at the moment of the reroll, because they must
  exclude held perks. The other kinds depend only on seed, level, index and the
  unsold count.
- Scope item 5 and brief item 7 (label "Reroll (10 gold)"): the label is
  "Reroll 10 gold", derived from `SanctuaryVisit.rerollPrice`, because the
  longer label grows the 3x portrait panel by 2 px.
- Brief item 10 ("keep the phone layout valid"): met because the geometry is
  unchanged where the control is absent, not because the button fits.
- Also accepted: wand and flask ids renumber from 0, so a sold id can return as
  a new offer; a sold-out reroll still charges 10 gold; there is no keyboard
  key.

### Layout decision (product-owner ruling, two rounds)

The control lives in the shop header row beside "Gold N". The row grows from 24
to 44 px while the control is present (the 44 pt touch target,
`docs/interfaces/hud.md:216`). Rejected: a fourth button on the button row
(widens the panel; "Reroll 10 gold", "Reroll 10g" and "Reroll" all failed), a
second button row (+50 px), and a 24 px control (breaks the touch target).

With the taller header, four pre-existing clearance tests failed unmodified:
`testPanelClearsThePlayerWithFiveRows`, `...SixRows`,
`testFullShopStaysInsideSafeArea` and
`testFourColumnShopLeavesPauseAndMapReachable` (logs `.goal/c-f-panel.log` and
`.goal/c-sanctuarypanel6.log`). Ruling: show the control only where the panel
still clears the player; otherwise it is absent (no hit region, tag or
accessibility element) and the geometry equals the pre-goal layout.

- Present: macOS 895x511 (plain and insets), iPad landscape 683x512, 3x
  landscape, iPhone mini landscape (touch false), SE portrait plain (touch
  false).
- Absent: the twelve keys pinned by the presence matrix test (SE landscape both
  touch values, iPhone landscape 852x393 with insets, iPhone mini landscape
  touch true, SE portrait touch true, SE portrait with insets, 3x portrait,
  iPad portrait).
- Two pre-existing pins changed by +20 px height and -20 y where the control is
  present, x and width unchanged:
  `SanctuaryPanelLayoutTests.testPanelTakesTheRelaxedColumnMinimumBelowTheRoom`
  ((8,372,219,196) to (8,352,219,216)) and
  `SanctuaryPerkPanelTests.testPerkPanelPlacementPerScreen` ("narrow tall touch
  true", same change). No other pre-existing assertion changed, except the
  renamed `testLoneRerollAndUnassignedFlagBitsStayRejected` (was
  `testUnassignedFlagBitStaysRejected`) and the all-tags list entry.

### Showcase scenario and evidence

No showcase scenario: the sandbox cannot host a sanctuary (exempt). Pictures,
in the worktree and not committed:

- `/Users/nora/Noirpx-worktrees/sanctuary-shop-reroll/.goal/catalog/sanctuary-panel-reroll-used.png`: catalog, used reroll, dim control, six offers.
- `/Users/nora/Noirpx-worktrees/sanctuary-shop-reroll/.goal/catalog/sanctuary-panel.png`: catalog, the standard sanctuary panel.
- `/Users/nora/Noirpx-worktrees/sanctuary-shop-reroll/build/launch/reroll-visual/sanctuary-shop-before-reroll.png`: Gold 1002, bright control.
- `/Users/nora/Noirpx-worktrees/sanctuary-shop-reroll/build/launch/reroll-visual/sanctuary-shop-rerolled.png`: Gold 992, dim control, new offers, same kind counts.

### Verification

Code review APPROVE (opus). Tester PASS: focused `swift test --filter` batches
with 0 failures; `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` EXIT 0
(xctest 4282 passed, 49 skipped; swift-testing 65 passed; warning gate 0 new);
hosted AppleHostTests `SanctuaryRerollHostTests` 6/6, `HeadlessStateRouteTests`
3/3, `SanctuaryPerkHostTests` 12 (21 tests, 0 failures). Visual check PASS
recorded (goalq). QA PASS WITH GAPS. PO ACCEPT. The full AppleHostTests suite
runs in delivery (`--full`) and gates it.

### Not verified

- Device touch ergonomics and VoiceOver speech.
- Phone and iPad geometry is covered by layout tests only, not captured.
- The unaffordable (9 gold) state is shown only by a test
  (`testRerollButtonDimAndUnclickableWithNineGold`); the used state is pictured.
- The `needsOfferPage` guard in `renderScaled` and the perk-page-with-button
  branch are untested: `testRerollInertOnPerkPageAtScaleTwoProvider` never
  reaches its in-shop-with-button branch, because the shop lists perks only
  where the control is absent.
- The control's presence can flip at a borderline layout between 2 and 4 digit
  gold amounts, because the header width includes the gold digits (untested).
  The follow-up goal makes the control present everywhere, which removes this.
