---
id: creature-defenses-and-status
title: Damage types, resistances, armor, and status effects
status: inprogress
priority: 37
track: noita
depends: [creature-species-framework, material-reactions]
blocked-by: []
areas: [sim-rules]
---

## Why
Every Noirpx creature takes the same damage from every source. Noita creatures are fleshy, armored, mechanical, or elemental, and burn, freeze, get poisoned, or conduct electricity differently.

## Scope
Add damage types (physical, fire, acid, electric, frost, explosive, poison) and a per-species resistance/immunity/weakness profile plus optional armor or shield points. Add creature status effects: burning, wet, frozen, poisoned, electrified, stunned, and berserk, with durations, sources, interactions (water quenches, frost freezes wet, electricity conducts through wet), and deterministic ticks. Keep player status effects out of this goal.

## Acceptance
- A resistance matrix test covers every damage type against fleshy, armored, mechanical, and elemental profiles. - Fire-immune creatures survive lava; mechanical creatures ignore poison but are weak to electric; armored creatures reduce physical damage until armor breaks. - Wet plus electric stuns; water removes burning; frozen creatures cannot move or attack until thawed. - Status tick order and durations replay identically; snapshot digest rules are documented and tested.

## Result
Implemented damage types, per-species resistances, armor, and status effects.

Changes:
- New: Sources/SimulationCore/Session/DamageType.swift — DamageType enum (physical, fire, acid, electric, frost, explosive, poison), ResistanceProfile, DefenseProfiles catalog (fleshy, armored, mechanical, elemental).
- New: Sources/SimulationCore/Session/CreatureStatus.swift — CreatureStatus enum, StatusEffect, StatusSlots, status apply/refresh rule, StatusTickResult.
- New: Tests/SimulationCoreTests/CreatureDefensesTests.swift — 17 tests covering resistances, armor absorption, status interactions, fire/frozen, deterministic replay golden digest.
- Modified: CreatureSpecies.swift — resistanceProfile/baseArmor computed from defenseProfile; remapped soft→fleshy, crystalstalker→mechanical, emberwing→elemental.
- Modified: Creature.swift — armor/statuses fields; applyDamage pipeline (resistance→armor→health→status side effects); tickStatuses with periodic damage and interactions; updated Equatable.
- Modified: CaveRun.swift — all damage paths route through applyDamage (projectiles, explosions); sessionDigest + fnv1aAppendWord for snapshot digest encoding; testInjectDamage with damageType; testMutateCreature/testApplyStatusToCreature helpers; lastProjectilePaths cleared after processing.
- Modified: ProjectileBlueprint.swift — damageType field default .physical.
- Modified: ExplosionDamageEvent.swift — damageType field default .explosive.
- Modified: Simulation.swift — lastProjectilePaths tuple extended with damageType; ExplosionDamageEvent created with damageType .explosive.
- Modified: RecipeRegistry.swift — firebolt=.fire, ice_shard=.frost, waterjet=.physical.
- Modified: docs/interfaces/snapshots-digest.md — added session digest section.

Stacking rule: refresh (max remainingTicks, max potency), never stack. Fire-immune species never receive burning (applyDamage short-circuits on multiplier 0.0).
CaseIterable added to Creature.Kind and Creature.State for digest index encoding.
Test helpers added to CaveRun: testEnqueueMaterial, testMutateCreature, testApplyStatusToCreature.

Test results:
- CreatureDefensesTests: 17/17 pass.
- CrawlerTests testLavaDamageAndCooldown: pass (updated to expect burning periodic damage despite material damage cooldown).
- Pre-existing failures unrelated to this goal: CrawlerTests testSpawnGenerationDeterministicAndValid and testSpawnGenerationAtSmallWorldSize (2 creatures instead of 5–7 at 256×128 seed 42; spawn logic untouched). InitialThermalStateTests testSetMethodsUseHookNotHardcodedLiterals (file path error in test environment).
