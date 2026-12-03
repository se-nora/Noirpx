# Spec: acid-self-dissolve-bugfix

Goal: Fix acid self-dissolution — acid should not dissolve acid.
Priority: 1 | Track: sim-engine | Depends: none | Areas: sim-engine, sim-rules

## 1. Contracts & Interfaces

Public interfaces unchanged. No changes to:
- `Material` enum (stable, `acid` = 9)
- `MaterialAction`, `CellPosition`, `MovedTracker`, `ThermalCellState`
- `Simulation` API, tick ordering, command queue, snapshot/digest
- Save format wire layout (`SaveCodec`) — but `SaveCodec.rulesVersion` is bumped
- Host, renderer, input, HUD

**Rules version (required by docs/interfaces/materials-reactions.md §Digest and rules version):**
- This is a gameplay rule change (acid no longer dissolves acid). Old saves replays diverge.
- Bump `SaveCodec.rulesVersion` from 12 → 13 in `Sources/SimulationCore/Persistence/SaveCodec.swift:16`.
- `digestVersion` stays 18 (hash algorithm unchanged).
- Add a note to the `acid` entry in `docs/interfaces/materials-reactions.md` lines 16–19 recording the rule change: "Rule change (rulesVersion 12→13): acid no longer dissolves adjacent acid; it dissolves only solid/sand cells."

## 2. Data Flow

**Current (buggy) flow in `AcidBehavior.resolve()` line 18:**

1. Compute 4 cardinal neighbors of `source`
2. Filter: `canVisit && (material == .solid || .sand || .acid)` ← includes `.acid`
3. If `!candidates.isEmpty && (source.x & 3) == 0` → dissolve both cells to `.empty`

**Fixed flow:**

1. Compute 4 cardinal neighbors of `source`
2. Filter: `canVisit && (material == .solid || .sand)` ← `.acid` removed
3. If `!candidates.isEmpty && (source.x & 3) == 0` → dissolve solid/sand target only

**Observable behavior changes:**
- Adjacent acid cells: no dissolution (both remain `.acid`)
- Adjacent solid/sand: dissolution unchanged (both become `.empty`)
- Adjacent water/oil/blood/slime/magicLiquid: no dissolution (unchanged — already not in filter)
- Liquid movement (inherited from `LiquidMovementBehavior`): unchanged
- Thermal writes: only emitted when dissolution fires; unchanged

**Determinism:** RNG gate `(source.x & 3) == 0` unchanged. Traversal order unchanged. Digest changes only for seeds where adjacent acid cells existed and the gate passed — permitted by PLAN.md ("Rule changes may change old replays").

## 3. File Impact

| File | Line(s) | Change |
|------|---------|--------|
| `Sources/SimulationCore/Materials/AcidBehavior.swift` | 18 | Remove `|| material($0) == .acid` from filter |
| `Sources/SimulationCore/Persistence/SaveCodec.swift` | 16 | `rulesVersion` 12 → 13 |
| `docs/interfaces/materials-reactions.md` | 16–19 | Add rule-change note to `acid` entry |
| `Tests/SimulationCoreTests/MaterialBehaviorTests.swift` | 122–133 | Replace `testAcidDissolvesItself` with `testAcidDoesNotDissolveAcid` |
| `Tests/SimulationCoreTests/MaterialBehaviorTests.swift` | (append) | Add `testAcidDoesNotDissolveLiquids` |

Unchanged: `Tests/SimulationCoreTests/MaterialExpansionTests.swift` (`testAcidDissolvesSandRockSolids` retained as canonical acid+solid/sand test), all other tests, host, renderer.

## 4. Risks

| Risk | Impact | Mitigation |
|------|--------|------------|
| Determinism shift | Seeds with adjacent acid + passing gate now produce different digests | Allowed by PLAN.md; `rulesVersion` bump prevents old saves being silently loaded |
| Test churn | Other tests may implicitly rely on self-dissolution (cave gen counts, acid pool settling) | Run full `SimulationCoreTests` suite; update only expectations that explicitly assert self-dissolution |
| Scope creep | Touching liquid movement, density, thermal, or other reactions | Spec forbids changes outside the filter line and its direct tests |
| Vacuous liquid test | `testAcidDoesNotDissolveLiquids` could pass without exercising dissolve branch | Gate-passing source (`source.x & 3 == 0`, x=0) so the dissolve branch is reached |

## 5. Verification

| Acceptance criterion | Test / Command |
|----------------------|----------------|
| Line 18 no longer contains `.acid` | `git diff Sources/SimulationCore/Materials/AcidBehavior.swift` shows single-line removal |
| rulesVersion 12→13 | `grep rulesVersion Sources/SimulationCore/Persistence/SaveCodec.swift` |
| Acid pool does not shrink: two adjacent acid cells remain | `swift test --filter MaterialBehaviorTests/testAcidDoesNotDissolveAcid` passes |
| Acid still dissolves sand/solid | `swift test --filter MaterialExpansionTests/testAcidDissolvesSandRockSolids` passes |
| Acid does not dissolve water/oil/blood/slime/magicLiquid | `swift test --filter MaterialBehaviorTests/testAcidDoesNotDissolveLiquids` passes |
| Old `testAcidDissolvesItself` removed/inverted | `git diff Tests/SimulationCoreTests/MaterialBehaviorTests.swift` shows replacement |
| Full default tier green, no regressions | `swift test --parallel` (full default tier per PLAN.md test-tier budget) — includes `SimulationCoreTests` and `GamePresentationTests` (paints/simulates `.acid` at lines 505, 546) |

Manual sanity check (optional): Launch app, paint acid pool, observe it does not self-erase over several seconds.

## 6. Open Questions

None. One-line filter removal with direct test replacements; `rulesVersion` bump and doc note per repo convention.
