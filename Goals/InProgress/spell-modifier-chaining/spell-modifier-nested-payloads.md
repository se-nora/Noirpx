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

## Result

Chains of two hops, capped by `ProjectileBlueprint.maxPayloadDepth = 2`. Hop 1 is
the carrier's `payloadTrigger`/`payloadBlueprintId`; later hops are
`ProjectileBlueprint.nestedPayloads: [PayloadLink]`. `WandController.resolvePayloadChain`
reads the chain from the wand layout when the carrier fires (the payload modifier
in the gap before a spell is that spell's own trigger; the last one in a gap
wins; mana and cooldown are charged in slot order at the carrier's fire; a
cooldown, unaffordable or missing slot truncates the chain; a trailing payload
modifier is dropped). `Simulation` spawns each payload with the carrier's next
link and `payloadDepth - 1`; release needs `payloadDepth > 0`. Session-only: not
in `ProjectileSnapshot`, saves or the digest; payloads draw no RNG. Non-payload
modifiers in a payload gap are skipped (follow-up below).

- Tests: `NestedPayloadTests` (15) for two hops, depth cap in wand and simulation,
  no-trigger termination, once per level under bounce and multicast copies,
  draw-many window, bit-identical replay. The goal's "Spark Bolt" is not in the
  registry, so the tests use firebolt, ice_shard, waterjet, golden_touch and bomb.
- Showcase: `nested-payload-chain` (firebolt -> golden_touch -> bomb on a wall,
  `durationTicks` 91, no idle tail; fingerprint recorded). The wall is 6 cells
  wide, not the 3 the spec suggested, so it survives the bomb blast and the
  firebolt hits it. MP4:
  `/Users/nora/Noirpx-worktrees/spell-modifier-nested-payloads/.goal/showcase/nested-payload-chain.mp4`.
- Evidence: code review APPROVE (opus); tester PASS (378 focused tests,
  `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0); QA PASS; PO ACCEPT.
  Visual app check not required for this goal.
- Unverified: the hosted `AppleHostTests` catalog id list, the macOS/iOS builds
  and the full checks run in `merge-goal.sh`; the literal
  `swift test --parallel -c release` was not run (a filtered run and `--quick`
  were); the showcase frames do not cover ticks 73-77 and 81-90; sub-check (a)
  in `testTruncationFallbacks` does not prove slot 4 was reached.
- Follow-ups filed: `spell-payload-modifier-application` (Todo),
  `payload-depth-progression` (Planning, owner decision).