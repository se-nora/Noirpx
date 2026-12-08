---
id: character-stamina
title: Character stamina resource
status: todo
priority: 40
complexity: 5
track: noita
depends: [character-wall-climb]
blocked-by: []
areas: [character, sim-rules]
runner: claude
group: character-controller
---

## Why

Physical exertion (sprint, climb, kick) should cost a separate resource from levitation energy (magic/air mobility). Stamina enables sprint, climb, and kick costs without conflating with levitation.

## Scope

Add `stamina` resource to `FixtureCharacter`:

### Properties
- `maxStamina: Int = 100`
- `stamina: Int` (0...maxStamina), initialized to max
- `staminaRegenPerTick: Int = 2` (while grounded)
- `staminaDrainPerTick: Int = 2` (while sprinting: `horizontal != 0 && heldRun`)

### Costs
- Sprint (held run + horizontal): 2 stamina/tick
- Climb up: 5 stamina/cell
- Climb down: 2 stamina/cell
- Kick: 10 stamina
- Cling hold: 1 stamina/tick

### Recharge
- +2 stamina/tick while grounded and stamina < max
- No recharge while airborne or clinging

### Integration
- `FixtureCharacter.advance` receives `heldRun: Bool` input
- Sprint only while grounded; increases horizontal acceleration/deceleration (future: speed multiplier)
- Stamina clamp at 0 disables sprint/cling/climb/kick until recharge
- Separate from `levitationEnergy` — no cross-interaction

### Determinism
- Stamina is part of character state; same seed + inputs = bit-identical
- Saved in `CaveRun` session (not in simulation snapshot/digest)

## Acceptance

- Stamina drains on sprint/climb/kick/cling per defined costs
- Stamina recharges 2/tick while grounded
- Stamina at 0 disables sprint, cling, climb, kick
- Separate from levitation energy (no cross-drain)
- Deterministic replay test passes
- Saved/restored with character state