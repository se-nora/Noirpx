---
id: material-damage-table
title: Declare material contact damage in the material catalog
status: todo
priority: 46
complexity: 6
runner: claude
track: noita
depends: [material-property-catalog]
blocked-by: []
areas: [sim-rules, entities]
refinement-costs: 0.39
refinement-costs-general-purpose: 0.36
refinement-costs-manager: 0.03
---

## Why
PLAN.md pillar 1 (a living material world that data extends). Which materials hurt creatures, the chime warden, a beacon run and a cave run, and by how much, is written as separate per-material `switch` statements in four consumers. A new hazardous material needs an edit in every one of them, and the four tables can drift apart (the warden shield cost and the creature damage both say lava and acid are heavy, but nothing ties them together).

## Scope
Add a contact-damage declaration to `MaterialProperties` (`Sources/SimulationCore/Materials/MaterialProperties.swift`, rows in `MaterialCatalog.swift`) and make these readers take their values from it:
- `Creature.MaterialDamage.damage(for:)` and the body scan switch (`Sources/SimulationCore/Session/Creature.swift`, around lines 372-380 and 866-876): amount, damage type and status source for fire, lava, acid.
- `ChimeWarden.Hazard` (`Sources/SimulationCore/Entities/ChimeWarden.swift`, lines 15-37 and the scan at 125-150): shield cost, ignites flag, and which materials count as a hazard, including burning oil, pitch and blood.
- `BeaconRun.touchesFire` (`Sources/SimulationCore/Session/BeaconRun.swift`, line 154): which materials count as dangerous, with the body-only versus edge-contact distinction kept as a per-material flag.
- `CaveRun.hazardCellCounts` and the per-cell player rates (`CaveRun.lavaThousandthsPerCell`, `acidThousandthsPerCell`, `fireThousandthsPerTick`, `Sources/SimulationCore/Session/CaveRun.swift`, lines 63-76 and 1127-1150).

The declaration carries values and flags only. Each consumer keeps its own geometry (which cells it scans, the burning-state lookups, the 2-cell minimum, cooldowns). Values are not tuned.

Non-goals: new hazards, changing any damage amount, the status effect rules in `StatusSlots`, `MaterialContact.classify` (audio contact, no follow-up goal), the player damage typing goals (`player-typed-damage`, `health-damage-system`).

## Acceptance
- Each damage value, damage flag and hazard membership per material is declared once, in the catalog; `grep -n "case .lava" Sources/SimulationCore/Session/Creature.swift Sources/SimulationCore/Entities/ChimeWarden.swift Sources/SimulationCore/Session/BeaconRun.swift Sources/SimulationCore/Session/CaveRun.swift` finds no damage switch.
- A test enumerates every `Material` case and, for each of the four consumers, asserts the value read through the catalog equals a table of pre-change values recorded from the current sources (every case, not only fire, lava, acid).
- Existing tests, digests (`SimBenchmark --digest`) and scenario fingerprints pass unmodified.
- A new hazardous material is one enum case, one catalog row; a test using a probe row shows all four consumers react to it without another edit.
