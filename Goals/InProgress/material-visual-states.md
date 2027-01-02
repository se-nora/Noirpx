---
id: material-visual-states
title: Heat glow, see-through gases, liquid motion and phase tint
status: inprogress
priority: 6
complexity: 8
runner: claude
epic: graphics
depends: [material-property-catalog, material-thermal-model]
blocked-by: []
areas: [renderer]
---

## Why
A material's state is mostly invisible. Cells draw in one of four fixed shades per material (`MaterialPresentation`), whatever their temperature. Fire, lava and magic liquid give light, and burning pitch and oil change colour, but hot rock or metal looks cold, and burning coal and wood give light in their unburnt colours. Gas cells are opaque, and liquids only switch between shades. Noita's materials are legible because heat glows, gases are translucent, and liquids shimmer.

## Scope
Extend the per-material rows in `MaterialPresentation` with: brightness driven by heat and burning, alpha for gases, surface motion for liquids, freeze and melt tint, and stain overlays on entities. Rendering reads the published snapshot and never mutates the world or changes the digest.

Out of scope: the texture of powders and solids (`material-texture-spike`, then `material-textures`). Showing the background behind fire and steam is `world-background-biome-blend`; whichever lands second reuses the other's blend.

## Acceptance
- Hot and burning materials visibly glow, and lava and fire still do; gases render semi-transparent; water and ice tint by phase; stains are visible on the player and creatures.
- Rendering the same snapshot twice is byte-identical and leaves the digest unchanged.
- A fixed-seed capture gallery shows every material in each phase.
- No creature or material draw crosses the viewport clip.
