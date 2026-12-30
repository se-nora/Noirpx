---
id: player-fluid-actions-gated
title: Frozen player cannot collect or pour with the flask; wand cast gate has its expiry test
status: todo
priority: 33
complexity: 2
epic: player
depends: [player-status-effects]
blocked-by: []
areas: [character]
runner: claude
refinement-costs: 1.79
refinement-costs-architect: 0.59
refinement-costs-manager: 1.20
---

## Why

A frozen player cannot move, cast or throw the flask, but can still scoop liquid
into it and pour it out: `CaveRun.collectFluid(at:)` and
`CaveRun.pourFluid(at:)` (dispatched from `.fluidAction` in
`AppleHost/SimulationWorker.swift`) do not read the status gate that
`CaveRun.throwFlask(at:)` reads. After this goal, frozen stops every flask
action. PLAN.md pillar 5 (player survival kit).

## Scope

- `collectFluid(at:)` and `pourFluid(at:)` in
  `Sources/SimulationCore/Session/CaveRun.swift` return `false` while
  `playerAttackBlocked` is set, with `!playerAttackBlocked` in the first guard.
  The rule is read from `StatusSlots`, not re-derived per status; `StatusSlots`
  does not change. Stunned players keep both actions (stunned blocks movement
  only).
- A test for the one uncovered case of the sandbox cast gate: a `.castWand` on
  the first tick after a freeze ends fires. A cast while frozen is dropped, not
  queued, and that skip is already tested in
  `Tests/SandboxScenariosTests/SandboxRunnerStatusGateTests.swift` (its helper
  hardcodes a 600-tick freeze and needs a duration parameter).
- `docs/interfaces/cave-world-and-cave-run.md`: the text on what frozen stops
  says every flask action, and the Dig text that compares it "like the other
  cell actions" no longer implies that all cell actions work while frozen. The
  PLAN.md "Survival kit" row says the same for collect, pour and throw.
- If `flask-only-liquid-inventory` is merged first, the flask placing call it
  adds is gated the same way.
- New tests go in their own file, not in `MaterialPaletteTests.swift`
  (`flask-only-liquid-inventory` removes those), and derive target cells from
  `character.cameraCenter`, since the body size can change.
- Showcase: none. A rejected action shows nothing on screen and no
  `SandboxStep` collects or pours; write that in `## Result`.
- Out of scope: new statuses, the streamed run
  (`streamed-run-player-statuses`), the kick (`player-kick`), painting and dig
  while frozen, and the guard order for extreme coordinates
  (`fluid-actions-reach-bounds-order`).

## Acceptance

- A test: a frozen player's `collectFluid` and `pourFluid` on targets that
  succeed without the status return `false`, leave the flask unchanged, and after
  one advance the `sessionDigest` equals that of a control run with the same
  status that made no call; on the first tick after expiry both calls succeed.
- A test: a stunned player can collect and pour.
- A test: a `.castWand` on the first tick after a freeze expires fires.
- The interface doc and the PLAN.md row state that frozen stops collect, pour
  and throw.
- The existing status-effect, flask and fingerprint tests pass unmodified (only
  the freeze-duration parameter is added to the sandbox gate test helper).
