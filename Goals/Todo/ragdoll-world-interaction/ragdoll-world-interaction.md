---
id: ragdoll-world-interaction
title: Her body and the world react to each other
status: todo
priority: 9
complexity: 2
epic: player
depends: [debris-matter-conservation, player-body-splash, ragdoll-world-response]
blocked-by: []
areas: [character]
runner: claude
group: ragdoll-world-interaction
refinement-costs: 7.34
refinement-costs-architect: 2.06
refinement-costs-manager: 4.47
refinement-costs-po: 0.81
---

## Why

PLAN.md pillar 1 (living material world) and pillar 6 (presentation and feel): a falling body displaces water and
sand, and blasts and currents move the witch's loose parts.

## Scope

Parent umbrella goal. Sub-goals deliver:

- `debris-matter-conservation`: a debris particle never loses the cell it carries.
- `player-body-splash`: falling into water or oil, or landing hard on sand, throws material.
- `ragdoll-world-response`: blasts and liquid currents move her loose joints (cosmetic).

Rules shared by all three: what moves material is driven by the authoritative 7x16 character box, never by ragdoll
joints. The ragdoll, hat and wand stay cosmetic: they write no cells or commands and are absent from digests and
saves.

Closing pass after the sub-goals: the interface docs state these rules once, and nothing left over from the split
remains.

## Acceptance

- The three sub-goals are merged.
- `docs/interfaces/` states that only the character box moves material and that the ragdoll is cosmetic.

## Non-goals

Joints, hat or wand pushing cells; authoritative or saved ragdoll state; buoyancy (`character-liquid-buoyancy`,
`rigid-body-buoyancy`); splashes from creatures and rigid bodies (`entity-entry-splash`); kick impulses
(`character-kick-material-impulse`).
