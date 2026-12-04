---
id: inconsistent-state-tolerance
title: Inconsistent-state tolerance (no global invariant checks)
status: todo
priority: 15
complexity: 4
track: perf
depends: [priority-banded-simulation]
blocked-by: []
areas: [sim-engine]
---

## Why

PO direction: *"World can be inconsistent."* Noita does not maintain a globally consistent simulation; distant regions are frozen and only update when the player arrives. This goal removes any global consistency assertions that would fail when chunks are simulated at different rates or are frozen.

## Scope

- Audit `Simulation.advance` and related code for global invariant checks (e.g., full-world mass conservation, full-world heat balance, chunk connectivity assertions).
- Remove or gate such checks behind a debug-only flag that is disabled in Release.
- Tests verify that no assertion fires when chunks are frozen, when high/low bands are out of sync, or when a frozen chunk is reactivated.
- Document in `docs/interfaces/core-grid-commands.md` that deterministic mode guarantees critical-path consistency only; global consistency is not promised.

Out of scope: priority gating (see `priority-banded-simulation`), parallel bands (see `parallel-priority-bands`), chunk loading (see `on-demand-chunk-loading`).

## Acceptance

- [ ] No global invariant assertions in Release build; debug-only flag guards any remaining checks.
- [ ] Tests pass with frozen chunks, out-of-sync bands, and reactivation scenarios.
- [ ] Deterministic replay of critical path still matches full-sim baseline.
- [ ] `goalq.py validate` passes.
- [ ] MARKETING_VERSION patch bump (test/docs change).

## Result

Written at delivery: merge summary and unverified dimensions.