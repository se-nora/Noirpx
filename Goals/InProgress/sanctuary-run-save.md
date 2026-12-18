---
id: sanctuary-run-save
title: A run can be saved while in the sanctuary
status: inprogress
priority: 24
track: noita
depends: [level-complete-transition-wiring]
blocked-by: []
areas: [persistence-core, app-host, ui]
complexity: 7
runner: claude
---

## Why

PLAN.md pillar 4 (descent and run structure): the safe zone between levels is
the natural place to stop playing. A run in the sanctuary cannot be saved:
`CaveRun.makeSaveState(wandRuntime:)` and `SaveCodec.encodeRun` throw
`SaveError.sanctuaryActive`, `CaveRun.restore(from:)` always returns
`.notInSanctuary`, and `SlotPickerFlow.saveAllowed(inSanctuary:runModifiers:)`
greys Save & Quit there. Quitting in the sanctuary loses everything since the
last save.

## Scope

- **Format** (`Sources/SimulationCore/Persistence/SaveCodec.swift`,
  `RunSaveState.swift`, `docs/interfaces/save-format.md`): the run save carries
  an optional sanctuary block with the `SanctuaryState.inSanctuary` payload:
  `level`, `enteredAtTick`, and the remaining `SanctuaryShopInventory` (each
  remaining spell offer and the wand offer with id and price, plus
  `generationSeed`). The offers themselves are stored, so a restore needs no
  unlocked-spell list from the host. The block is validated on decode like the
  other run fields (bounded counts, known blueprint ids, non-negative prices);
  a violation is a `SaveError`, classified in `RunLoadFailureKind`.
- **Core** (`Sources/SimulationCore/Session/CaveRun.swift`): `makeSaveState`
  no longer refuses in the sanctuary. `restore(from:)` rebuilds a sanctuary
  run: it checks the world metadata against
  `SanctuaryWorldGenerator(seed:level:width:height:)` instead of
  `CaveWorldGenerator`, sets the sanctuary fall limit and biome name as
  `enterSanctuary` does, and restores `sanctuaryState`. Hardcore runs stay
  unsaveable.
- **Retire the refusal** in one cutover: `SaveError.sanctuaryActive`,
  `RunSaveRefusal.sanctuary`, the `inSanctuary` parameter of
  `SlotPickerFlow.saveAllowed`, their tests and their doc mentions
  (`docs/interfaces/`, `INTERFACES.md`). Grep for each name before closing.
- **Host** (`AppleHost/GameModel.swift`, `AppleHost/SimulationWorker.swift`):
  Save & Quit is enabled in the sanctuary; a loaded sanctuary save shows the
  sanctuary panel from `level-complete-transition-wiring` with the saved
  offers, and Continue leads to the next level.
- The slot card of a sanctuary save names the sanctuary and the level it leads
  to (`SaveSlotMetadataExtraction`, `SlotPickerStyle.summaryLines`).

Non-goals: new shop content, rerolls, perks or healing rules
(`sanctuary-gameplay-space`); in-world sanctuaries
(`world-continuous-descent`); saving streamed runs
(`world-streaming-modified-chunk-persistence`); autosave.

Assumptions:
- Saves written outside the sanctuary before this change keep loading. Whether
  that is the same format version with an optional block or a new version with
  the previous one still decoded is the delivery pass's choice, recorded in
  `docs/interfaces/save-format.md`.
- The sanctuary stays a separate world reached through `nextLevel`, as it is
  until `world-continuous-descent` lands.

## Acceptance

- `SimulationCoreTests`: a run taken into the sanctuary with `nextLevel`, after
  one spell purchase, round-trips through `makeSaveState`, `encodeRun`,
  `decodeRun` and `restore`: `sanctuaryState` (level, tick, remaining offers),
  gold, wands, health, perks, flask and level are equal, and the snapshot
  digest matches.
- Replay: the restored run and an unsaved control both call `exitSanctuary()`
  and advance 100 ticks with the same inputs; their digests match.
- A purchased offer is not offered again after a load, and the wand offer stays
  gone once bought.
- A save fixture written outside the sanctuary before this change still loads
  to the same digest.
- Decode rejects a sanctuary block with an out-of-range offer count, an unknown
  blueprint id and a truncated block, each with a `SaveError`; none crashes.
  `RunLoadFailureKind` classifies every new case (no `default`).
- A hardcore run in the sanctuary is still refused with
  `RunSaveRefusal.hardcore`.
- `AppleHostTests`: in the sanctuary, Save & Quit opens the slot picker, saves
  and returns to the title; loading that slot yields a bundle with the same
  sanctuary inventory and gold; `.exitSanctuary` then yields the next level
  with wands, health, perks and play time carried over.
- `grep -rn "sanctuaryActive\|RunSaveRefusal.sanctuary\|Cannot save inside a sanctuary"`
  over `Sources`, `AppleHost`, `Tests`, `AppleHostTests`, `docs` and
  `INTERFACES.md` finds nothing.
- Screenshots from a macOS Release `--headless` run: the sanctuary panel after
  a purchase, the save picker over it, the title slot card of that save, and
  the sanctuary panel again after loading. The launched game is closed
  afterwards.
- Showcase: sandbox scenarios have no save slots (PLAN.md, "Isolation"), so no
  scenario fits; `## Result` says so and lists the screenshot paths as QA
  evidence.
- `swift test` passes, the macOS app builds and launches, and the iOS target
  builds.

## Result

A run can now be saved and loaded while in the sanctuary.

- Format: NRSV stays v7. Header flags bit 0 (`SaveCodec.sanctuaryBlockFlag`)
  marks an optional sanctuary block (level, entry tick, generation seed, spell
  offers, wand offer; offer ids are derived on decode). Old builds reject a
  flagged file as `unsupportedFlags`; flag-0 saves are byte-identical (a
  pre-change fixture still loads). Decision recorded in PLAN.md and
  `docs/interfaces/save-format.md` ("flag, not v8").
- Core: `makeSaveState` / `encodeRun` no longer refuse in the sanctuary;
  `restore(from:)` rebuilds the world with `SanctuaryWorldGenerator` and
  re-enters `.inSanctuary`. Hardcore stays unsaveable. Retired:
  `SaveError.sanctuaryActive`, `RunSaveRefusal.sanctuary`,
  `SlotPickerFlow.saveAllowed(inSanctuary:)`, with their tests and docs (grep
  empty).
- Host: Save & Quit is enabled in the sanctuary; a loaded sanctuary save shows
  the sanctuary panel with the saved offers (bought offers stay gone) and
  `.exitSanctuary` continues to the next level. The slot card shows
  "Sanctuary  Next level N" (`slot-card-sanctuary` in UICatalog).
- Checks: `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` rc 0 (3565 xctest
  passed, 47 skipped, 32 swift-testing, no new warnings); AppleHost hosted
  tests 77 passed; code review APPROVE; QA ACCEPT WITH LIMITS; PO ACCEPT.
  Delivery runs the full gate.
- Showcase: none. Sandbox scenarios have no save slots, so no scenario fits.
  QA evidence (macOS Release headless), all under
  `/Users/nora/Noirpx-worktrees/sanctuary-run-save/build/launch/sanctuary-save-run/`:
  `sanctuary-before-buy.png`, `sanctuary-save-1-panel-after-purchase.png`,
  `sanctuary-save-2-save-picker.png`, `sanctuary-save-3-slot-card.png`,
  `sanctuary-save-4-panel-after-load.png`.
- Known limitation: a sanctuary save does not keep carried wand parts
  (`carriedParts`) or the material palette; a player who saves there while
  carrying parts loses them on load. Follow-ups:
  `Goals/Todo/wand-component-assembly/wand-part-save-codec.md` (its text says
  "v5", refresh to v7) and `Goals/Todo/flask-only-liquid-inventory.md`; the
  planner should consider raising `wand-part-save-codec` now that this case is
  reachable.
- Follow-ups for the planner: the VoiceOver label of a sanctuary slot card
  (`SlotPicker.swift` ~332) should say "Sanctuary, next level N"; PLAN.md
  wording "shop offer ids are derived" could read "offer contents are stored;
  their ids are derived".
- Unverified: iOS runtime (build only, no launch); the Continue button click
  after a load (the test sends `.exitSanctuary` directly); play time is
  checked as `>=` the saved value; three reviewer minors left as-is
  (restore doc comment names only `CaveWorldGenerator`, encoder
  `Int32(sanctuary.level)` unguarded, the `>=` play-time check); PO could not
  confirm the headless game process exit from artifacts (it was stopped with
  `scripts/noirpx-headless stop`, PID confirmed gone).
