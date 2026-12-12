---
id: restart-keeps-run-modifiers
title: Restart keeps the chosen run modifiers
status: planning
priority: 35
track: infra
depends: []
blocked-by: []
areas: [app-host, simulation-worker]
---

## Why

The title screen offers run modifiers (Hardcore, No Sanctuary, Pacifist), and
`CaveRunSession.restart` builds the run without them, so Restart appears to drop
them. Found by reading code; not observed.

## Scope

- Reproduce it first, and check that dropping the modifiers is not intended.
- Restart of a cave run uses the modifiers the run started with.

## Acceptance

- A host test starts a run with a modifier, restarts it and sees the modifier on
  the new run.
