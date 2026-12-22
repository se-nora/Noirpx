---
id: character-kick-material-impulse
title: Spike, kick impulse on sand, water and oil
status: planning
priority: 40
complexity: 5
track: noita
depends: [character-kick]
blocked-by: []
areas: [sim-rules]
runner: claude
---

## Why

`character-kick` pushes rigid bodies only. Noita-like physical interaction also moves loose material: a kick that scatters sand or splashes water. Materials carry no velocity today, so this needs a design choice before any code. PLAN.md pillar 1 (the simulation core).

## Scope

A design spike, not an implementation. Compare options for giving a kick impulse to the sand, water and oil cells in the kick rectangle, with a measured prototype of each:

- What a material velocity field needs: storage per cell or per chunk, how the cellular update reads and decays it, and how it keeps same-seed replay bit-identical.
- The `digestVersion` impact and the save impact (`SaveCodec`): whether the field is digested and saved, and the version bump each option needs.
- A performance budget: cost per tick with no kick (it must stay near zero), cost during a kick, memory per chunk.
- At least one cheap alternative that needs no field, such as a one-shot displacement of the cells in the rectangle by an ordinary command, against the shipping behaviour (rigid bodies only).
- If `player-body-splash` has merged, its throw primitive (cells carried by debris particles) is one of the options; it does not settle the kick's carrier.
- Out of scope: the input binding (`character-kick-input`), the status gate (`player-kick`), wiring any option into the shipping rules.

## Acceptance

- The delivery ships the comparison page `docs/comparisons/character-kick-material-impulse/index.html` described in AGENTS.md "Spike comparison pages", with `overview*.png` beside it: every option against the shipping behaviour, the measured figures, the recommendation and what was not verified.
- The page states the `digestVersion` and save impact of each option and its performance budget figures.
- `## Result` names the page's path and ends with the question as its own last paragraph, listing the choices for the owner.
