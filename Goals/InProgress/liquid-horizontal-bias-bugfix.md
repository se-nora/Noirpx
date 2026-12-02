---
id: liquid-horizontal-bias-bugfix
title: Fix liquid horizontal bias — water/liquids should spread left/right equally
status: inprogress
priority: 5
track: sim-engine
depends: []
blocked-by: []
areas: [sim-engine]
---

## Why

Liquids (water, oil, blood, slime, acid, magic liquid) show a visible left/right flow bias. Root cause: `LiquidMovementBehavior.offsets()` orders horizontal same-level moves as `[(direction, 0), (-direction, 0)]`, where `direction` is randomly ±1 per cell per tick. This means each cell *individually* prefers one horizontal direction, but the net effect is asymmetric spread — water "sticks" to one side of a pool instead of leveling evenly.

**Noita reference:** Liquids try down → down-left/down-right (random order) → left/right (random order). No persistent directional bias.

**Also affected:** `BloodBehavior.swift:39` has `direction == 1` check that only triggers for rightward direction, creating asymmetric behavior.

## Scope

**Files to modify:**
- `Sources/SimulationCore/Materials/LiquidMovementBehavior.swift` — change horizontal offsets to random order each call
- `Sources/SimulationCore/Materials/BloodBehavior.swift` — remove `direction == 1` check or make it symmetric
- `Sources/SimulationCore/Materials/AcidBehavior.swift` — check for similar bias (line 18: `direction == 1`)
- `Sources/SimulationCore/Materials/MagicLiquidBehavior.swift` — uses `direction` for randomness (line 27), verify symmetry

**Algorithm:**
For liquids, horizontal same-Y moves should be tried in random order:
```swift
override func offsets(direction: Int) -> [(Int, Int)] {
    let horizontal = Bool.random() ? [(1, 0), (-1, 0)] : [(-1, 0), (1, 0)]
    return [(0, -1), (direction, -1), (-direction, -1)] + horizontal
}
```
But `direction` for diagonals can stay random ±1 (that's fine — down-left vs down-right should be random).

**Better approach:** Override `destinations()` in `LiquidMovementBehavior` to shuffle horizontal candidates, or add a `randomHorizontalOrder` property.

## Acceptance

- **Visual:** Water poured into a U-shaped container levels evenly left/right, no persistent tilt
- **Test:** 100×1 water line on flat solid floor → after 100 ticks, spreads symmetrically (variance < 10% between left/right extent)
- **No regression:** Liquids still flow down first, diagonals work, displacement works
- **Blood/Acid/MagicLiquid:** No directional artifacts (blood doesn't only "spurt" right, acid doesn't only dissolve right)

## Verification

Manual:
1. Launch game, dig a U-shaped pit, pour water → observe level surface
2. Spawn blood creature, hit it → blood splatter should be symmetric
3. Pour acid on dissolvable material → dissolution should not favor right side

Automated:
- Add test: `testWaterLevelsEvenly` in `MaterialMovementTests` — flat floor, water source at center, verify left/right spread difference < threshold after N ticks
- Keep existing liquid tests passing
