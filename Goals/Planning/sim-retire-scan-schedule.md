---
id: sim-retire-scan-schedule
title: Decide whether the scan schedule stays as a reference or retires
status: planning
priority: 45
complexity: 6
track: perf
depends: [host-phased-schedule]
blocked-by: [nora-decide-scan-retirement]
areas: [sim-engine, tests-infra]
---

## Why
The simulation core has two material-pass implementations, scan and phased, with duplicated write helpers (set, motion, thermal rules) and no test comparing them, so a rule change made to one can silently drift from the other. Retiring scan changes the default rule set and the golden digests, which is a project-owner decision.

## Scope
If scan retires: phased becomes the only schedule, the scan loop and its helpers are deleted, and golden digests are re-recorded as a hard cutover. If scan stays: add a structural guard, either shared write helpers or a test applying each helper to the same inputs on both paths.

## Acceptance
- Nora's decision is recorded in PLAN.md.
- The chosen path lands with the replay gate and checks green, and a full grep shows no references to the losing path.
