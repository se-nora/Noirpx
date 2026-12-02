---
id: fix-grain-pile-behavior
title: Fix grain/powder pile behavior to match Noita (avalanche/spread, not single-cell drip)
status: inprogress
priority: 9
track: noita
depends: []
blocked-by: []
areas: [sim-rules]
---

## Why

When a large amount of sand/gunpowder is placed in a corner, it currently "slowly drips in one cell straight downward" instead of spreading out and forming a natural pile with angle of repose like Noita.

In Noita:
- Powders (sand, gunpowder, coal, etc.) fall straight down if possible
- If blocked below, they slide diagonally down-left or down-right (randomly) — this creates the ~45° cone/pile slope
- When a large pile is disturbed (or poured into a corner), the whole mass avalanches outward; the pile spreads, flattens, and levels — it does NOT form a vertical column that drips one cell at a time
- Diagonal sliding does NOT require the side cell at the same Y to be empty; only the diagonal target cell must be empty and reachable

Current Noirpx behavior suspects:
- `SandBehavior.offsets(direction:)` returns `[(0, -1), (direction, -1), (-direction, -1)]` — correct order, but `MovingBehavior.destinations` imposes a side-empty check for diagonal moves: `if dx != 0 && dy != 0 { side = CellPosition(x: source.x + dx, y: source.y); guard canVisit(side), material(side) == .empty else { return nil } }`. This prevents sand from sliding diagonally when the side is occupied (e.g., on the slope of a pile), forcing it to wait for a straight-down gap → single-file drip
- Direction is randomized per-cell per-tick (`nextRandom() & 1`), which is fine, but the side-empty rule defeats the diagonal sliding that forms piles
- `secondaryDestinations` for sand returns `[]` — Noita powders may have a secondary sideways spread when landed (left/right at same Y) to accelerate pile leveling; Noirpx does not
- Processing order is bottom-up (correct), but the side-empty rule breaks angle-of-repose formation

## Scope

- `Sources/SimulationCore/Materials/MovingBehavior.swift` — relax or remove the side-empty check for diagonal moves for powder materials (sand, gunpowder, gold); keep it for liquids if needed for their flow logic
- `Sources/SimulationCore/Materials/SandBehavior.swift` — ensure offsets and resolve match Noita: down → diagonal-down (both sides) → (optional) sideways at same Y when landed
- `Sources/SimulationCore/Materials/GunpowderBehavior.swift` — same fixes; gunpowder should also form piles, not drip
- `Sources/SimulationCore/Materials/GoldBehavior.swift` — same pattern
- `Sources/SimulationCore/Materials/LiquidMovementBehavior.swift` — keep side-empty for liquids if that's correct for their flow; verify
- Add a deterministic headless test: seed a corner with a tall column of sand (e.g., 100 cells in a 2×2 corner), run N ticks, verify the pile spreads to a width > 2 cells (angle of repose) and does not remain a 1-cell-wide vertical drip
- Do NOT change simulation core iteration order or random state handling; only material behavior rules

## Acceptance

- [ ] Large sand/gunpowder pile in a corner spreads into a cone/pile (width grows over time), not a single-cell vertical drip
- [ ] Angle of repose visible: pile slopes at ~45° (diagonal slides dominant)
- [ ] Fixed-seed headless test passes: corner pile test asserts final spread width ≥ 4 cells after sufficient ticks
- [ ] Existing material behavior tests still pass
- [ ] No regression in liquid flow (water, blood, etc.) — liquids still flow correctly
- [ ] `goalq.py validate` exits 0

## Reference

Noita powder behavior (from 80.lv article & community analysis):
- Bottom-up world update
- Move priority: down → down-left → down-right (random order for diagonals)
- Diagonal does NOT require side-empty; only diagonal target must be empty
- When diagonals blocked, powder stays (forms slope); if landed on flat surface, some implementations add sideways spread for powders to accelerate leveling
- Result: poured sand forms conical piles; large piles avalanche naturally

## Result

**Merge summary**: Relaxed the diagonal side-empty check in `MovingBehavior` for powder materials (sand, gunpowder, gold) only, so powders slide diagonally when blocked below without requiring the side cell (same Y) to be empty — matching Noita angle-of-repose pile behavior. Gold gained a `offsets(direction:)` override `[(0,-1),(direction,-1),(-direction,-1)]` so it falls at all. Liquids keep the side-empty check unchanged via `isPowder == false`.

**Unverified dimensions**: Replay divergence for old seeds with powder diagonals (acceptable; rules version not bumped). Visual pile formation not verified on device — headless test tier only.