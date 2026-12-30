---
id: run-brush-no-gold
title: The brush cannot paint gold in a run
status: todo
priority: 20
track: noita
depends: []
blocked-by: []
areas: [game-presentation, app-host]
runner: claude
complexity: 2
group: run-free-brush-gate
---

## Why
PLAN.md pillar 4 (run structure): gold is what a run spends in a sanctuary, so the brush
must not hand it out for free. Today the free mouse brush can paint gold in Cave Run and the Streamed Run,
and `CaveRun.collectGold` (`Sources/SimulationCore/Session/CaveRun.swift`) and
`StreamedRun.goldCellsInReach` (`StreamedRun.swift`) credit any gold cell near the
character without knowing where it came from. That is unlimited shop money. This was
read from the code, not reproduced.

This holds under either answer to the owner question in `run-free-brush-gate`, so it
does not wait for it.

## Scope
- Write the failing test first: in a run, paint gold beside the character and see it
  credited.
- Refuse gold where both platforms' click, drag and held input become a brush action:
  `BrushAction.perCell` and `BrushAction.held` in
  `Sources/GamePresentation/PaintedBlastTrail.swift` return nothing for `.gold`, through
  one shared rule.
- `GameModel.paint` (`AppleHost/GameModel.swift`) skips `BrushAction`; its only caller is
  a test in `AppleHostTests/GameModelSandboxTests.swift`. Delete it or route it through
  `perCell`.
- Do not filter in the worker's paint commands (`AppleHost/SimulationWorker.swift`; hosted
  tests set up worlds with them) or in `MaterialBrush.drawable` (it feeds the picker, the
  material cycle key and discovery).
- Gold stays selectable, because recipes use it as a crafting ingredient. With gold
  selected, painting into the world does nothing.
- SwiftPM test in `Tests/GamePresentationTests/BrushActionRunTests.swift` (it already
  drives a real Cave Run and Streamed Run); hosted coverage in
  `AppleHostTests/PaintStrokeWorkerTests.swift`.
- Say in `docs/interfaces/host-and-input.md` and `docs/interfaces/hud.md` that the brush
  places no gold.
- Non-goals: the rest of the free brush (`run-free-brush-gate`), a "gold cannot be
  painted" hint, gold made by spells (it stays real money: project owner, 2026-12-30),
  replays.

## Acceptance
- [ ] In both run kinds, neither a held press nor a drag with gold selected changes any
      cell, empty or occupied, and the run's gold total stays the same.
- [ ] In both run kinds, a gold cell put into the world without the brush input path is
      still collected and counted.
- [ ] Gold can still be picked and placed in the crafting grid, and a recipe that uses it
      still crafts.
- [ ] Painting another material, Erase and Explosion behave as before. No save, digest or
      scenario fingerprint changes.
- [ ] Sandbox playback is unchanged.
- [ ] The two interface documents say the brush places no gold.
- [ ] `## Result` says that Golden Touch still makes gold and that no sandbox showcase
      scenario fits a host input rule.

## Result
Written at delivery.
