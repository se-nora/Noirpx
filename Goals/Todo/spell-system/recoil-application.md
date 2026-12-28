---
id: recoil-application
runner: claude
title: Recoil application
status: todo
priority: 30
complexity: 3
track: noita
depends: [wand-casting-core, character-controller, player-knockback]
blocked-by: []
areas: [character, sim-rules, spells]
group: spell-system
---

## Why

`ProjectileBlueprint.recoil` exists but is never applied to the character. PLAN.md names recoil a M4 priority: casting a spell should impulse the character backward so heavy weapons feel physical. Without this, recoil data is dead weight and spell casting lacks impact.

## Scope

On each cast event from wand-casting-core, apply `ProjectileBlueprint.recoil` as an impulse to the character:
- Read the cast's blueprint recoil value.
- Apply an impulse to character velocity/direction through the character-controller interface (opposite the aim direction), reusing the impulse entry point and saved horizontal velocity of `player-knockback`.
- Keep it deterministic and fixed-tick; no wall-clock or frame dependence.
- No presentation-layer mutation of simulation state.

Out of scope: recoil tuning/feel (data-driven later), screen shake, audio, knockback on creatures (follow-up).

## Acceptance

- [ ] Casting a spell applies `ProjectileBlueprint.recoil` as a character impulse.
- [ ] Impulse direction opposes the aim direction; magnitude scales with recoil.
- [ ] Same seed + inputs = bit-identical recoil (deterministic).
- [ ] Recoil applied through simulation, not the presentation layer.
- [ ] `swift test --parallel -c release` passes on integration.