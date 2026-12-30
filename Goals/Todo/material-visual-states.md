---
id: material-visual-states
title: Heat glow, emissive light, transparency, and texture
status: todo
priority: 58
complexity: 8
runner: claude
epic: graphics
depends: [material-property-catalog, material-thermal-model]
blocked-by: []
areas: [renderer]
---

## Why
Every material renders as one flat palette color. New liquids, gases, and rock tiers would be unreadable, and heat, burning, and phase are invisible. Noita's materials are legible because lava and fire glow, gases are translucent, liquids shimmer, and solids have texture.

## Scope
Add a per-material render profile: base palette, emissive brightness driven by heat and burning, alpha for gases, surface motion for liquids, deterministic texture noise for powders and solids, freeze and melt tint, and stain overlays on entities. Rendering reads the published snapshot and never mutates the world or changes the digest.

## Acceptance
- Lava and fire glow; gases render semi-transparent; water and ice tint by phase; powder and rock show distinct texture; stains are visible on the player and creatures. - Rendering the same snapshot twice is byte-identical and leaves the digest unchanged. - A fixed-seed capture gallery shows every material in each phase. - No creature or material draw crosses the viewport clip.
