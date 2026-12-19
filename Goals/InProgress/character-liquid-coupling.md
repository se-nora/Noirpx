---
id: character-liquid-coupling
title: Character pushed by liquid currents
status: inprogress
priority: 30
complexity: 8
runner: claude
track: noita
depends: [liquid-chunk-flow-field]
blocked-by: [liquid-chunk-flow-field]
areas: [character, sim-rules]
group: character-controller
---

## Why

Noita's liquids have velocity fields that push the player. This couples character movement to the material simulation's flow dynamics. Requires a liquid flow-velocity query per cell.
`liquid-chunk-flow-field` implements the per-chunk flow field and the `SimulationSnapshot.liquidVelocity(at:)` query.
This goal depends on it.

## Scope

Add liquid current coupling to `FixtureCharacter.advance`:

### Simulation Interface
- New query: `SimulationSnapshot.liquidVelocity(at: CellPosition) -> FlowVelocity` (Q8 cells/tick)
- Returns (0, 0) for non-liquid cells; for liquids, returns mean displacement of moved liquid cells in the chunk this tick
- Active for liquid materials: water, lava, blood, slime, oil, acid, steam, magicLiquid (via `material.isLiquid`, no `hasFlowVelocity` flag)

### Character Integration
- After character vertical movement, sample liquid velocity at character body center (or feet center)
- Apply drag: `character.velocity += liquidVelocity * dragFactor` (dragFactor = 0.25 Q8 = 64)
- Clamp added velocity to `maxLiquidPush = 4` quarter-cells/tick (1 cell/tick)
- Only applies when character is NOT grounded (airborne or clinging)
- Liquid velocity is deterministic from simulation state (no RNG)

### Determinism
- Liquid velocity derived from simulation tick state; same seed + inputs = bit-identical
- No new RNG consumption

## Acceptance

- Character pushed by flowing water/lava/blood/slime/oil/acid/steam/magicLiquid
- Push magnitude scales with liquid flow velocity (from material sim)
- Max push capped at 1 cell/tick
- Only affects airborne/clinging character (not grounded)
- Deterministic replay test passes
- Uses the liquid flow-velocity query defined by `liquid-chunk-flow-field`
- No presentation-layer mutation

## Result

An airborne character is now pushed by the liquid flow field: each tick `FixtureCharacter.advance` samples `snapshot.liquidVelocity(at:)` at the body centre, scales it by the drag factor 64/256, clamps it to 4 quarter-cells per tick per axis (1 cell per tick), and moves the character by that amount through per-axis Q8 carries (X stepped one cell at a time with the usual blocked check, no step-up; Y released into the vertical remainder). Grounded characters get no push and reset both carries. No RNG is used and the push reads only the snapshot argument.

Corrections to the goal text (spec-approved):
- Steam and fire are not liquids (`Material.isLiquid` is water, oil, lava, acid, blood, slime, magicLiquid); there is no `hasFlowVelocity` flag. Steam is covered as a negative test.
- The character has no velocity field, so "velocity +=" became a per-tick displacement carried in Q8 remainders. The X carry is Q8 (256 = 1 cell), not quarter-cells, because horizontal flow is at most 256 Q8 and quarter-cell truncation would almost never fire. `verticalVelocity` is never written by the push.
- There is no clinging state; the rule is airborne only (a jump tick counts as airborne).
- The push applies while a movement-blocking status such as stun zeroes input (`testCaveRunPushAppliesWhileStunned`).
- Fall distance counts the cells actually moved, push included; impact velocity is unchanged (`testPushMovesFallStartButNotImpactVelocity`).

Save format: the carry is not saved or digested, so `SaveCodec.rulesVersion` went 28 to 29 (older saves are rejected; the layout and digest are unchanged), `StreamedRunSaveLimits.validateCharacter` clears the carry before its equality check, and the Sanctuary save-fixture byte hash was re-recorded (old 15836354613911941686, new 3224523114157821391; only the header byte moved, the session digests did not). A run restored mid-push differs from a never-saved run by under 1 cell horizontally and under 1 quarter-cell vertically; load-then-advance equals never-saved only when both carries are 0 at the save. No replay golden and no existing scenario fingerprint moved.

Showcase: scenario `liquid-current-carry` (40 ticks; the airborne player is carried 9 cells downstream by tick 39, first landing on tick 25; a dry twin does not move), fingerprint `Tests/ScenarioFingerprints/liquid-current-carry.txt`, MP4 `/Users/nora/Noirpx-worktrees/character-liquid-coupling/.goal/showcase/liquid-current-carry.mp4`.

Evidence: CharacterLiquidCouplingTests 24 passed; 14 save, streamed-run and sandbox suites 295 passed; `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0 (xctest 3895 passed, swift-testing 65, replay digests match); the hosted `AppleHostTests/GameModelSandboxTests/testDefaultCatalogIsTheCaveRunListInOrder` passed. Code review APPROVE for both briefs. The visual check was not required (character and sim-rules areas, no host or renderer path touched). QA: PASS-WITH-NOTES.

Unverified:
- Feel and playtest; no iPhone or physical-device evidence; no performance measurement of the extra snapshot lookup.
- Chunk-resolution blockiness: the flow is a per-chunk mean, so the character is pushed by the chunk's mean flow even through still water near it (the showcase shows this: the drain 50 cells away drives the push).
- The StreamedRun caller advances the character before the world tick, so the push reads the previous completed tick (a one-tick lag).
- Weak flows (below 4 Q8 of drag after scaling) do nothing.
- The drain in the showcase leaves a stable checkerboard of gaps that does not refill; this may be a material-simulation oddity outside this goal.
- No position-level test at the 2048 field maximum (the clamp is covered at formula level).
- Hosted AppleHostTests beyond the one catalog test, and `--full` checks, are covered only by the merge gate.
