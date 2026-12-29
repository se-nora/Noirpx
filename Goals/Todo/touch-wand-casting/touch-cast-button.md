---
id: touch-cast-button
title: Draw the iOS fire button and paint switch in the HUD
status: todo
priority: 44
complexity: 5
track: platform
depends: []
blocked-by: []
areas: [ui, hud, app-host]
group: touch-wand-casting
runner: claude
---

## Owner decision (2026-12-23)

Nora: firing on iPhone is a button. Touching the game world does not fire, and
holding a finger still does not fire.

Assumed until she says otherwise: the fire button is held to fire, the existing
movement buttons stay, a world touch sets the aim, and a paint switch turns
world touch back into placing material. No virtual stick.

## Why

PLAN.md pillar 5 (responsive input). iOS has no way to fire a wand: the HUD
touch controls offer movement, material, map, pause and inventory only. This
goal owns what is drawn; touch-adapter-host-wiring owns what it does.

## Scope

- `TouchControlsComponent` (`InGameComponents.swift`): a FIRE button and a PAINT
  switch with a visible on state.
- New `DisplayActionTag` cases (for example `touchFire` and
  `toggleTouchPaint`) with coding and `HUDAccessibility` names and hints. Do
  not extend the legacy `GameplayControl`, which remove-legacy-gameplay-input
  deletes.
- An optional `DisplayListState` field carries the switch state. While it is
  nil neither button is drawn, so no dead button ships before the wiring.
- Inert arms in the exhaustive `GameModel.handleActionTag`.
- `Sources/HUDRender/UICatalog.swift` entries for paint off and paint on.
- Portrait phones may need a second bottom-right row. If so, `bottomReserve`
  and what is anchored to it move with it.

Non-goals: any input behaviour, a left-handed mirrored layout (nobody asked for
it; a new goal if wanted).

## Acceptance

- With the state field nil, existing UI catalog pictures are unchanged.
- With it set, the catalog shows FIRE and PAINT, and the paint-on picture
  differs visibly from paint-off.
- Both hit regions are at least 44 pt and overlap no other HUD region, in
  portrait and landscape, including with the sanctuary panel open.
- Neither button is drawn after the run has ended.
- The new tags round-trip through their coding and have accessibility names.

## Result

Written at delivery.
