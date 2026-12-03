---
id: run-save-resume
title: Full run save and resume (session meta + save slots UI)
status: planning
priority: 1
track: noita
depends: []
blocked-by: []
areas: [persistence, app-host]
---

## Why

Current `SaveCodec.v2` only saves the simulation grid state. It explicitly does NOT persist: creatures, wands, flask, health, gold, perks, level, outcome, sanctuary state. This means runs cannot be truly saved and resumed — quitting loses everything. A roguelite with permadeath needs the ability to pause a run and resume later, and multiple save slots for experimentation.

## Scope

**Phase 1 — Session meta persistence:**
- Extend `CaveRun.encodedCaveRun()` / `SaveCodec.encodeCaveRun()` to include all run state:
  - Character: position, health, maxHealth, levitationEnergy, velocity, perks (activePerks + perkExtraLevitationMultiplier)
  - Inventory: flask (capacity + contents), active wand index, wand spells (loadout + stats)
  - Progression: level, runGold, runKills, playTimeTicks, causeOfDeath, outcome, damageCause
  - World: sanctuaryState, sessionBestLevel, sessionBestDepth
- Bump `v2FormatVersion` to 4; maintain backward compatibility (decode v3 saves with defaults for new fields)
- Update `CaveRun.decodedCaveRun()` / `SaveCodec.decodeCaveRun()` to reconstruct full run

**Phase 2 — Save slots UI:**
- Add save/load slots (3-5) to HostView / GameModel
- Persist to app sandbox (`FileManager.default.urls(for: .documentDirectory)`)
- Add "Save & Quit" to pause menu (later goal), "Load Run" to main menu (later goal)
- Show slot metadata: level, biome, depth, gold, time, date

## Acceptance (first cut)

- [ ] `CaveRun.encodedCaveRun()` round-trips all run state (creatures, wands, flask, health, gold, perks, level, outcome, sanctuary)
- [ ] `SaveCodec.v2FormatVersion == 4` with decode fallback for v3
- [ ] 3 save slots UI in HostView; save/load persists to disk
- [ ] Loaded run resumes deterministically (same tick, same state, same RNG stream)
- [ ] `swift test --parallel -c release` passes including new SaveCodecTests
- [ ] Xcode macOS Debug build succeeds