---
id: character-kick-input
title: Wire the kick action to macOS and iOS input
status: planning
priority: 45
complexity: 5
track: noita
depends: [character-kick]
blocked-by: []
areas: [app-host, simulation-worker]
runner: claude
---

## Why

`character-kick` added `CaveRun.kick(facing:)` and tested it in the simulation core, but no host calls it, so a player still cannot kick. PLAN.md pillar 2 (the player character and its tools).

## Scope

- macOS and iOS: a kick key or button reaches `CaveRun.kick(facing:)` through a `SimulationWorker` command beside the dig and paint commands. The host takes `facing` from the last non-zero horizontal input and keeps it until the next one; follow `character-dig-input` for the worker path and key choice.
- A `SandboxStep.kick` (or equivalent) so a showcase scenario can kick, and a way for scenarios to spawn rigid bodies, since no scenario has one today.
- One time-boxed scenario in `Sources/SandboxScenarios/Scenarios/` that shows the character kicking a rigid body across the cave, with its end-state fingerprint in `Tests/ScenarioFingerprints/` (`character-kick` is exempt only because nothing could reach the action).
- Ask the owner whether a kick should play a sound (`player/kick` in `docs/sfx-plan.md` needs a hook); the core emits no audio event for it today.
- Out of scope: recoil, knockback on creatures, kick speed or cooldown changes, kicking sand, water or oil (`character-kick-material-impulse`), the status gate (`player-kick`).

## Acceptance

- On macOS, with the kick input pressed beside a rigid body, the body gains horizontal velocity in the facing direction within a few ticks; pressing again inside the 15-tick cooldown does nothing.
- The same on iOS (simulator evidence is enough; no device claim).
- A headless test drives the new worker command and reads the body velocity.
- The showcase scenario's test shows the kick happens within its time box.
- `kick(facing:)` stays a host-called core method with no new simulation rule.
