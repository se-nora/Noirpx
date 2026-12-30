---
id: run-casts-held-input
title: The run casts from the held input in its own step
status: todo
priority: 6
complexity: 7
epic: spells-and-wands
depends: [run-owns-wand]
blocked-by: []
areas: [sim-rules, spell-system, simulation-worker, app-host, game-presentation, sandbox-scenarios, tests-infra, docs-interfaces]
runner: claude
---

## Why

Turning "the player holds the cast button" into shots takes several steps: ask
whether a cast may start, start it, tick the wand, stop it on release, spawn what
fired. That sequence is written out four times: in `SimulationWorker` for a Cave
Run, there again for a streamed run, in `SandboxRunner`, and in
`WorkerInputDeterminismTests`. The copies differ:

- A streamed run does not ask whether an attack block forbids casting.
- The scenarios try once and never release the button.
- When a step fails, a Cave Run publishes a tick that did not happen and logs
  nothing; a streamed run logs once and publishes nothing.

The worker also casts before it applies the tick's commands. A wand edit then
counts one tick late, and a shot fired in the old run can appear in a run that
has just started.

The project owner settled the design below. After `run-owns-wand` the run has the
wand; this goal gives it the casting too, so there is one sequence for the app,
the scenarios and the tests.

## Scope

Names are from 2026-12-30; search again before editing.

### 1. The input

- The input of a run's step also says whether cast is held, whether it was
  pressed this tick, and the aim. Many callers pass movement only, so the
  defaults mean no cast.
- The rule in `HeldCastRule` moves into `SimulationCore`. `HeldCastRule` and the
  wrappers `HeldInput.shouldAttemptCast` and `shouldStopCast` go.

### 2. The step

`CaveRun.advance` and `StreamedRun.advance` cast at the start of the step, through
one shared implementation, in this order:

1. When the run is over, or a Cave Run has completed its level, the step returns
   as today and does not touch the wand: no mana comes back, nothing fires. The
   next level still starts with full mana.
2. Read the attack block once, before anything changes.
3. Start a cast when it is held or pressed, the wand is idle, attacking is not
   blocked and there is an aim. A block only prevents starting. A press that
   cannot start a cast is dropped, not kept for later.
4. Tick the wand.
5. If cast is not held and the wand was casting before this tick, call
   `cancelCast()`, as today.
6. Spawn what fired, from the character's camera centre toward the aim plus each
   cast's offset. This comes before gold is collected and before the material
   tick.

No aim, no cast, and it costs nothing. Today mana is spent and no shot appears.
Without an aim the step treats the button as released. If the aim is lost while a
sequence runs, the sequence stops before the wand ticks, so no slot spends mana
without a shot.

A streamed step that throws leaves the run as it was, now including the wand, its
random stream, the projectiles and the projectile counter.

The step reports what the wand did: the result of a start attempt, and any shot
that could not be spawned.

### 3. The worker

- `advanceRun()` and `advanceStreamedRun()` pass the consumed input on and hold no
  casting code. Casting therefore happens after the tick's commands.
- On the tick that installs a run, the worker passes no cast input to the new
  run. Movement is passed as today. A button that is still held starts a cast on
  the next tick.
- Brush strokes, painted blasts and the exit shaft are now queued before the shots
  of the same tick appear, where today they come after. That must not change a
  digest.
- A failed step does the same for both kinds of run: log it once per run, publish
  nothing and leave `totalSteps` alone. A Cave Run's exit shaft job still ends.

### 4. The scenarios

- `SandboxRunner` drives the wand through the run's step. `castWand` means: hold
  until the firing sequence ends, then release, so that the wand does not cast
  again. While attacking is blocked, a `castWand` is skipped, as today.
- A wand that cannot start still throws `wandCastFailed`, and a shot that cannot
  spawn still throws `castFailed`, from what the step reports.
- Scenario scripts and `Tests/ScenarioFingerprints/` do not change.

### 5. Tests, docs and goals

- `WorkerInputDeterminismTests` drops its own casting sequence and uses the run's
  step. `HeldRuleTests`, `HoldToDrawTests`, `HeldInputCastPressTests`,
  `HeldInputAttackBlockTests` and `InputSlotTests` keep their assertions about
  casting, made against the run's step or the moved rule.
- The tests that use `failsNextAdvanceForTesting` (`WorkerTimingTelemetryTests`,
  `CreatureAnimationHostTests`) change to section 3's rule for a failed step.
- `castSpell(...)` on the two runs: once the step spawns the player's shots, make
  members that have no caller outside `SimulationCore` internal, and delete those
  that only tests call. The scenarios' `cast` step and `CaptureComparison` still
  use some of them.
- Bring up to date: `docs/interfaces/host-and-input.md` (it also says wrongly that
  `cancelCast()` can refund mana, and that only a Cave Run passes
  `attackBlocked`), `docs/interfaces/spells-crafting.md` (the casting steps),
  `docs/interfaces/cave-world-and-cave-run.md` and
  `docs/interfaces/world-streaming.md` (the order of a step), and PLAN.md where it
  describes casting in the worker.

### Non-goals

- Statuses in a streamed run (`streamed-run-player-statuses`). Its attack block
  is never set until then.
- Which one-shot actions travel in the input snapshot
  (`worker-snapshot-one-shots`).
- Creature casting, wand rules and balance, saved bytes.

## Acceptance

- [ ] `grep -rnE 'HeldCastRule|shouldAttemptCast|shouldStopCast' AppleHost AppleHostTests Sources Tests docs PLAN.md`
      returns nothing, and
      `grep -rnE 'tryStartCast|cancelCast' AppleHost Sources/GamePresentation Sources/SandboxScenarios`
      returns nothing.
- [ ] The casting sequence is written once and both runs call it.
- [ ] Tests run each of these on both kinds of run: hold casts again after the
      recharge; a press alone casts once; release stops the sequence and keeps the
      spent mana; no aim spends nothing; losing the aim stops the sequence.
- [ ] A test shows for a Cave Run that a frozen player cannot start a cast, and
      that a sequence already running goes on.
- [ ] A test shows that mana, cooldowns and firing sequence stand still after
      death (both runs) and after the level is complete (Cave Run), and that the
      next level starts with full mana.
- [ ] Worker tests show that a wand edit counts for a cast in the same tick, and
      that holding cast through a restart puts no shot into the new run's first
      tick and one into the second.
- [ ] A test gives a shot and a brush stroke, and a shot and a painted blast, in
      one tick, and gets the same digest as before the change.
- [ ] A test makes a streamed step throw while the wand is casting, and finds the
      run, its wand included, equal to the run before the step.
- [ ] A test for each kind of run makes two steps fail: one log line, nothing
      published, `totalSteps` unchanged.
- [ ] Digest pins, replay gate results and `Tests/ScenarioFingerprints/` are
      unchanged. If a replay moves because it holds cast at death, at the level
      exit or without an aim, `## Result` names the replay and the tick.
- [ ] `scripts/checks.sh <worktree> --quick` and `--full` pass; the macOS and iOS
      builds succeed with no new warning.
- [ ] In the Release macOS app, launched muted, holding cast works in a Cave Run
      and a streamed run, and the mana bar stands still after death.
- [ ] No showcase scenario: the existing `castWand` scenarios cover the casting.

## Result

Written at delivery.
