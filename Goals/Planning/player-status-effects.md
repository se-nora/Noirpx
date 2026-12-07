---
id: player-status-effects
title: Player status effects (burning, poisoned, wet, frozen, levitating, polymorphed)
status: planning
priority: 19
track: noita
depends: [player-status-effect-slots, player-status-hazard-mapping, health-damage-system, levitation-flasks]
areas: [sim-rules, character, ui, rendering]
---

## Why

PLAN.md pillar 5 (Survival kit) lists "Health and status effects" as missing. `player-health` (p16) added HP, `levitation` (p17) added basic levitation, `player-status-effect-slots` (p35, conflict) and `player-status-hazard-mapping` (p34, waiting) define the slot system and hazard→status mapping, but the actual status effects with gameplay mechanics, visual feedback, HUD icons, and interactions (burning spreads, wet extinguishes fire, frozen shatters, levitation enables flight) are not implemented. Status effects are the core survival layer.

## Scope

- **StatusEffect enum** (extends `PlayerStatusEffectSlots`):
  - `Burning(intensity: Int, ticksRemaining: Int)` — damage/tick, ignites flammable materials on contact, spreads to adjacent oil/pitch
  - `Poisoned(damagePerTick: Int, ticksRemaining: Int)` — bypasses armor, green HUD tint
  - `Wet(intensity: Int, ticksRemaining: Int)` — extinguishes Burning, conducts electricity, freezes to Frozen in cold
  - `Frozen(ticksRemaining: Int)` — movement disabled, shatters on physical hit (massive damage), thaws to Wet
  - `Levitating(ticksRemaining: Int?)` — gravity 20%, jump = ascend, horizontal drift (from `levitation-flasks`)
  - `Polymorphed(form: PolymorphForm, ticksRemaining: Int)` — sheep (no attack, slow), enemy (creatures ignore), etc.
  - `Stunned(ticksRemaining: Int)` — no input, falls if airborne
  - `Blessed(ticksRemaining: Int)` — damage -50%, luck +1 (perk)
  - `Cursed(ticksRemaining: Int)` — damage +50%, no gold drops
- **Status mechanics** (in `CaveRun.advance` per tick):
  - Tick down durations; remove at 0
  - `Burning`: `health-damage-system.applyDamage(.player, intensity, .Fire, .Status, position)`; spread to adjacent oil/pitch (RNG)
  - `Wet`: removes `Burning` instantly; `Electric` damage ×2; in cold biome (temp < 0) → `Frozen`
  - `Frozen`: input ignored; physical hit → `health-damage-system.applyDamage(.player, 50, .Physical, .Status, position)` + remove Frozen → `Wet`
  - `Levitating`: `CharacterPhysics.gravityFactor = 0.2`; jump applies upward velocity
  - `Polymorphed`: sprite swap, ability restrictions, creature AI ignores/flees
  - Interactions: `Wet` + `Electric` → `Stunned`; `Burning` + `Wet` → `Wet` wins; `Frozen` + `Fire` → `Wet`
- **Hazard → Status mapping** (from `player-status-hazard-mapping`):
  - Lava/fire contact → `Burning(intensity: 3, ticks: 120)`
  - Acid contact → `Poisoned(damage: 2, ticks: 180)` + `Corroded` (armor -1)
  - Poison gas → `Poisoned(damage: 1, ticks: 300)`
  - Electric shock → `Stunned(ticks: 60)` + `Wet` check
  - Freezing vapor → `Frozen(ticks: 120)`
  - Magic liquid → `Polymorphed(randomForm, ticks: 300)`
- **Visual & HUD**:
  - `PlayerStatusVisualFlags` (p32) — sprite tint, particle trail, screen edge vignette
  - HUD: status icon row (top-left), each with timer bar, color-coded
  - `Burning` → red vignette, ember particles; `Frozen` → blue tint, ice crystals
  - `Levitating` → glow trail, float animation
- **Integration**:
  - `health-damage-system` applies status on damage
  - `flasks` (p42): drink water → `Wet`; drink fire immunity → removes `Burning` + immunity
  - `perks` (p55): fire immunity, poison immunity, electric immunity
  - `audio-creature` / `audio-material-contact` — status sound cues
  - `save-load-runs` (p28) — statuses serialized

## Acceptance

- Player jumps in lava → Burning 3/120, HP drops 3/tick, oil on player ignites
- Player drinks water → Wet 5/180, Burning removed, electric shock stuns longer
- Player in cold biome while Wet → Frozen 120, movement locked, hit by rock → 50 damage + Wet
- Levitation perk → infinite Levitation, hold jump → float up, release → slow fall
- Magic liquid splash → Polymorphed (sheep, 300 ticks), creatures ignore, no wand casting
- All statuses show HUD icons with countdown bars, sprite effects visible
- Deterministic: same hazard exposure → identical status timeline, damage, visual state
- Sandbox scenario `PlayerStatusEffects` — all 9 statuses demonstrated in 2500 ticks