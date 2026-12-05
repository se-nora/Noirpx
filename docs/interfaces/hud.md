# HUD

The top-left overlay is a vertically scrollable viewport, constrained to 45%
of the host view width when the view is at least 116 points wide (its fixed
padding is 52 points). Its height fits the view; on iOS it reserves 96 points
at the bottom for movement, jump and pulse. Its presentation-only guide shows
the current beacon/gate objective or terminal restart prompt, followed by
platform-specific movement, jump, pulse and painting reminders. Scroll to reach Restart, New Run,
Stats, Help and the brush palette (Erase + discovered drawable materials, up to 20 buttons). The same keyboard shortcuts
work while controls are offscreen. Help contains controls and fixture
instructions, and Stats opens the diagnostic panel reporting submitted FPS, completed tick, rendered
and allocated chunk counts, and the character's lower-left position. Rendered
counts are from the last submitted camera frame; allocated counts are from the
latest completed snapshot, so they can refer to different ticks. The simulation
continues while the panel is open; controls and the scheduler baseline reset on
opening and closing it. Restart recreates the current seed; New Run adds
`0x9e3779b97f4a7c15` modulo 2^64 to it (initial seed 42). Both create a
fresh run at tick zero, clear controls and pending edits, reset the scheduler
and refresh the renderer. The sequence is local, with no seed entry or save.

### CaveRun Outcome UI

- **Outcome UI (HUD):**
  - `.playing`: "Descend the shaft. Reach the bottom."
  - `.died`: Red bold "You died!"

### Heart Bar (HUD)

A fixed 10-segment health meter (`HealthMeter.segmentCount`) is shown in the HUD
when a `CaveRun` exists, independent of the hit-point pool (100 HP base, 130
with the max-health perk). Filled segments = ceil(health × 10 / maxHealth), so
any nonzero health shows at least one segment and 0 health shows none. Filled
segments (❤️) show current health; empty segments (♡) show missing health. The
stats overlay draws the same meter followed by the exact `health/maxHealth`
text. `HealthMeter.segments(health:maxHealth:)` (also reached through
`HUDControls.healthSegments`) returns `nil` to hide the bar when no run exists
(`health: Int?` is `nil`) or `maxHealth` is missing.

### Energy Meter (HUD)

A 3-segment levitation energy meter is shown below the heart bar when a
`CaveRun` exists. Uses a ceiling fill rule: 1..60 → 1 segment, 61..120 → 2,
121..180 → 3 (maxEnergy = 180). Filled segments (⚡️) are cyan; empty segments
(⚪️) are gray. The meter is hidden entirely when no run exists (`energy: Int?`
is `nil`). `HUDControls.energySegments(energy:maxEnergy:)` computes the
segment state; returns `nil` to hide.

## HUD Integration

- `GameModel` exposes `wandController` publicly for HUD access.
- `HUDControls` renders wand slot bar (4 slots) and mana bar when in spell-crafting modes.
- `[`/`]` keys cycle wand slots (rebound from material cycling in spell crafting modes).
- Crafting grid accessible via HUD overlay in Beacon Run and Cave World.

## Material Discovery & Drawable Contract

- **Drawable materials**: `Material.allCases` minus `.empty` (15 materials). `.empty` maps to the Erase brush only. `.solid` (rock) is drawable and included in cycling.
- **Discovery**: A material becomes discovered when it appears anywhere in the generated world (full scan of all chunks until every drawable material has been found) or when the player paints with it. After all drawable materials are discovered, only the visible viewport (active chunks) is scanned for newly appeared materials. Discovery is tracked in the presentation layer only (`MaterialDiscovery.observe()`), never mutates simulation state, and persists across runs within a session.
- **Selectable palette**: `discovered ∩ drawable`, sorted by `Material.rawValue`. The HUD palette shows Erase first (no keyboard shortcut), then discovered drawable materials.
- **Keyboard shortcuts**: The first 10 drawable materials receive shortcuts `1`–`9`, `0` (keycodes 18,19,20,21,23,22,26,28,25,29). Remaining materials have no shortcut.
- **Wand materials**: `WandMaterials.all == MaterialBrush.drawable` (excludes `.empty`). `cycleWandMaterial` filters by the currently discovered set before cycling.
- **Automatic derivation**: Adding a new case to `Material` automatically makes it drawable (via `MaterialBrush.drawable` and `WandMaterials.all`). Name, color, and behavior mappings remain compile-enforced manual additions in `WandCasting.swift` (`wandName`), `HUDControls.swift` (`materialColor`), `FixturePixels.swift` (color), and simulation reaction code.

## Explored World Map Overlay

- **Toggle**: `M` key (macOS) or on-screen button next to HUD eye button (iOS). Does not affect Tab/HUD, pause, or scheduler baseline.
- **Overlay**: Full-screen, semi-transparent dark backdrop with 256×128 map grid (blockSize 4 for 1,024×512 world). Drawn via `HUDLayout` for headless renderer and SwiftUI `Canvas` for macOS app.
- **Data source**: Presentation-only `WorldMap` struct (like `MaterialDiscovery`), built from immutable `SimulationSnapshot` + `FixtureViewport.visibleCellRange`. Never mutates simulation; snapshot digest unchanged.
- **Reveal**: Monotonic per-tick. Each tick, cells inside the current camera viewport are revealed. Keyed to `snapshot.tick` for deterministic replay; repeated same tick is idempotent.
- **POIs on explored cells only**:
  - Gold → yellow marker
  - Magic liquid → cyan marker
  - Sanctuary wall → yellow marker (in sanctuary band)
  - Biome band boundaries → horizontal gray lines at band transitions
  - Spawn pad → orange marker
  - Player position → green marker ("you are here")
- **Reset**: `WorldMap` state cleared on Restart, New Run, and level advance (new seed or tick reset). Not persisted across app sessions.
- **Legend**: Top-left inside map border shows Gold, Magic Liquid, Sanctuary, Biome, Spawn, Goal.

### Sanctuary Shop UI

When `DisplayListState.inSanctuary == true`, `HUDLayout.gameUI()` renders the sanctuary shop instead of the normal HUD:

- **Header**: "SANCTUARY" in gold, "Gold N" counter.
- **Spell offers** (3–5): Each line shows "[N] SpellName — Xg" with a hit region.
  - Hit region tag: `DisplayActionTag.buySanctuarySpell(index)` where index is 0-based.
- **Wand offer**: One line showing "[W] Wand: CAP:N CD:N RC:N MANA:N/N/tick SPREAD:Ndeg — Xg" with a hit region.
  - Hit region tag: `DisplayActionTag.buySanctuaryWand`.
- **Continue button**: Prominent green button at bottom.
  - Hit region tag: `DisplayActionTag.exitSanctuary`.
- Panel background is darker (rgba(0,0,0,200)) with gold header.

#### DisplayActionTag Extensions

```swift
case buySanctuarySpell(Int)   // "buySanctuarySpell:0"
case buySanctuaryWand         // "buySanctuaryWand"
case exitSanctuary            // "exitSanctuary"
```

These tags are handled by `GameModel`:
- `buySanctuarySpell(_:)` → validates gold, deducts, grants spell to wand, removes offer.
- `buySanctuaryWand()` → validates gold, deducts, replaces active wand.
- `exitSanctuary(purchase:)` → consumes purchase, generates next level, clears sanctuary state.
