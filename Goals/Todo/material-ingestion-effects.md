---
id: material-ingestion-effects
title: Drinking and eating apply timed effects
status: todo
priority: 54
complexity: 7
track: noita
depends: [flasks, material-stains-and-coatings, material-liquid-roster]
blocked-by: []
areas: [player]
runner: claude
---

## Why
Flasks only collect and pour. In Noita the main reason to carry a liquid is to drink it for a timed effect, which turns the material roster into build choices. Noirpx has no ingestion path at all.

## Scope
Add a drink action from the flask plus eating of solid food materials. Add a per-material effect table with duration, stack rule, and downside, using original effect names (for example ember blood, ironhide, longstep, drift, venom, and stone skin). Respect the existing fire and explosion immunity perks, show timers on the HUD, and cap simultaneous effects.

## Acceptance
- Every ingestible applies its declared deterministic effect for its duration; stacking follows the declared rule. - A poison effect can reduce health to death; water cleanses or has no effect; a beneficial effect measurably changes movement or damage. - The HUD shows active effects and remaining ticks. - Replay passes; screenshots show at least two effects in play.
