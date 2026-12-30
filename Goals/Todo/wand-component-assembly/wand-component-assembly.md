---
id: wand-component-assembly
title: Wand building from looted core/grip/emitter parts
status: todo
priority: 38
complexity: 2
epic: spells-and-wands
depends: [wand-part-types-and-stats, wand-part-loot-drops, wand-sanctuary-assemble-ui, wand-part-save-codec, wand-part-replay-tests]
blocked-by: []
areas: [spell-system, entities, ui, persistence-core]
group: wand-component-assembly
runner: claude
---

## Why

Spellcraft depth today is "find a random wand"; Noita-like wand building (stats from assembled parts) is the core build-craft loop. random-starting-wand and carried-wand loot exist, but assembling a wand from looted core/grip/emitter parts does not.

## Scope

Parent umbrella goal for wand component assembly. Sub-goals deliver:

- **wand-part-types-and-stats**: WandPart types (core, grip, emitter) with stat contributions; deterministic composition function in SimulationCore.
- **wand-part-loot-drops**: Creatures drop wand parts via loot tables (ties into creature-corpse-loot-carry); deterministic per seed.
- **wand-sanctuary-assemble-ui**: Sanctuary assemble/swap parts UI action in DisplayListState, gated to inSanctuary.
- **wand-part-save-codec**: Save codec round-trips a wand with parts — same parts + seed → identical digest on reload.
- **wand-part-replay-tests**: Deterministic replay tests proving part assembly changes cast behavior and save/load preserves identity.

Out of scope: in-run wand editing (gated to sanctuary already), procedural part textures, part-based visual customization.

## Acceptance

All sub-goals merged and passing their acceptance criteria:

- Save codec round-trips a wand with parts — same parts + seed → identical digest on reload.
- Assembling parts changes cast behavior measurably in a replay test (e.g., capacity or recharge differs between two assemblies).
- Sanctuary assemble UI action exists in DisplayListState and is gated to inSanctuary.

## Non-Goals

- Procedural part textures
- In-run wand editing outside sanctuary
- Part-based visual customization