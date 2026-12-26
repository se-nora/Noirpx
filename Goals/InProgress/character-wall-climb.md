---
id: character-wall-climb
title: Character wall-cling, climb, and slide
status: inprogress
priority: 40
complexity: 7
track: noita
depends: [character-input-buffer]
blocked-by: []
areas: [character, sim-rules]
runner: claude
group: character-controller
---

## Why

Vertical traversal in tight caves requires wall interaction. Noita's wall-cling/climb/slide enables horizontal movement along walls and controlled descent. This is post-M4 (not required for descent shaft) but needed for biome rosters with ceiling crawlers and horizontal caves.

## Scope

Extend `FixtureCharacter` with clinging/climbing/sliding states:

### New State
- `clinging: Bool` — holding against a climbable wall, zero vertical velocity
- `climbDirection: Int?` — -1 (left wall) or 1 (right wall) when clinging
- `stamina: Int` — new resource (see `character-stamina`); cling/climb costs stamina

### Climbable Materials
Allowlist: `.solid`, `.sand`, `.gold`, `.ice` (NOT `.sanctuaryWall`, `.crystal`, liquids, fire, pitch)
- Checked via new `Material.isClimbable` property

### Transitions
1. **Airborne → Cling**: Airborne, moving horizontally into climbable wall, hold direction toward wall → `clinging = true`, `verticalVelocity = 0`, `climbDirection = direction`
2. **Cling → Climb**: While clinging, `heldJump` + `vertical` input (up/down) → move 1 cell up/down per tick if path clear, cost stamina
3. **Cling → Slide**: While clinging, release horizontal toward wall OR stamina depleted → `clinging = false`, `verticalVelocity = -2` (slow slide, quarter-cells/tick)
4. **Cling → Airborne**: Jump pressed while clinging → jump away from wall (horizontal impulse opposite `climbDirection`), `clinging = false`

### Stamina Costs (preview, actual values in `character-stamina`)
- Cling hold: 1 stamina/tick
- Climb up: 5 stamina/cell
- Climb down: 2 stamina/cell
- Slide: no cost (passive)

### Determinism
- All state transitions in fixed tick; same seed + inputs = bit-identical
- Stamina integrated when `character-stamina` lands; for now, clamp at 0 (no cling if no stamina)

## Acceptance

- Character clings to climbable walls when airborne and holding toward wall
- Climb up/down moves character 1 cell per tick while clinging (stamina-gated)
- Slide engages when releasing wall or stamina depleted (slow fall)
- Jump while clinging launches away from wall
- Sanctuary wall, crystal, liquids, fire, pitch are NOT climbable
- Deterministic replay test passes
- No presentation-layer mutation