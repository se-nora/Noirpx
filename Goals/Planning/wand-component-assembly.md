---
id: wand-component-assembly
title: Wand building from looted core/grip/emitter parts
status: planning
priority: 38
track: noita
depends: [creature-corpse-loot-carry, sanctuary, wand-casting-core]
blocked-by: []
areas: [spell-system, entities, ui, persistence-core]
---

## Why

Spellcraft depth today is "find a random wand"; Noita-like wand building (stats from assembled parts) is the core build-craft loop. random-starting-wand and carried-wand loot exist, but assembling a wand from looted core/grip/emitter parts does not.

## Scope

Core: WandPart entities/types (core, grip, emitter) with stat contributions; loot drops from creatures (ties into creature-corpse-loot-carry); sanctuary UI to assemble/swap parts onto a carried wand, recomputing stats deterministically from seed + parts. Out of scope: in-run wand editing (gated to sanctuary already), procedural part textures.

## Acceptance

- Save codec round-trips a wand with parts (save-v4 test vector extended or new fixture) — same parts + seed → identical digest on reload.
- Assembling parts changes cast behavior measurably in a replay test (e.g., capacity or recharge differs between two assemblies).
- Sanctuary assemble UI action exists in DisplayListState and is gated to inSanctuary.

## Evidence Required

SimulationCore tests + GamePresentation HUD test; deterministic replay digest equality.