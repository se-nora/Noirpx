---
id: light-translucent-filtering
title: Light filtering, refraction, and falloff through translucent materials
status: planning
priority: 30
complexity: 6
track: noita
depends: [surface-light-penetration-soft-shadows, material-property-catalog]
blocked-by: []
areas: [rendering, sim-engine, materials]
runner: claude
---

## Why

Currently light penetrates materials (surface-light-penetration-soft-shadows) but does not filter by material color. Water should tint light blue, glass should preserve color, lava should tint orange/red. Additionally, light should refract and reflect at material boundaries, and falloff inside translucent materials should vary per material (water: gradual, glass: minimal, fog: extreme).

## Scope

### Color filtering (Beer-Lambert law, per-material)

- Each translucent material defines a **transmission color** (RGB, 0–1) representing how much of each channel survives per unit depth
- Light accumulates filtering as it travels: `color *= pow(transmission_color, distance * density)`
- Water: transmission ~(0.85, 0.95, 1.0) — slight blue bias per pixel, needs ~10–20 pixels to visibly shift white→blue
- Lava: transmission ~(1.0, 0.3, 0.1) — strong red/orange shift
- Glass: transmission ~(0.99, 0.99, 0.99) — nearly neutral
- Fog/gas: transmission ~(0.7, 0.7, 0.8) — whitish-blue haze

**Conversion ratio rule**: A single pixel of water must not turn white light blue. The per-pixel transmission should be close to 1.0 (e.g., 0.98–0.995 per channel) so color shift is visible only over meaningful distances (5–30 pixels depending on material).

### Refraction (Snell's law, discrete grid)

- At each material boundary (air↔water, water↔glass, etc.), light direction bends: `n1 * sin(theta1) = n2 * sin(theta2)`
- Materials define **refractive index** (IOR): air=1.0, water=1.33, glass=1.5, diamond=2.4
- On 2D grid: track light rays as angle + position; at boundary, compute new angle
- Simplification: 8-direction or 16-direction rays; snap refracted angle to nearest direction
- Only applies to directional light sources (sun, flashlights), not ambient/point lights

### Reflection (Fresnel, optional)

- At boundary, portion of light reflects: `R = ((n1-n2)/(n1+n2))^2` for normal incidence; increases at grazing angles
- Reflected ray continues with `color *= reflection_color * fresnel_factor`
- Reflection color defaults to material's specular tint (water: slight blue, glass: neutral, metal: material color)

### Falloff inside materials (generalize existing)

- `surface-light-penetration-soft-shadows` defines falloff for light entering materials
- **Generalize**: falloff function = `base_falloff(distance) * material_opacity_factor * material_scatter_factor`
- Per-material modifiers:
  - `opacity_factor`: water=0.8, glass=0.05, fog=2.0, lava=0.3
  - `scatter_factor`: water=1.1 (slight diffusion), glass=1.0, fog=3.0 (heavy diffusion)
- Reuse the existing falloff curve; multiply by these factors per material

### Data additions to material catalog

Extend `material-property-catalog` entries for translucent materials:
```json
{
  "id": "water",
  "translucent": true,
  "transmission_color": [0.95, 0.98, 1.00],
  "ior": 1.33,
  "opacity_factor": 0.8,
  "scatter_factor": 1.1,
  "reflection_tint": [0.3, 0.5, 1.0]
}
```

## Acceptance

- White light passing through 1 water pixel: color change < 2% (imperceptible)
- White light passing through 15 water pixels: visibly blue-tinted (RGB roughly 0.7, 0.85, 1.0)
- Light ray entering water at 45° bends toward normal (approx 32°)
- Light ray exiting water bends away from normal
- Reflection visible at shallow angles on water surface
- Falloff inside water is slower than fog, faster than glass
- All parameters driven by material catalog — no hardcoded material checks in light code
- Deterministic: same seed → same light paths

## Verification

- Unit test: `LightTranslucentFilteringTests`
  - `testSingleWaterPixelMinimalShift` — verify <2% color change
  - `testWaterColumnBlueShift` — verify 15 pixels produces blue tint
  - `testRefractionWaterEntry` — verify angle change at boundary
  - `testRefractionWaterExit` — verify reverse angle change
  - `testFresnelReflectionWater` — verify reflection at grazing angle
  - `testFalloffPerMaterial` — verify water vs glass vs fog falloff curves
- Visual test: headless render of light source through water column, compare to reference PNG

## Implementation notes

- Phase 1 (planning): design data structures, ray representation, integration points with existing light penetration
- Phase 2 (implementation): extend `LightPenetration` / `Simulation` with ray marching through material grid
- Phase 3 (integration): wire into `surface-light-penetration-soft-shadows` pipeline, add material catalog fields
- Reuse `MaterialPropertyCatalog` for all per-material parameters
- Keep ray count bounded (max rays per source, max steps per ray) for performance