---
id: projectile-impact-light-publication
title: Spell impacts show an effect, and glowing spells light it
status: todo
priority: 30
complexity: 5
epic: spells-and-wands
depends: [scenario-capture-lighting]
blocked-by: []
areas: [sim-rules, rendering]
runner: claude
refinement-costs: 2.49
refinement-costs-general-purpose: 2.35
refinement-costs-manager: 0.14
---

## Why

A firebolt, a lava lob or a magic missile should light the cave where it hits. The render code for
that light exists and has never run: `RenderFrameBuilder.computeParticleEmitters` looks for
projectiles with `hasImpacted`, but `Simulation.advanceProjectiles` moves impacted projectiles into
`impactedEntities` and publishes only `stillActive`. Serves PLAN.md pillars 2 and 6.

Owner rule (2026-12-29): effects are welcome and each needs a purpose; giving light is one. What an
impact does to heat and matter is spell-impact-effects.

## Scope

**Simulation: publish impacts as their own list.**
- Add `ProjectileImpact` (blueprint id, cell, tick) and `SimulationSnapshot.projectileImpacts`.
  Presentation data like `blastFlash`: outside the digest, not saved, no random draws.
- Never put impacted projectiles back into `snapshot.projectiles`: scenario fingerprints, projectile
  drawing, interpolation and creature hits read that list.
- Keep an impact with its original tick for `ProjectileImpact.maxLifetimeTicks` = 20, as
  `lastBlastFlash` does. Captures draw every second tick, so a one-tick list would miss impacts.
- Order: tick, then projectile order. Cap: 32; the oldest go first.
- Publish no impact for an explosive projectile (its blast flash already gives a light) or for one
  that leaves the world (it changes nothing there).
- Update every `SimulationSnapshot(` call, `Sources/SimBenchmark/IncrementalReconstruction.swift`
  included. Snapshot equality after save and load is tested (`ChunkFlowSaveTests`), and impacts are
  not saved: keep those tests valid without weakening them.

**Rendering: one light per glowing impact.**
- `computeLightSources` makes a `.spell` light from each published impact with today's formula:
  radius 6, intensity `lifetime / (lifetime + age)`, `castsOcclusion`, lifetime 20.
- Colour: the `emissiveLight` colour of the blueprint's `primaryMaterial`, else of its
  `secondaryMaterial`. If neither glows there is no light. In today's registry that gives firebolt,
  lava_lob, blood_boil (its fire) and magic_missile a light, and none to waterjet, ice_shard,
  acid_spray, golden_touch, steam_cloud and dig_bolt. No list of spell ids.
- The light comes from the published impact, not from an emitter, so no impact is lit twice and a
  material that does not glow gives no light.

**Rendering: every spell impact keeps a visible effect.**
- `computeParticleEmitters` makes one impact emitter per published impact, for every spell, in the
  colour of the material it places (digging bolt: the colour of what it digs).
- Its specks start at the hit cell and move outward with their age (`tick - spawnTick`), then fade
  within the impact's lifetime. Today `ParticlePass` advances them by one step only, which would
  draw a frozen ring up to 15 cells from the hit.
- The effect shows the impact's purpose: light for a glowing material, and the change to heat and
  matter for the others (spell-impact-effects). Owner: effects stay, and each has a purpose.

**Tests to move.**
- `ScenarioCaptureLightingTests`: replace the `magic == []` anchor and its message with the scenarios
  that show an impact light. Update the check "an explosion emitter without a blast flash", which impact
  emitters make false. The
  test that feeds an impacted `ProjectileSnapshot` feeds a `ProjectileImpact` instead.
- `LightingTests` (two uses of `hasImpacted: true`), and `ParticleSystemTests`,
  `RenderFrameContractTests` and `EntityInterpolationGoldenTests` where they use `.magic`.

Document the list in `docs/interfaces/snapshots-digest.md`.

**Out of scope:** what an impact does to the world, the light formula, the blast-flash emitter
(blast-sparks-ignite), blending lights between ticks (projectile-origin-and-light-interpolation).

## Acceptance

- On the impact tick of a firebolt, the snapshot holds one impact with its id, cell and tick, and the
  render frame holds one `.spell` light at that cell in fire's light colour. The light is weaker 10
  ticks later and gone after 20 ticks.
- The same light appears in the app's render frame and in the scenario capture.
- A test loops over every registry spell that can hit something: it gets a light exactly when its
  primary or secondary material has an `emissiveLight`, in that material's colour.
- A bomb hit gives exactly one `.spell` light; `testExplosionFlashTickTenLightsOnlyWithinTheSpellLightReach`
  passes unchanged.
- A projectile leaving the world publishes no impact. With 33 impacts inside 20 ticks, 32 are kept and
  the oldest is dropped.
- `snapshot.projectiles` never holds an impacted projectile.
- Every spell's impact shows specks that start at the hit cell, move between ticks and are gone by
  the end of the lifetime.
- Snapshot digests, `Tests/ScenarioFingerprints`, `rulesVersion` and `digestVersion` are unchanged.
- The lighting pass with 32 impact lights in view is measured against the 16.67 ms p95 frame budget
  and reported (local Mac figures only, not iPhone evidence).
- Showcase: a dark cave in which a firebolt and a magic missile each hit bare rock, with visibly
  different light colours. A test pins both impact ticks inside the time box. Its MP4 path is part of
  the QA evidence.
- `scripts/checks.sh --full` passes.

## Result
