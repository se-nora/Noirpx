---
id: material-motion-profiles
title: Declare material motion bounds once
status: planning
priority: 47
complexity: 6
runner: claude
track: noita
depends: [material-property-catalog]
blocked-by: []
areas: [sim-rules]
---

## Why
`MaterialVelocityResolver` and `SaveCodec.isValidMotion` each switch on material for motion bounds. The two can drift apart, and a new moving material needs both edits.

## Scope
Declare each material's motion profile in the `MaterialProperties` catalog and make the velocity resolver and the save validation read it. Byte-identical behaviour; save format unchanged.

## Acceptance
- Neither file switches on material for motion bounds.
- Existing saves load and existing digest and replay tests pass unchanged.
- A test pins the pre-change bounds of every material.

## Result
