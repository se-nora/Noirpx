---
id: streamed-run-identity
title: Run identity for Streamed Runs
status: planning
priority: 30
complexity: 2
track: noita
depends: [run-save-permadeath]
blocked-by: []
areas: [app-host, persistence-io]
---

## Why

PLAN pillar 4: dying deletes the run's saves. Streamed Runs carry no run
identity, so death deletes only the slots the current session loaded or saved;
a Streamed Run saved in an earlier session and reloaded from another slot keeps
that other slot after death.

## Scope

- `installStreamedRun` takes the identity to install: a fresh UUID for
  `.newStreamedRun` and streamed restarts, the sidecar's for a streamed load
  (`.loadRun`'s `runIdentity`, today ignored for NRSW).
- Saves stamp it into the slot sidecar as Cave Runs do.
- No NRSW codec, StreamedRun or SimulationCore change: the identity lives
  only in `SaveSlotMetadata.runIdentity`.

## Non-goals

Death summary, autosave, slot-picker UI, NRSW format version changes.

## Acceptance

- Save a Streamed Run to slots 1 and 2, return to title, load slot 1, die:
  both slots are empty; another run's slot 3 is untouched.
- Identity-less streamed saves keep the nil-never-matches-nil rule.
- Hosted tests cover both; zero warnings.
