# Architecture Spec: CI gate for deterministic replay digests (revised v2)

## Goal

Add a CI gate (`scripts/replay-gate.sh`) that runs a fixed set of default-tier seeded deterministic replays in Release (`swift test -c release --parallel --filter`) and fails non-zero on any failure or digest mismatch. Hook it into `scripts/checks.sh --quick`. Add a checked-in golden digest table plus a regeneration script, and a negative test proving the gate catches regressions.

## Scope

**8 gated tests (default tier only):**

1. `CaveSpawnReplayTests.testLiveReplayRep_1_128x64` — same-seed equality (no absolute digest)
2. `CaveSpawnReplayTests.testLiveReplayRep_42_128x64` — same-seed equality (no absolute digest)
3. `CaveSpawnReplayTests.testLiveReplayRep_64_128x64` — same-seed equality (no absolute digest)
4. `CaveRunTests.testDeterministicReplayQuick_128x64` — same-seed equality + cross-seed divergence (no absolute digest)
5. `CaveRunTests.testDeterministicReplayCrossSeed_256x128` — cross-seed divergence (no absolute digest)
6. `CaveRunTests.testDeterministicReplayWithHealth` — health trajectory + outcome equality (no absolute digest)
7. `WorldTests.testFixtureReplayAndGoldenDigest` — **absolute golden digest**: inline literal `5_410_155_877_379_333_926`
8. `CreatureDefensesTests.testDeterministicReplayGoldenDigest` — **absolute golden digest**: named constant `expectedGolden = 0x2e197167ec5bd37c`

Only tests 7 and 8 pin absolute digests. Tests 1–6 are determinism smoke tests (same-seed must produce identical digests; cross-seed must diverge). The gate verifies **pass/fail** for all 8, and for tests 7 and 8 it also verifies the absolute digest against `GoldenDigests.swift` (cross-check mode).

Out of scope: slow-tier exhaustive matrices, cross-device determinism, benchmarking, `--full`/`--ios` checks changes, `MARKETING_VERSION`, new slow-tier tests, changes to simulation code or digest computation.

## Contracts

### `scripts/replay-gate.sh`
- Usage: `scripts/replay-gate.sh <worktree-path> [--cross-check-only]`
- **Default mode**: Runs `swift test --parallel -c release --scratch-path <worktree>/.build --filter "<test1>|<test2>|...|<test8>"` in the given worktree. Exits 0 if all 8 tests pass. Exits non-zero on any failure.
- **Cross-check-only mode** (`--cross-check-only`): Does **not** run tests. Only parses `Tests/SimulationCoreTests/GoldenDigests.swift`, extracts the two absolute digest entries, cross-checks them against the hardcoded literals in the corresponding test source files using per-test extraction patterns. If a mismatch is found, prints `MISMATCH: <test> expected <hex> got <hex>` and exits 1. If parsing fails (missing entry, unparseable), exits 1 fail-closed.
- Prints per-test elapsed time (default mode only).
- Does not set `NOIRPX_SLOW_TESTS`.

### `Tests/SimulationCoreTests/GoldenDigests.swift`
- A Swift file defining `GoldenDigests` with static expected digest values for the two absolute-digest tests:
  - `WorldTests/testFixtureReplayAndGoldenDigest` → `5_410_155_877_379_333_926`
  - `CreatureDefensesTests/testDeterministicReplayGoldenDigest` → `0x2e197167ec5bd37c`
- The other 6 tests are **not** in this table (they have no absolute digest to pin).
- Header comment documents: "Update goldens after intentional sim-rules changes: `scripts/regenerate-golden-digests.sh`"

### `scripts/regenerate-golden-digests.sh`
- Reads the two absolute digest literals from the test source files using **per-test extraction patterns**:
  - `WorldTests.testFixtureReplayAndGoldenDigest`: regex `XCTAssertEqual\([^,]+,\s*([0-9_]+)\)` (captures the inline UInt64 literal)
  - `CreatureDefensesTests.testDeterministicReplayGoldenDigest`: regex `let expectedGolden:\s*UInt64\s*=\s*0x([0-9a-fA-F]+)` (captures the named constant)
- Rewrites `GoldenDigests.swift` with those values.
- Re-running produces byte-identical output (sorted keys, no timestamps, deterministic formatting).
- Exits non-zero if either pattern yields zero or multiple matches (fail-closed).

### `scripts/checks.sh --quick` hook
- After the existing `swift test` step, add: `run_step "replay-gate" sh scripts/replay-gate.sh "$wt" --cross-check-only`.
- No changes to `--full` or `--ios` modes.

### Negative test (two paths)
1. **Cross-check failure**: Create a scratch copy of `GoldenDigests.swift` with one digest corrupted (e.g. `5_410_155_877_379_333_927`). Run `GOLDEN_DIGEST_OVERRIDE=path/to/corrupted.swift scripts/replay-gate.sh <wt> --cross-check-only` → exits non-zero, `MISMATCH` printed.
2. **Runtime regression failure**: Temporarily modify one test's expected literal (e.g. `sed -i 's/5_410_155_877_379_333_926/5_410_155_877_379_333_927/' Tests/SimulationCoreTests/WorldTests.swift`) and run `scripts/replay-gate.sh <wt>` (default mode) → `swift test` fails, gate exits non-zero. Capture output as evidence, then restore the test file.

## Data Flow

```
scripts/checks.sh --quick <wt>
  ├── swift test --parallel -c release (default suite, includes all 8 tests)
  ├── scripts/replay-gate.sh <wt> --cross-check-only     ← NEW
  │     ├── parse GoldenDigests.swift (2 absolute digests)
  │     ├── extract inline literals from test sources using per-test patterns
  │     └── cross-check: table vs source; any mismatch → exit 1
  ├── simcore-layout
  └── edit-convention
```

Regeneration flow:
```
scripts/regenerate-golden-digests.sh <wt>
  ├── extract absolute digest literals using per-test patterns from WorldTests.swift and CreatureDefensesTests.swift
  └── rewrite Tests/SimulationCoreTests/GoldenDigests.swift (byte-identical on rerun)
```

## File Impact

| File | Change | Reason |
|------|--------|--------|
| `scripts/replay-gate.sh` | New | Gate entry point; default mode runs 8 tests; cross-check-only mode validates table vs source |
| `scripts/regenerate-golden-digests.sh` | New | Regenerates GoldenDigests.swift from test source literals using per-test patterns |
| `Tests/SimulationCoreTests/GoldenDigests.swift` | New | Checked-in absolute digest table (2 entries) |
| `scripts/checks.sh` | Modified | Add `run_step "replay-gate" sh scripts/replay-gate.sh "$wt" --cross-check-only` in `--quick` only |

No simulation code changes, no digest computation changes, no existing test logic changes, no `MARKETING_VERSION` bump.

## Risks & Mitigations

| Risk | Mitigation |
|------|------------|
| Time budget (5s start / 60s total) | `--cross-check-only` adds negligible overhead (parsing only). Reuse `.build` scratch path for default mode. Filter limits to 8 default-tier tests (~seconds total). Measure gate elapsed in delivery. |
| Determinism of the gate itself | Fixed seed list, no wall-clock dependence, Release-only build. |
| False confidence (8 tests only, 2 absolute) | Documented as unverified dimension; gate is representative, not exhaustive. |
| Golden digests legitimately change on sim rules change | `regenerate-golden-digests.sh` documented; a rules PR must run it and update goldens deliberately. |
| Filter matches slow-tier sibling | Use anchored exact filters (`^Class/test$|...`) so no prefix collision possible. |
| Extraction pattern drift | Per-test patterns are explicit; regen script fails closed if patterns yield 0 or >1 matches. |

## Verification Plan

1. `scripts/checks.sh /Users/nora/Noirpx-worktrees/deterministic-replay-ci-gate --quick` (run twice) → `replay-gate` step passes; record `elapsed` for gate step (should be < 2s); total ≤ 60s; no-change rerun starts within 5s.
2. `scripts/replay-gate.sh <wt>` alone (default mode) → exit 0 on current main.
3. Negative test path 1 (cross-check): `sed` one digest in scratch copy of `GoldenDigests.swift`; run `GOLDEN_DIGEST_OVERRIDE=path/to/scratch.swift scripts/replay-gate.sh <wt> --cross-check-only` → exit non-zero, `MISMATCH` printed; capture output as evidence.
4. Negative test path 2 (runtime): temporarily `sed` the inline literal in `WorldTests.swift` (or the constant in `CreatureDefensesTests.swift`), run `scripts/replay-gate.sh <wt>` (default mode) → exit non-zero; capture output; restore test file.
5. `swift test -c release --parallel --filter "<each of 8 tests>"` → all pass.
6. `scripts/regenerate-golden-digests.sh` → diff against committed `GoldenDigests.swift` is empty (byte-identical); rerun → empty diff.
7. Full default suite passes: `swift test --parallel -c release` (no new slow-tier tests added).
8. Gate uses Release + `--parallel` + only default-tier filters — verify script invokes `swift test -c release --parallel --filter` for exactly the 8 named tests, no `NOIRPX_SLOW_TESTS`.
9. Anchored filter selects exactly 8 tests: run gate filter with `--verbose` and assert exactly 8 `Test Case ...` entries, all default-tier.
