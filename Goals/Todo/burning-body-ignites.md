---
id: burning-body-ignites
title: A burning body sets fire to the fuel it touches
status: todo
priority: 42
complexity: 5
epic: materials
depends: [player-harm-step, wet-fire-interaction]
blocked-by: []
areas: [sim-rules, entities, persistence-core, sandbox-scenarios]
runner: claude
refinement-costs: 4.85
refinement-costs-architect: 2.24
refinement-costs-manager: 2.29
refinement-costs-po: 0.32
---

## Why

PLAN.md's opening says fire and creatures interact through one material
simulation. Today that runs one way: fire gives a body the burning status
(`Sources/SimulationCore/Session/Creature.swift`, `Session/CaveRun.swift`), and
the status then only costs health. No path leads from a burning body back to the
cells, so a burning enemy or a burning witch can cross an oil pool or a pitch
seam without lighting it. After this goal, fire travels with whoever is on fire.

## Scope

**Heating.** One `Simulation` function, called serially between material passes,
heats one cell for a burning body:

- It does nothing unless the cell is in bounds, resident, has a combustion row
  in `Materials/MaterialCatalog.swift` and is not burning. Today that is pitch,
  oil, blood, corpse, coal and wood; read the catalog, write no second list.
- It raises the cell's heat to that material's own ignition threshold through
  `MaterialBehavior.heated`, so the cell lights in the same tick.
- It writes through `setThermalState` only when the state changes.
  `setThermalState` wakes the chunk and marks a streamed chunk as changed from
  outside even for a no-op, and it does not check residency: the caller does.
- If `material-thermal-model` has landed, the burning body joins its list of
  heat sources and uses its heat scale.

**Which cells.** Every fuel cell inside the body, and every fuel cell that shares
an edge with it, for all six fuels alike. Corners and gaps do not count. If
`burning-liquids-hurt` has landed, share its body-contact cell walk with the
fuel filter as a parameter; otherwise this walk is the one it will share.

**Cap.** At most 2 cells per body per tick and 64 per tick over all bodies.
These are starting figures, not measured. Bodies are served in index order from
a start that rotates with the tick, so none starves; within a body, from the
feet row upward, ascending x. Already burning cells do not count. The witch has
her own 2.

**Who and where.**

- Every creature kind that can burn, in both run types, worms included (their
  segments are body cells): after the main loop of `CreatureTick.advance`,
  beside the worm excavation block. Emberwing is fire immune and never burns.
- The Cave Run witch: right after `advancePlayerStatuses()`, where water has
  already put the burning out.
- A dead creature heats nothing from the next tick on.

No random numbers, no queue and no new saved state. Replays change, so take the
next free `SaveCodec.rulesVersion`; no migration.

**Accepted.** The witch can light the pitch or wood under her own feet. No extra
limit: water and stepping off counter it, and dying on a long burning seam is a
fair outcome.

**Rejected ways to heat.** A `SimulationCommand` replaces cells and spends the
spell budget; painting `.fire` cells skips the ignition thresholds; heating
inside the phased material pass would depend on the worker count; a saved queue
adds save state.

**Out of scope.** Fire spreading from body to body, new materials, creatures
avoiding fire, statuses for the streamed player (`streamed-run-player-statuses`
gives that player this rule later), species auras (`creature-material-trails`
reuses this function and cap), the Facet Regent (it holds no statuses), and how
fast burning costs health (`creature-burn-rate`, which does not block this
goal).

**Showcase.** A burning worm carries fire into an oil pool. Use a worm: at
today's burn rate the other kinds die within 8 ticks. Set the length from the
measured events.

## Acceptance

- [ ] A body that is burning at the heating step and stands beside oil has a
      burning oil cell at the end of that tick: a creature in Cave Run and in the
      streamed run, and the witch in Cave Run. The same body not burning changes
      nothing.
- [ ] A creature of the lowest health among ordinary kinds, set burning beside
      oil, lights it before it dies. After its death it lights nothing more.
- [ ] A test loops over every `Material`: each one with a combustion row lights;
      every other material, sanctuary walls and empty cells are left identical by
      this step.
- [ ] Fuel that only touches a corner of the body, or sits one cell away, does
      not light.
- [ ] A body that enters water lights nothing from that tick on.
- [ ] No tick lights more than 2 cells per body or 64 overall through this rule.
      With more burning bodies than the cap serves, each still lights a cell
      within a tick count pinned by the test, and the same cells on every run.
- [ ] A streamed body at the edge of the resident area writes nothing outside
      it, and a burning body that touches no unlit fuel marks no chunk changed.
- [ ] Fuel lit this way is still burning or burned after its chunk is evicted
      and loaded again.
- [ ] Digests match across two runs of the same seed and across one and several
      workers. A save with the previous rules version is refused with the
      existing error.
- [ ] If `burning-liquids-hurt` has merged, a witch burning on a finite fuel
      patch stops burning within a pinned tick count once the fuel is gone.
- [ ] A scenario test pins, within the time box, the burning worm lighting the
      oil pool; `## Result` names the rendered MP4.
