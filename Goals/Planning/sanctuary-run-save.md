---
id: sanctuary-run-save
title: A run can be saved while in the sanctuary
status: planning
priority: 40
track: noita
depends: [level-complete-transition-wiring]
blocked-by: []
areas: [persistence-core, persistence-io, app-host]
---

## Why

PLAN.md pillar 4 (descent and run structure). Sanctuary state is not persisted
and saving there throws `SaveError.sanctuaryActive`, so quitting in the
sanctuary loses everything since the last save.
`level-complete-transition-wiring` only disables Save there.

## Scope

- Persist sanctuary state (shop inventory included) in the run save format and
  restore into the sanctuary; re-enable Save and Save & Quit.

## Acceptance

- A draft for the refinement pass: save in the sanctuary after a purchase, load,
  and find the same offers, gold and wands, then continue to the next level.

## Result

Written at delivery.
