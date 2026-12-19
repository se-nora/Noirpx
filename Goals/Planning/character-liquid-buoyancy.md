---
id: character-liquid-buoyancy
title: Character floats and slows down in liquid
status: planning
priority: 40
complexity: 6
track: noita
depends: [character-liquid-coupling]
blocked-by: []
areas: [character]
runner: claude
---

## Why

After `character-liquid-coupling` a current pushes an airborne character, but the character still falls and hops through water as it does in air, so the push does not read as swimming. PLAN.md pillar 2 (the player character and its tools) wants liquids to change how the character moves.

## Scope

- While the body centre is in liquid, reduce gravity and the fall speed cap, and optionally let a held jump swim upward; choose the numbers from the existing jump and gravity constants and state them in the interface doc (`docs/interfaces/character.md`).
- Keep fixed-tick determinism and the airborne-only push rule; decide how buoyancy interacts with the push and the fall-distance damage.
- Out of scope: drowning or breath, creatures, rigid bodies (`rigid-body-buoyancy`), per-liquid density.
- Add a position-level test of the 1 cell per tick push cap at the field maximum (2048 Q8), left over from `character-liquid-coupling`.

## Acceptance

- Tests show a falling character in water reaches a lower terminal fall speed than in air, and does not take fall damage from the same height.
- Replay goldens that move are re-recorded with the reason; `SaveCodec.rulesVersion` is bumped if the rule changes saved behavior.
- A time-boxed showcase scenario shows the character sinking slowly and swimming up.

## Result
