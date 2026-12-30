---
id: character-kick-material-impulse
title: Spike, kick impulse on sand, water and oil
status: todo
priority: 40
complexity: 6
epic: materials
depends: [character-kick, material-horizontal-velocity]
blocked-by: []
areas: [sim-rules]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why
`CaveRun.kick(facing:)` pushes rigid bodies only. Noita-like interaction also moves loose material: a kick that scatters sand or splashes water. PLAN.md pillar 1 (the simulation core). The owner picks how.

## Scope
A spike. It prototypes each option on the sand, water and oil cells of the kick rectangle and ships no rule change. Prototype code stays out of the shipping path.

Options, against the shipping behaviour (rigid bodies only):
1. Throw: carry the kicked cells as debris particles with the throw primitive the body splash uses (`Sources/SimulationCore/Entities/MaterialThrow.swift`, `BodySplash.swift`), within its throw limits.
2. Shove: move the cells once by ordinary commands, with no velocity and no particles.
3. Velocity: give cells horizontal velocity with the field `material-horizontal-velocity` adds. That field covers sand and water; the option includes what oil would need.

For each: conservation of matter, replay and worker-count behaviour, `SaveCodec` rules, save and digest version impact, cost per tick with no kick (must stay near zero), cost during a kick, memory per chunk.

Out of scope: input (`character-kick-input`), status gate (`player-kick`), wiring an option into the game.

No showcase scenario (spike).

## Acceptance
- [ ] The delivery ships `docs/comparisons/character-kick-material-impulse/index.html` as AGENTS.md "Spike comparison pages" describes, with synced video of every option and the shipping behaviour on the same sand, water and oil scenes, the measured figures, the recommendation and what was not verified.
- [ ] `overview*.png` beside the page shows labelled stills of every option side by side, readable on a phone.
- [ ] `~/.config/opencode/skills/noirpx-loop-v2/scripts/render-page.sh docs/comparisons/character-kick-material-impulse/index.html <dir>` prints `PAGE OK`, and its `page.png` has been looked at.
- [ ] A test or run shows each prototype gives the same digest on repeat and at different worker counts.
- [ ] Shipping digests, fingerprints and save versions are unchanged.
- [ ] `## Result` names the page's path and ends with the question as its own last paragraph, listing the choices: keep bodies only, throw, shove, velocity.

## Result

Written at delivery.
