---
id: gas-liquid-phase-change
runner: claude
title: Gas expansion on boil and contraction on condense
status: todo
priority: 50
complexity: 3
epic: materials
depends: [material-thermal-model, phase-change-expander, phase-change-integration, phase-change-contracts, phase-change-verify]
blocked-by: []
areas: [sim-rules]
group: gas-liquid-phase-change
---

## Why

Water↔steam exists but boiling is a 1:1 cell swap: one water cell becomes one steam cell. Noita's boiling liquid expands — it fills caves, pushes matter, and reads as one thermal system instead of a localized swap. Volume expansion/contraction is the highest-emergence-per-line material interaction missing from sim-rules (pillar 1). The generic phase machine (boil/freeze/melt/condensation thresholds) lives in material-thermal-model; this goal owns only the expansion and contraction side of liquid↔gas conversion.

## Scope

In sim-rules, when material-thermal-model's phase machine converts liquid→gas, spawn K gas cells (K from the catalog, default 2-4 per material) into empty or displaceable neighbors, capped per tick; when gas→liquid, collapse K cells into 1 liquid cell. Expansion never overwrites solids. Data-driven via the material-property-catalog entries; K and phase pairs come from the same catalog rows material-thermal-model consumes. Replay-identical digests; seeded RNG only.

Non-goals: the phase machine itself (boil/freeze/melt/condensation thresholds — material-thermal-model), new materials (rosters), reaction-graph refactor, renderer changes.

## Acceptance

- Water at boil threshold becomes ≥2 steam cells within an asserted deterministic tick count; replay-identical digest across seeds.
- K steam cells condense to 1 liquid cell.
- Expansion is capped per tick and never overwrites solids.
- PhaseChangeTests green; full default test tier green; no Thermal/Reactions regression (swift test filter Thermal/Reactions).

## Evidence Required

New PhaseChangeTests with exact tick counts + digest; expansion count assertions per liquid; full default tier green; no test over 3 s.

## Sub-goals (depends)

- phase-change-expander — core expansion/contraction logic + tests
- phase-change-integration — Simulation.advance integration + per-tick cap
- phase-change-contracts — docs updates, digest/rules version bump
- phase-change-verify — benchmark, manual verification, performance guard