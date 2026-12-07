---
id: levitation-flasks
title: Levitation and flask mechanics for survival kit
status: planning
priority: 30
track: gameplay
depends: [health-damage-system, player-status-effect-slots]
areas: [sim-rules, character, spell-system, ui]
---

## Why
Survival kit pillar (health, burning/status, levitation, flasks) is empty beyond move/jump. Levitation enables vertical exploration and combat positioning. Flasks (carry liquid, drink, throw) are iconic Noita mechanics: drink for healing/buffs, throw to create puddles, pour on self. This goal adds both as core survival tools.

## Scope
- **Levitation**: new player status effect `Levitating` (from perk, potion, spell modifier)
  - While levitating: gravity reduced to 20%, jump becomes hover/ascend, horizontal control slightly reduced
  - Visual: particle trail, slight glow, HUD icon
  - Duration: timed (perk = infinite while equipped; potion = 30 s; spell = 10 s)
  - Input: hold jump to ascend, release to descend slowly
- **Flasks**: new `FlaskEntity` (carried item, not spell)
  - Flask holds one liquid material (water, blood, oil, acid, magic liquid, etc.) — 1000 "units"
  - Actions: drink (consume 100 units, apply material effect), throw (projectile entity, shatters on impact → liquid puddle), pour on self (apply to player cells)
  - Flask refill: submerge in liquid pool + interact key
  - Max 2 flasks carried (UI shows in HUD next to wand)
  - Flask serialization in save
- **Integration**: health-damage-system for drinking effects (healing, fire immunity, etc.); player-status-effect-slots for levitation; projectile-entities for thrown flask

## Acceptance
- Pick up levitation perk → hold jump → player floats upward, horizontal drift, release → slow fall
- Find water flask → drink → health restores (when health system exists)
- Throw oil flask at feet → oil puddle forms → ignite with fire spell → player burns (status effect)
- Pour magic liquid on self → transmutation effect (when material-reactions exists)
- Flask refill: stand in water, press interact → flask fills with water
- HUD shows flask contents (material icon + fill %) and levitation status
- Save/load preserves flask contents and levitation timer
- Deterministic: flask throw trajectory identical on replay