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

Written at delivery.
