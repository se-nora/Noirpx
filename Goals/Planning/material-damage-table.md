---
id: material-damage-table
title: Declare material contact damage in the material catalog
status: planning
priority: 46
complexity: 5
runner: claude
track: noita
depends: [material-property-catalog]
blocked-by: []
areas: [sim-rules]
---

## Why
Which materials hurt creatures, wardens and runs, and by how much, is still written as per-material conditions in each consumer. A new hazardous material needs an edit in every one of them.

## Scope
Move the per-material damage values read by creature, chime warden, beacon run and cave run code into the `MaterialProperties` catalog. Byte-identical behaviour; values are not tuned.

## Acceptance
- Each damage value per material is declared once, in the catalog.
- Existing tests, digests and scenario fingerprints pass unchanged.
- A test pins the pre-change damage value of every material for every consumer.

## Result
