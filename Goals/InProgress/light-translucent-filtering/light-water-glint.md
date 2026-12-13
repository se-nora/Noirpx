---
id: light-water-glint
title: Water surfaces glint under light, strongest at shallow angles
status: inprogress
priority: 31
complexity: 4
track: noita
depends: [light-material-tint]
blocked-by: []
areas: [rendering, renderer]
group: light-translucent-filtering
runner: claude
---

## Why

A water surface is lit like any other material, so it is hard to see where a
pool begins. A reflection that grows at shallow angles makes the surface
readable (PLAN.md pillar "Readable, atmospheric presentation") and gives the
visible reflection asked for in `light-translucent-filtering`.

This is a glint approximation: it brightens the surface cell itself. No
reflected ray is cast and nothing else receives reflected light.

## Scope

- A surface cell is a cell whose material has a reflection tint and which
  borders a clear cell (empty, fire, or steam). Its normal comes from the
  material occupancy of the 3 × 3 neighbourhood.
- For each light that reaches a surface cell, add Schlick's term
  `R(θ) = R0 + (1 - R0)(1 - cos θ)^5`, with `R0 = ((n1 - n2) / (n1 + n2))²`,
  times the light arriving at the cell, times the material's reflection tint.
  `θ` is the angle between the normal and the direction to the light.
- The index of refraction (water 1.33) and reflection tint (water 0.3, 0.5,
  1.0) are fields of the optics table added by `light-material-tint`. Only water
  has a non-zero tint here. One named strength constant (default 1) scales the
  term.
- The term goes into the light map, so the multiplicative composite from
  `surface-light-penetration-soft-shadows` is unchanged: no additive pass, and
  a surface never exceeds its own base colour.
- CPU and Metal share the math and constants. Update the `PLAN.md` lighting
  notes.

Out of scope: reflected rays, mirrored images, refraction, surface animation or
distortion, and new light types.

## Acceptance

- Unit test of the term for water: `R(0°) = 0.020 ± 0.001`,
  `R(60°) = 0.051 ± 0.002`, `R(80°) = 0.40 ± 0.01`.
- On a flat water surface with lights at equal distance and unclipped light
  values, the added brightness of a surface cell is greater for a light 80°
  from the normal than for one directly above.
- The added term is exactly zero on submerged water cells, on materials without
  a reflection tint, and for a surface cell the light does not reach.
- A scene without reflective materials produces a CPU light map byte-identical
  to the one before this change.
- CPU and Metal differ by at most 2/255 per channel on a fixture with flat and
  stepped water surfaces; two CPU runs are byte-identical.
- The GPU kernel p50 of the `LightingBenchmarkTests` cave scene rises by at most
  10% over the value measured on the same machine before the change.
- A headless capture shows a visible glint on a pool surface lit from a shallow
  angle.
- `scripts/checks.sh <worktree> --quick` passes, and the macOS app builds and
  launches.

## Result
