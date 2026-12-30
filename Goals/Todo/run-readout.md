---
id: run-readout
title: One readout turns a run into what the HUD shows
status: todo
priority: 6
complexity: 7
epic: interface
depends: [snapshot-publisher, beacon-run-removal, run-casts-held-input]
blocked-by: []
areas: [hud, ui, app-host, simulation-worker, capture-tools, tests-infra, docs-interfaces]
runner: claude
---

## Why

`docs/interfaces/hud.md` says the headless tools build the same HUD tree as the
app. The tree is the same, but its input is not. The game, `HUDRender` and
`CaptureComparison` each turn a run into a `DisplayListState` with their own
code, and `PlayerStatusFlagsTests` has a fourth copy. The copies disagree:

| Fact | Game | `HUDRender` (UI catalog) | `CaptureComparison --hud` |
|---|---|---|---|
| Maximum health | with the perk bonus | without it | with it |
| Mana | the wand's real pool | always full | always 100 |
| Exit line | hidden in a sanctuary and while the exit is shut | only when a scene asks, and then without either rule | never |
| Statuses | shown | shown | never |
| Depth | from the spawn | from the spawn | always 0 |

So a catalog picture or a merge report video can show a HUD that the game never
shows. The cause is the size of the interface: `DisplayListState` takes about 90
flat values, about 30 of them facts about the run, and every caller works those
out again. `SnapshotBundle` repeats about 20 of them.

The project owner settled every design decision below.

## Scope

### 1. The type

Add `RunReadout` in `Sources/GamePresentation`: everything the HUD shows about a
run at one moment.

- It is built from a `CaveRun` or from a `StreamedRun`. Each run holds its live
  wand (`run-owns-wand`), so the wand is not passed beside it. A streamed run also
  needs the perks the host granted, which the worker passes today as `activePerks`. It cannot take a `SnapshotBundle`:
  that is app code, which the tools cannot see.
- It covers run facts only: world kind and size, seed, modifiers, position, tick,
  play time, depth, cells to the exit, level, biome name, sanctuary state (for
  both kinds of run), outcome, cause of death, health, levitation energy, mana,
  gold, kills, flask, statuses, perks, wands, next wand slot and boss. Menus,
  settings, open panels, screen size, brush, maps and session or daily bests stay
  outside, in the part the app owns.
- It always holds the true values. What a clip leaves out is decided in section 4.
- A value that follows from others is computed from them, not stored beside them:
  the exit line from the sanctuary state and whether the exit is open, the boss
  bar from the boss, outcome and sanctuary state (`BossBarState.init` has that
  rule). A picture posed in a sanctuary then loses its exit line by itself.
- Each rule is written once. Maximum health uses `CaveRun.effectiveMaxHealth`,
  the core's own rule, which no HUD code calls today; `SaveSlotMetadataExtraction`
  uses it too. The depth of a streamed run uses `StreamedWorldMap.depth`. Play
  time keeps one implementation of the two that exist (`CaveRun.playTimeTicks`,
  `RunRequestGate.playTimeTicks`).
- The fixed values a streamed run has no source for move here from
  `SnapshotPublisher`, still written once.

### 2. The game

- `SnapshotPublisher` builds the readout when it publishes. `SnapshotBundle`
  holds that one value instead of its separate run fields. It keeps what the
  renderer, camera and world map need: snapshot, character, creatures, render
  frame, world bounds, spawn, resident chunks, run generation, sandbox state and
  telemetry. `carriedParts` stays too: it feeds the wand assembly panel.
- `GameModel`, `MusicDirector`, `MusicMomentDetector`, `HeadlessSession`,
  `MetalRenderer`, `MetalSurface` and `TestWatch` read run facts from the
  readout. `GameModel` does not compute depth or play time itself, for the daily
  and session bests either.
- `SnapshotBundle.empty` has no readout. That replaces seed 0 as the sign of "no
  run" (two checks in `GameModel`, one in `MetalRenderer`). If a run can have seed 0, its HUD appears from now on:
  say so in `## Result`.
- Delete bundle fields that nothing reads afterwards (`isCasting` has no reader
  today).

### 3. The HUD state

- `DisplayListState` has one `run: RunReadout?` instead of the flat run fields.
  Components read `state.run`. It is nil when no run is on screen (title, seed
  entry, sandbox list and so on), and menus stop passing made-up run values such
  as a world of size zero. A component that shows run facts draws nothing without
  a run.
- Delete `playerBurning`, `playerPoisoned`, `playerFrozen` and `playerStunned`:
  only tests read them, the HUD uses the statuses.
- Merge `version` and `versionString` into one field; the game passes the same
  text to both.

### 4. The tools

- `HUDRender` and `CaptureComparison` build a real `RunReadout` from their run and
  show what the game would show. Pictures and videos may change for that reason.
  Expected: the exit line appears in most Cave Run pictures.
- `HUDRender` selects a scene's perks in the run before it builds the readout. The
  options `showRunDetails` and `showExitReadout` go, because the game always shows
  both. The catalog entry `exit-readout` then equals `playing-hud` and goes too.
- A scene that needs a pose (the 137 gold, 9 kills and "fire" of `death-summary`,
  the energy of `hud-levitation-master`, the boss bar, the streamed scenes) takes
  the real readout and changes only those values.
- `CaptureComparison --hud` shows a full pool of the active wand. It casts through
  `caveRun.castSpell`, which spends no mana.
- `HudBar` takes the list of its parts to draw; the game draws all of them. The
  scenario clips that show a part on purpose (`ScenarioRender.readoutState`: place,
  depth and gold; `caveStatusState`: the statuses) name their parts instead of
  passing a nil health and a mana pool of zero. Those clips look the same as
  before, so no exit line appears in them. Layout that asks for the height of
  `HudBar` (`SanctuaryPanel`, `InGameComponents`) follows the parts drawn.

### 5. Tests

- No initializer lists every value of the readout. A test that needs a special
  case starts from the readout of a real run, or from an empty one, and changes
  only the values it is about. About 80 places in the tests build a
  `DisplayListState` today; use one shared test helper, not one per file.
- Tests of the rules build the readout from a real run.
- `PlayerStatusFlagsTests` loses its own translator (`makeDisplayState(from:)`).
  Tests that check only the four deleted flags go; an assertion about a status that
  stays visible moves to the readout or `HudBar`.
- `CaveRunDisplayListPinTests` and other HUD pins are recorded again only where a
  rule above changes the picture. Open each new picture before pinning it.

### 6. Docs and goals

- `docs/GLOSSARY.md` (added by `snapshot-publisher`) gets **Run readout:** what the
  HUD shows about a run at one moment.
- Bring up to date: `docs/interfaces/hud.md`, `host-and-input.md` (exit readout,
  boss, place name, streamed bundle), `spells-crafting.md`, `snapshots-digest.md`
  and PLAN.md where they name moved fields.
- Open goals that add a run fact to `SnapshotBundle` or `DisplayListState`
  (`grep -rlE 'SnapshotBundle|DisplayListState|SnapshotPublisher' Goals/`; today
  `streamed-run-player-statuses`, `streamed-run-kill-count` and
  `streamed-guard-presentation`) name `RunReadout` instead. Leave a goal another
  pass has claimed alone and say so in `## Result`.

### Non-goals

- Any change to what the game shows, or to `SimulationCore` rules.
- Real values for the fixed streamed-run ones (they have their own goals).
- Splitting the menu and settings part of `DisplayListState`.
- The save slot format.
- How captures draw the world (`captures-draw-composed-frame`).

## Acceptance

- [ ] `grep -rnE 'playerBurning|playerPoisoned|playerFrozen|playerStunned|showRunDetails|showExitReadout' Sources Tests AppleHost AppleHostTests docs`
      returns nothing, and `DisplayListState` has one version field.
- [ ] `grep -rn 'perkMaxHealthBonus' Sources AppleHost` shows the sum with
      `maxHealth` only inside `CaveRun`. `cellsToExitBand` and `exitIsOpen` are
      combined into an exit line only in `RunReadout`.
- [ ] `DisplayListState` and `SnapshotBundle` have no field that repeats a value of
      the readout, except what section 2 lists for the renderer and camera.
- [ ] Tests on real runs cover: maximum health with a health perk; mana after a
      cast; the exit line outside a sanctuary, inside one, and with the exit shut
      by a boss; statuses; depth; a dead run; and a streamed run with granted perks,
      in and out of a sanctuary.
- [ ] A test gives the same Cave Run, with a health perk and a status, to the game's
      publish path, to `HUDRender` and to `CaptureComparison`, and the three `run`
      values are equal.
- [ ] A test shows that each menu state has no run and draws no HUD bar.
- [ ] A test shows that `HudBar` with some parts left out draws exactly the others,
      and that its height matches what it draws.
- [ ] The game's HUD is unchanged: the host's display lists for a Cave Run, a
      streamed run, a sanctuary, a death and the title are the same before and after.
- [ ] `HUDRender --catalog` runs before and after. `## Result` lists every picture
      that changed or went, each with its reason from section 4; all others are
      identical.
- [ ] The `ScenarioRender` clips with a partial HUD are identical before and after.
      A `CaptureComparison --hud` video is opened and its HUD checked.
- [ ] `## Result` lists every deleted test with its reason; no other assertion is
      weakened.
- [ ] Digest pins and `Tests/ScenarioFingerprints/` are unchanged.
- [ ] `scripts/checks.sh <worktree> --quick` and `--full` pass; the macOS and iOS
      builds succeed with no new warning.
- [ ] No showcase scenario: the game does not change.

## Result

Written at delivery.
