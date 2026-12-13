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

Water surface cells now glint under light: Schlick reflectance x arriving light x reflection tint (water
IOR 1.33, tint 0.3/0.5/1.0, strength 1) is added into the light map from a precomputed glint mask (3x3
occupancy normal; clear neighbour = empty, fire, steam; no glint next to unloaded or out-of-world cells).
CPU and Metal agree within 2/255; the multiplicative composite is unchanged. New showcase scenario
water-glint (mean composite blue +14.2 levels on 83 surface cells, glint on vs off); no other fingerprint moved.
Moved golden CPU light-map digests (scenes contain water); cave, lava and untinted unchanged:
- fixture f358e462d6a7557b7267b6818d353cd64cf6b16db034418b69b84bbb180d125f -> 9c616d4722ebd604b6883cf81106980a54571d06209107946a3ab0c18cc21925
- seeded efb3b5e3c56016a9c8ef044a64ac137982260a87add215176e28b4c361b1d229 -> fc471e969da699c6a7f050c1e7389ad9b91305669d5d6d3dfef2fa148dada493

Cave GPU kernel p50 (ms, base vs glint, three runs each, one Mac under load):
- round 1, bimodal, rerun per spec: 5.11/3.22/3.20 vs 5.06/5.21/3.40, medians +57% (fast-mode samples only +4.5%)
- round 2, single slow mode, decides the gate: 5.28/4.88/4.82 vs 4.98/5.14/4.95, medians +2.0%
- in-process A/B on the same inputs: median ratio 1.027. The cave view holds no glinting cell.

Unverified: iPhone look and performance; no glint-off app capture (Metal on/off inferred from CPU on/off
plus parity; visual check UNVERIFIED); the spec's surface-row vs submerged-row pixel reading of the app
capture; 45-degree normal banding in motion; GPU cost of a lit glinting surface; fast GPU mode in round 2.
The glint is subtle; whether it makes pools readable in normal play is the owner's call.
