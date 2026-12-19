---
id: spell-modifier-nested-payloads
title: Recursive/nested payload modifiers
status: inprogress
priority: 32
complexity: 5
track: noita
depends: [spell-modifier-payloads]
blocked-by: []
areas: [spell-system]
runner: claude
group: spell-modifier-chaining
---

## Why

`spell-modifier-payloads` ships single-level lookahead only: a carrier fires one payload spell on impact, after N ticks, or on death. In Noita, payload spells can themselves carry payloads — e.g., Trigger → Trigger → Spark Bolt. Without recursion, chains die after one hop and the core emergent gameplay loop (Damage Plus → Trigger → Trigger → Spark Bolt) is incomplete. `spell-modifier-payloads` explicitly defers nested payloads to `spell-modifier-chaining` (line 53 of that goal file). This goal adds transitive payload resolution with a bounded depth cap.

## Scope

Payload chain resolution:
- When a carrier fires a payload spell, the spawned payload projectile inherits the payload spell's own `payloadTrigger`/`payloadBlueprintId` so chains resolve transitively.
- Add a `payloadDepth: UInt8` counter to `ProjectileEntity` (session-only, not snapshotted), initialized to `maxPayloadDepth` (default 2) and decremented at each hop.
- In `Simulation.advanceProjectiles`, after spawning a payload, if the spawned entity's `payloadTrigger` is non-nil and depth > 0, chain on the new entity with decremented depth. At depth 0, the payload spawns with no further payload trigger.
- `maxPayloadDepth` is a named constant in SimulationCore so it can be raised later without contract change.
- `WandController` wiring: the payload spell's own payload fields are already set by prior modifier application; recursion is handled at fire time, not wire time.

Recipes:
- No new recipes; this goal makes existing `trigger`/`timer`/`death` recipes chain correctly.

Out of scope: DrawMany (multi-slot consumption), divide_by, on-impact split, wand UI, sanctuary integration, character recoil application, true multi-slot multicast beyond N=3.

## Acceptance

- [ ] Two-hop chain: `Trigger → Trigger → Spark Bolt` fires Spark Bolt on first Trigger's impact; test asserts both hops execute with correct positions/blueprints/ticks.
- [ ] Depth cap: chain of depth 3 with `maxPayloadDepth=2` stops at depth 2; test asserts the third hop does not fire.
- [ ] Chain terminates cleanly when a payload spell has no `payloadTrigger`.
- [ ] Each level fires exactly once per carrier (`payloadFired` guard applies per carrier).
- [ ] Deterministic replay: same seed + wand + inputs = bit-identical chain resolution across hops.
- [ ] `swift test --parallel -c release` passes.
- [ ] No presentation-layer mutation of simulation state.