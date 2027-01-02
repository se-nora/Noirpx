---
id: hover-label-temperature
title: Show the temperature in the material label under the cursor
status: todo
priority: 10
epic: interface
depends: [material-thermal-model]
blocked-by: []
areas: [hud]
runner: claude
complexity: 3
---

## Why

Owner request. Every material cell has a temperature since
`material-thermal-model`, and it decides what melts, freezes, condenses and
burns, but nothing on screen shows it. Pointing at a cell should tell the
player how hot it is (PLAN.md, ambient temperature by level).

## Scope

- The hover label at the bottom left reads name and temperature, in whole
  degrees: "Lava (1100°C)". This holds for every material, not only lava.
- An empty cell stores no temperature, so it reads the ambient temperature of
  its biome: "Empty (-5°C)". Snapshots carry the world's ambient field for it.
- The bitmap font gets a degree sign.
- Out of scope: how heat moves between materials (`heat-goes-into-neighbours`),
  and the label staying on the old cell when the camera moves under a still
  pointer (`pointer-cell-follows-camera`).

## Acceptance

- Pointing at a material cell shows its name and that cell's own temperature,
  and the number follows the cell as it heats or cools.
- Pointing at an empty cell shows the biome's temperature, on a Cave Run level
  and in each depth band of the streamed world.
- The degree sign is drawn as a degree sign, not as the fallback box or "?",
  and the label stays readable inside its pill.
- The ambient field in the snapshot changes no digest and no save.
- `docs/interfaces/hud.md` and `PLAN.md` describe the label and the snapshot.

## Result

The label under the cursor reads name and temperature for every material, and
empty cells read the ambient temperature of their biome. Snapshots carry the
ambient field, outside the digest and the saves.

- The stored Cave Run HUD display lists changed in their hashes only, not in
  their item counts: with the old label text the old values still match.
- Showcase: none. The change is HUD text that follows the pointer, and sandbox
  scenarios render the world without a HUD or a pointer. The visual check shows
  it instead.
- Unverified: the label under a finger on a physical iPhone or iPad.
