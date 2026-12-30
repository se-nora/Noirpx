---
id: run-owns-wand
title: Each run owns its live wand
status: todo
priority: 6
complexity: 7
epic: spells-and-wands
depends: [snapshot-publisher]
blocked-by: []
areas: [sim-rules, spell-system, simulation-worker, persistence-core, tests-infra, docs-interfaces]
runner: claude
---

## Why

A Cave Run's wand exists twice. `CaveRun.wands[0]` holds the slots and stats,
and a `WandController` in `SimulationWorker` holds a second copy of them plus
the mana, the cooldowns and the firing sequence. Code that changes one has to
copy the change into the other (`mirrorRunWandIntoController`, `deliverCraft`,
`applyNewRun`, `applyLoad`), and which copy is right depends on the field: the
run for slots, the worker for cooldowns. Copying the wrong way round overwrites
live cooldowns.

A streamed run has no wand at all. The worker keeps it beside the run, so saving,
loading and starting one each pass two values that belong together, and the save
code needs an error for a missing wand.

The project owner settled the design: a wand is part of the run. Creatures work
like this already; a creature's wand lives in its `Creature`. The player sees no
change. `run-casts-held-input` then moves the casting into the run's step.

## Scope

Names and line numbers are from 2026-12-30; search again before editing.

### 1. The run holds the live wand

- `CaveRun` and `StreamedRun` hold the live wand: slots, stats, mana, cooldowns,
  firing sequence, random stream and perk values. It is the only copy. Use
  `WandController`, which keeps its name. How the run exposes it is the
  implementer's choice, but no second `Wand` is stored beside it.
- A Cave Run's second wand gets the same shape, with its own mana and cooldowns.
  It still cannot cast.
- The run creates its own wands: full mana, idle, the run's seed, and the wand's
  position in the list as wand index. `WandController.streamedRunStart(seed:)`
  stays the rule for a streamed run's first wand; `StreamedRun` calls it.
- The next level carries the wands' slots and stats over, and starts them idle
  with full mana, as today.
- Today every sanctuary action re-installs the run, which leaves the wand idle
  with full mana: a purchase, a taken perk, a reroll, an assembled wand and the
  two grant commands. Keep that result, done by the run in one place.

### 2. Changes reach the live wand

- Crafting, a purchase, a slot change, a wand edit and wand assembly change the
  run's wand directly. A change to one slot leaves the other slots' cooldowns
  alone. A crafted spell starts with cooldown 0, as today.
- `perkValues` is set by the run in one place, whenever its perks change or it is
  loaded. A streamed run holds no perks and keeps the default values.
- `FasterManaRegenEffect` and `reapplyActivePerks()` change the wand's
  regeneration. The live mana pool must follow: `manaPool.maximum` and
  `manaPool.regenerationPerTick` always match the wand.
- Delete the command `discardWandEdit`. The edit buffer lives in `GameModel` and
  reaches the worker only on commit, so discarding only drops the buffer.

### 3. The worker

- Delete `wandController`, `mirrorRunWandIntoController`,
  `wandControllerForTesting` and the wand parameters of `applyNewRun` and
  `installStreamedRun`. Casting stays in the worker for now and works on the
  run's wand, in the same order as today.
- `SnapshotPublisher` reads the wand from the run.
- Applying a command or a tick must still change the run without copying its
  storage (`HostPhasedScheduleTests`).
- `SandboxRunner` uses the run's wand instead of its own `WandController`.

### 4. Saving and loading

- Saved bytes do not change, for either kind of run.
- `RunSavePreparation.saveState(run:)` takes only the run. It fills in the same
  fixed values as today for everything that is not saved: idle, slot 0, the run's
  seed, empty queues, and mana 100 with no cooldowns for the second wand.
- In a Cave Run save, live cooldowns are written in the wand runtime block. The
  wand block beside it has its own cooldown per slot, which the app's saves write
  as 0 today, because the run's copy never counted down. Keep writing what is
  written today.
- `CaveRun.restore(from:)` puts the saved mana and cooldowns of the first wand
  into the run. The worker no longer does it by hand. The second wand starts with
  full mana, as today.
- `makeSaveState(wandRuntime:)` keeps its signature. `cave-run-save-one-owner`
  replaces it.
- `StreamedRunCodec.encode` takes only the run and `decode` returns only the run.
  `streamedSaveBytes(run:)` loses `wands:`. The error `missingWand` goes, since
  it can no longer happen.

### 5. Tests, docs and goals

- Tests that read `wandControllerForTesting` read the run's wand. Tests of the
  copying are replaced by tests of the result: the live wand has the new slot and
  the other cooldowns kept counting. List deleted tests in `## Result`.
- Remove the comment on `WandController`'s default initializer that says
  `startCaveRun` reassigns it. Delete that initializer if only tests are left
  using it.
- Bring up to date: PLAN.md (the passages on wand perks and `applyNewRun`, and on
  creature wands), `docs/interfaces/host-and-input.md`,
  `cave-world-and-cave-run.md`, `spells-crafting.md`, `save-format.md`, `hud.md`
  and `world-streaming.md` (what a streamed run holds).
- Add to `docs/GLOSSARY.md`: **Live wand**, a wand together with its mana,
  cooldowns and firing sequence, owned by the run or creature that casts with it.

### Non-goals

- When and where casting happens, and what stops it (`run-casts-held-input`).
- Saving more of the wand (`cave-run-save-live-wand`,
  `streamed-run-save-live-wand`).
- The shape of the Cave Run save code (`cave-run-save-one-owner`).
- Casting with the second wand (`sanctuary-purchase-target-wand`).
- `WandController.applyModifierForTest`.

## Acceptance

- [ ] `grep -rnE 'mirrorRunWandIntoController|wandControllerForTesting|discardWandEdit\(preEditWand|missingWand' AppleHost AppleHostTests Sources Tests docs PLAN.md`
      returns nothing, and neither `SimulationWorker` nor `SandboxRunner` stores a
      `WandController`.
- [ ] A test compares saved bytes with bytes recorded before the change, for a
      Cave Run and a streamed run, each with mana spent and cooldowns running. The
      Cave Run also has a crafted spell and the faster mana perk.
- [ ] Tests show, on the live wand of a run whose other slots are cooling down:
      a crafted spell and a slot change leave those cooldowns as they were.
- [ ] A test takes the faster mana perk and shows that the mana in the live wand
      rises at the new rate, also after a save and load and on the next level.
- [ ] Tests show an idle wand with full mana after a restart, on the next level
      and after each sanctuary action named in section 1.
- [ ] A loaded run has the saved mana and cooldowns, for both kinds of run.
- [ ] `testAdvancingAndCommandsMutateTheRunWithoutCopyingItsStorage` passes
      unmodified.
- [ ] The wand is not part of `sessionDigest` or `stateDigest`. Digest pins,
      replay gate results and `Tests/ScenarioFingerprints/` are unchanged.
- [ ] `scripts/checks.sh <worktree> --quick` and `--full` pass; the macOS and iOS
      builds succeed with no new warning.
- [ ] In the Release macOS app, launched muted, a Cave Run and a streamed run
      cast, spend and regain mana, and keep it over a save and load.
- [ ] Pure refactor: no showcase scenario.

## Result

Written at delivery.
