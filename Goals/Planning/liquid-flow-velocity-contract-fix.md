---
id: liquid-flow-velocity-contract-fix
title: Fix liquid flow velocity query contract (CellVelocity collision, aggregation, lifecycle)
status: planning
priority: 27
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

The architecture review of `liquid-flow-velocity-exploration` (post-delivery) found critical issues in the design note and follow-up goal that must be fixed before `liquid-chunk-flow-field` implements them:

1. **BLOCKER**: `CellVelocity` name collides with existing `Sources/SimulationCore/Session/CellVelocity.swift` (Int8 cells/tick, used by AudioEvent). The new type must be renamed (e.g., `FlowVelocity`, Int16 Q8).
2. **MAJOR**: `ChunkFlow` aggregation semantics undefined (sum vs mean) — sum scales with number of moving cells (up to 4096/chunk) and is dominated by displaced-liquid upward scans (up to 256 cells); mean is O(1) per moved cell and matches consumer expectation. Must pin to mean displacement of moved liquid cells per chunk, Q8, clamped to Int16.
3. **MAJOR**: Flow-recording mechanism undefined. The diff-based option (before/after cell positions) cannot recover displacement through chains/swaps and costs O(dirty cells) ≈ 1M comparisons, not the claimed O(dirtyChunks). Must pin: record (dx, dy) at each move-application site (`set()`/`applyVerticalMove`) in both scan and phased passes; aggregate per chunk during serial merge (order-independent → worker-count digest independence).
4. **MAJOR**: `chunkFlows` map lifecycle undefined — if persistent, stopped-liquid chunks keep stale non-zero flow pushing character through still water. Must clear map at start of each `advance()`; only chunks with liquid movement that tick get entries.
5. **MINOR**: Design C table claims transient field means "digest changes on load" — wrong; flow is recomputed deterministically, so load→advance reproduces identical flow and matching digest.
6. **MINOR**: Liquid-set hardcoded (8 cases) in query; should use canonical `Material.isLiquid`.
7. **MINOR**: `IncrementalSnapshot` naming mismatch; actual type is `SimulationSnapshot.IncrementalChunks`.
8. **MINOR**: `persistence-core` area listed but no `SaveCodec` change needed.

This goal updates the design note and `liquid-chunk-flow-field` to fix all of the above before implementation begins.

## Scope

### Design Note Updates (`docs/interfaces/liquid-flow-velocity.md`)

- §4.1: Rename `CellVelocity` → `FlowVelocity` everywhere; update struct to `dx: Int16, dy: Int16` Q8 cells/tick; add comment `// Q8, cap 2048 fits in Int16`; note relationship to existing audio `CellVelocity` (Int8 cells/tick, different scale).
- §4.2 Behavior table: output column says "chunk's `FlowVelocity` (mean displacement of moved liquid cells this tick, Q8, clamped to Int16)".
- §4.3: Add "Map is cleared at the start of each `advance()`; only chunks with liquid movement get entries; `liquidVelocity` returns zero for chunks without an entry."
- §4.4: Fix transient field row wording: "Flow is recomputed deterministically on each tick; load→advance reproduces identical flow and matching digest v21."
- §4.5: Replace inline 8-material set with `material.isLiquid` (to be added by `liquid-chunk-flow-field`).
- §5.1 Goal frontmatter: keep `id: liquid-chunk-flow-field` but update Scope and Acceptance per below.
- §5.2 (optional): Remove `liquid-flow-velocity-tests` if folded into implementation goal.
- Update all `chunkFlows`/`ChunkFlow` references to match new aggregation semantics.
- Fix `IncrementalSnapshot` → `SimulationSnapshot.IncrementalChunks`.
- Update `character-liquid-coupling` diff in §6 to reference `FlowVelocity` and mean displacement.

### Follow-Up Goal Updates (`Goals/Planning/liquid-chunk-flow-field.md`)

- Frontmatter: remove `persistence-core` from `areas` → `areas: [sim-engine]` (only needed for load→advance digest test, not SaveCodec).
- Scope: pin recording mechanism ("at each move-application site in scan/phased passes, aggregate per chunk during serial merge"), pin aggregation ("mean displacement of moved liquid cells per chunk, Q8, clamped to Int16"), pin map lifecycle ("cleared at advance start, entries only for chunks with liquid movement this tick").
- Add: "Add `Material.isLiquid: Bool` (canonical property replacing inline set)."
- Acceptance: add "Mean displacement matches manual calculation in controlled scenario (10 moving water cells in chunk, known displacements)."
- Acceptance: add "Phased worker-count (1,2,4,8) produces byte-identical `chunkFlows` and digest v21."
- Acceptance: add "SimBenchmark p95 tick ≤ 8 ms on M3 Release (no regression vs baseline)."

## Acceptance

- `docs/interfaces/liquid-flow-velocity.md` updated with all 8 fixes above.
- `Goals/Planning/liquid-chunk-flow-field.md` updated with pinned mechanism, aggregation, lifecycle, `Material.isLiquid`, and refined acceptance.
- No `Sources/` changes (this is a docs/planning fix).
- Architecture re-review passes (no blockers/majors remain).

## Result