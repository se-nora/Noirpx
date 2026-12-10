---
id: spell-modifier-payloads
title: Trigger, timer, and death payload modifiers
status: inprogress
priority: 10
complexity: 7
track: noita
depends: [spell-modifier-core-effects]
blocked-by: []
areas: [spell-system]
runner: claude
group: spell-modifier-effects
---

## Why

Trigger, timer, and death are the deepest Noita modifiers: the carrier fires a
payload spell on impact, after N ticks, or on death. They need a payload
contract on the blueprint/entity and spawn logic in the projectile lifecycle.
This goal adds that mechanism plus single-level wand wiring.

## Scope

Payload contract:
- Add `PayloadTrigger` enum (`onImpact`, `afterTicks(UInt16)`, `onDeath`) and
  `payloadTrigger: PayloadTrigger?` + `payloadBlueprintId: String?` to
  `ProjectileBlueprint` (default nil).
- Carry `payloadTrigger`, `payloadBlueprintId`, and a `payloadFired: Bool` guard
  on `ProjectileEntity` (session-only, not snapshotted), copied in
  `Simulation.spawnProjectile`.

Modifier effects in `WandController.applyModifier`:
- `trigger` sets `payloadTrigger = .onImpact`.
- `timer` sets `payloadTrigger = .afterTicks(60)` (fixed 1s first slice).
- `death` sets `payloadTrigger = .onDeath`.

Wand wiring (single-level lookahead):
- When a carrier fires with a payload trigger queued, scan forward from the next
  slot for the next non-modifier spell and attach its `blueprint.id` as
  `payloadBlueprintId`.
- Skip the consumed payload slot when advancing slots; clear the consumed-slot
  marker on sequence end and `cancelCast`.
- No payload found → carrier fires without a payload.

Simulation lifecycle:
- In `Simulation.advanceProjectiles`, fire the payload once (`payloadFired`
  guard) at the impact cell (`onImpact`), when `age >= n` (`afterTicks`), or on
  expiry (`onDeath`). Payload direction = carrier velocity direction.
- Collect payload spawns in a local array and append after the projectile loop
  to avoid mutating `projectiles` during iteration.

Add `trigger`, `timer`, `death` recipes to `RecipeRegistry.standard` with
`flags: [.isModifier]`.

Out of scope: recursive/nested payloads (belongs to
`spell-modifier-chaining`), multicast/divide_by, wand UI.

## Acceptance

- [ ] `trigger` fires the next spell on carrier impact; test asserts the
      payload entity spawns at the impact cell with the expected blueprint id.
- [ ] `timer` fires the payload after N ticks; test asserts spawn at the
      expected tick and position.
- [ ] `death` fires the payload when the carrier expires; test asserts spawn at
      the expiry cell.
- [ ] Payload slot is skipped (not double-cast) and cleared on
      `cancelCast`/sequence end.
- [ ] Payload fires exactly once per carrier (`payloadFired` guard).
- [ ] Same seed + wand + inputs = bit-identical (deterministic replay test).
- [ ] `trigger`/`timer`/`death` recipes resolve in `RecipeRegistry` and match
      after base recipes.
- [ ] `swift test --parallel -c release` passes.
- [ ] No presentation-layer mutation of simulation state.

## Result

Trigger, timer and death modifiers (recipes: magicLiquid over gunpowder / sand / blood; "Death Trigger" is the name of death) make a carrier projectile release the next non-modifier wand spell as a payload: on impact (a bounce counts), when the carrier's age reaches 60 ticks, or on any end of life (impact, lifetime or range expiry).

- Contract: `PayloadTrigger` enum; `ProjectileBlueprint` `payloadTrigger`/`payloadBlueprintId`; session-only `ProjectileEntity` `payloadFired`/`lastBounceCell` (not snapshotted, not saved, no `rulesVersion` change).
- `WandController` attaches the payload id on every carrier copy (multicast, double_cast, divide_by) and spends payload mana/cooldown once at carrier fire. It skips the payload slot via `advanceToNextSlot` (no persisted marker) and consumes modifier slots between carrier and payload without applying them. The carrier fires plain when no payload slot exists, it is on cooldown, or it is unaffordable.
- `Simulation.advanceProjectiles` releases at most once per carrier in the standard and digging branches, and spawns the registry blueprint after the loop in carrier order. Nothing spawns for zero velocity, outside the world, or an unknown id.
- Registry is now 21 recipes (test counts 18->21, 43->61 placements updated).
- Sandbox: `SandboxAction.castWand(aim:)` added; the runner ticks a `WandController` each step (an idle wand changes no existing scenario), and validation accepts modifier ids when a castable spell is loaded.
- Showcase `timer-payload-bomb` (`SandboxCatalog.all`, fingerprint `Tests/ScenarioFingerprints/timer-payload-bomb.txt`), `durationTicks` 89 with rationale. Measured: castWand tick 10, carrier first visible tick 12, release tick 71 (carrier age 60), bomb explosion flash tick 77, carrier impact tick 85, flash end tick 88. MP4: /Users/nora/Noirpx-worktrees/spell-modifier-payloads/.goal/showcase/timer-payload-bomb.mp4 (33 KB, 45 frames at 30 fps).
- Docs: `docs/interfaces/spells-crafting.md` (payload contract and limits), `PLAN.md` sandbox section.
- Checks: `PayloadModifierTests` 28 passed; focused run over Modifier/Wand/Crafting/Digging/Projectile/Replay/Footprint/SlotPicker/SaveCodec/Sandbox/Scenario suites 259 passed; `scripts/checks.sh <wt> --quick` exit 0 (2200 passed, 37 skipped, 31 swift-testing passed, warning gate 0 warnings). These counts are from before the final rebases onto `main`.
- Delivery used `--checks quick` (core-only, no rendering change). `--checks full` failed twice, each time with 2286 passed and 2 failed: `StreamedWorldSlowTests/testFullDescentMeetsCeilingsAndTickBudget` and `StreamedWorldPrioritySlowTests/testFullPriorityDescentPasses`, `XCTAssertEqual failed: ("["P95"]") is not equal to ("[]")` (8000 us ceiling), at 1-minute load average 108 and 126. Run alone at load about 60, both pass (P95 834 and 1509 us); this branch adds no per-tick work to those scenarios. They have not passed inside the full parallel run on the final tree.
- Because the full tier stopped at that step, the ThreadSanitizer phased replay gate and the headless smoke have not run for this branch, and of the app-hosted tests only `SandboxWorkerTests`, `MetalRendererTests` and `GameModelSandboxTests` ran (Release, 38 passed).
- Known limits / unverified: macOS and iOS-simulator builds succeeded in the delivery checks, but there was no manual launch or visual check of the app. The showcase MP4 was rendered but not viewed (ticks are test-asserted only). No physical-device or performance measurement. A payload released into a blocking cell usually impacts on its first advance; creature hits are not impacts; a payload bomb released by an impact on a `sanctuaryWall` at least 2 cells thick starts inside indestructible material and so craters nothing (a directly cast bomb craters the near side); zero-velocity (e.g. gravity apex), world-edge and unknown-id releases spawn nothing and still use up the carrier's one release. The shop pool offers the new modifiers, so offer rolls for a seed change. `Simulation.projectiles` became `private(set)` (module-internal read access for tests).
- QA skipped: core-only change with reviewer APPROVE and tester PASS covering every criterion.
- Follow-ups (already named by the goal group or optional, no new goal files): `spell-modifier-chaining` (nested payloads), configurable timer duration, payload spawn offset (last free cell).
