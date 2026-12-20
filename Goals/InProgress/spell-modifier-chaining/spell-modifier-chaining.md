---
id: spell-modifier-chaining
title: Spell modifier chaining
status: inprogress
priority: 35
complexity: 2
track: noita
depends: [spell-modifier-payloads, spell-modifier-divide-by]
blocked-by: []
areas: [spell-system]
group: spell-modifier-chaining
runner: claude
---

## Why

`Spell.isModifier` exists but full chaining logic is incomplete. Modifier chaining (Damage Plus → Trigger → Spark Bolt) is the core emergent gameplay loop of Noita-like wand editing. The stat modifier foundation (`spell-modifier-core-effects`) and multicast (`spell-modifier-multicast`) are already landed. The missing pieces are payload spells (Trigger/Timer/Death) and slot-sequence modifiers (DrawMany/DivideBy). This parent goal organizes the four children that complete chaining.

## Scope

Orchestrates four independently deliverable sub-goals:
- `spell-modifier-payloads`: Trigger/Timer/Death spells that carry a payload blueprint and resolve it on impact/timer/death (single-level lookahead).
- `spell-modifier-divide-by`: DivideBy modifier that splits a carrier into several copies fanned out on cast.
- `spell-modifier-nested-payloads`: Transitive payload resolution — a payload spell can itself carry a payload (Trigger → Trigger → Spark Bolt), bounded by `maxPayloadDepth = 2`.
- `spell-modifier-draw-many`: DrawMany consumes N following slots in one cast so modifiers drawn apply to spells drawn after them.

No production code changes in this parent goal; delivery is the merge of the sub-goals plus one parent-level replay test (`Tests/SimulationCoreTests/ModifierChainingReplayTests.swift`).

Out of scope: wand UI, sanctuary integration, character recoil application, copy-multicast beyond N=3 (hard cap), true multi-slot multicast (follow-up goal `spell-multicast-consume-slots`, depends on `spell-modifier-draw-many`).

## Acceptance

- [x] All four sub-goals merged (`spell-modifier-payloads`, `spell-modifier-divide-by`, `spell-modifier-nested-payloads`, `spell-modifier-draw-many`)
- [x] Deterministic replay across chained modifiers: same seed + wand + inputs = bit-identical resolution (covered per-child, verified once at parent level)
- [x] No presentation-layer mutation of simulation state
- [ ] `swift test --parallel -c release` passes on final integration

## Result

Tests-only parent delivery. The four sub-goals were already merged (`spell-modifier-payloads` 0.269.0, `spell-modifier-divide-by` 0.136.0, `spell-modifier-draw-many` 0.399.0, `spell-modifier-nested-payloads` 0.400.0). This goal adds `ModifierChainingReplayTests` (2 tests): `damage_plus, trigger, firebolt, trigger, golden_touch, trigger, waterjet, ice_shard` and the same chain inside a `draw_many` window, each replayed twice through `WandController` and `Simulation` for 200 ticks. Per tick the test compares casts, the final wand rng, projectile chain state (payload depth, damage bonus, payload ids), `snapshot.projectiles`, the digest and the whole snapshot; a different wand seed diverges. A bullet in `docs/interfaces/spells-crafting.md` describes it. No `Sources/` change; no presentation-layer code writes chain state (only `RunPersistenceFlow.swift:40,50` build `modifierQueue: []` reset values).

Evidence: focused run 2 passed; `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0 (4152 xctest passed, 49 skipped; 65 swift-testing passed; warning gate PASS); opus code review APPROVE; PO ACCEPT. The literal `swift test --parallel -c release` is replaced in this runner by `merge-goal.sh --checks full`, which gates the merge (the last box stays unchecked until it passes).

Showcase scenario: none, the goal is tests-only (exempt). Visual check not required (no ui, rendering or host paths). QA skipped: tests-only change in `spell-system`, reviewer APPROVE plus tester PASS give command results for every criterion.

Unverified: `divide_by` is not part of the parent-level chain (covered by its own tests); nothing on device or visual. Known gaps with existing follow-ups: `spell-payload-modifier-application` (modifiers inside a payload gap are skipped), `payload-depth-progression`.