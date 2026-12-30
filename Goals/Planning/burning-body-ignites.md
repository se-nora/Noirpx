---
id: burning-body-ignites
title: A burning body sets fire to the fuel it touches
status: planning
priority: 42
track: noita
depends: []
blocked-by: []
areas: [sim-rules, entities, persistence-core, sandbox-scenarios]
runner: claude
---

## Why

PLAN.md's opening says fire and creatures interact through one material
simulation. Today that runs one way: fire gives a body the burning status
(`Sources/SimulationCore/Session/Creature.swift:1102-1105`,
`CaveRun.swift:1048-1052`), and the status then only costs health
(`Creature.swift:1192`, `CaveRun.swift:1480`). A search of `Sources/` for uses of
the statuses found no path from a burning body back to the cells. A burning
enemy can walk through an oil pool or along a pitch seam without lighting it.

## Scope

- While a body burns, the flammable cells it overlaps or touches are heated
  through each material's existing ignition threshold.
- Writes are capped per tick and ordered deterministically.
- One rule for creatures in both run types and for the Cave Run witch.
- Replays change, so the rules version is bumped.
- Out of scope: fire spreading from body to body, new materials, creatures
  avoiding fire, statuses for the streamed player
  (`streamed-run-player-statuses`), and species auras.

Closest goals: `creature-material-trails` (a species' own aura, whatever its
status; share its write path and cap if it lands first), `burning-liquids-hurt`
(the other direction, fuel to body), `material-stains-and-coatings` (bodies
catching fire) and `wet-fire-interaction` (when a body may burn at all).

Risk: the witch can light the pitch or wood she stands on, and with
`burning-liquids-hurt` that can keep her burning. Refinement decides whether that
needs a limit.

Open question for refinement: which command path a body uses to heat cells.

## Acceptance

- A burning creature beside oil ignites it within a tick count pinned by the
  test; the same creature not burning ignites nothing. The same holds for the
  burning witch in the Cave Run.
- A body put out by water ignites nothing from that tick on.
- Rock, sanctuary walls and empty cells are unchanged.
- The per-tick cap holds with many burning bodies.
- Digests match across two runs of the same seed and across worker counts.
- Showcase scenario: a burning creature carries fire into an oil pool, with the
  ignition pinned by a test inside the time box.
