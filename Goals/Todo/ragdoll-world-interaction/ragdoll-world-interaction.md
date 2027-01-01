---
id: ragdoll-world-interaction
title: Her body and the world react to each other
status: todo
priority: 9
complexity: 2
epic: player
depends: [debris-matter-conservation, player-body-splash, ragdoll-world-response]
delivered-with: ragdoll-world-response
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

## Result

The three sub-goals are `debris-matter-conservation` (0.438.0), `player-body-splash` (0.451.0) and
`ragdoll-world-response`, which is delivered by this goal's merge.

The rule is stated once, in `docs/interfaces/ragdoll.md` under "What of her moves material", and linked from the
character, debris particle, world streaming and Cave Run docs. It is worded more closely than the acceptance above:
of her body, only the character box moves or removes material (body splash, gold pickup, and in `CaveRun` the
contact impulse on rigid bodies), while spells, blasts and rigid bodies move material by their own rules.

Leftover grep of sources, tests, `docs/`, `PLAN.md`, `README.md` and `INTERFACES.md` for the sub-goal ids,
`ragdoll-publish`, `ragdoll-core` and future wording about the ragdoll: no leftovers. The remaining hits are the
showcase scenario id `player-body-splash` (its source and the catalog order test) and the timing records in
`docs/test-suite-audit/merge-durations.tsv`. One stale sentence was corrected: the liquid flow push was no longer the
only reader of the flow field.
