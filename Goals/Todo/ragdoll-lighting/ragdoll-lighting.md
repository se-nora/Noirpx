---
id: ragdoll-lighting
title: Witch casts shadows; wand tip is a light
status: todo
priority: 9
complexity: 2
epic: graphics
depends: [ragdoll-wand-light, ragdoll-body-shadow]
blocked-by: []
areas: [rendering]
runner: claude
group: ragdoll-lighting
refinement-costs: 6.67
refinement-costs-architect: 1.87
refinement-costs-manager: 3.88
refinement-costs-po: 0.92
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): the witch belongs to the cave's lighting. Her wand glows,
and lava, fire and spells throw her shadow. Today she has no wand light, and the light attenuation mask comes
only from snapshot cells, so nothing but terrain casts a shadow.

## Scope

Parent umbrella goal. Sub-goals deliver:

- `ragdoll-wand-light`: the tip of the held wand is a small coloured light.
- `ragdoll-body-shadow`: the witch's body casts a shadow from lights other than her own.

Rule shared by both: this is presentation only, absent from digests, snapshots and saves. The white player light
stays as it is (colour, radius, intensity, position), and a `.player` light is never blocked by her body.

Closing pass after the sub-goals: the interface docs state that rule once.

## Acceptance

- Both sub-goals are merged.
- `docs/interfaces/` states which lights the witch's body blocks and where the wand light sits.

## Non-goals

Shadows of creatures, debris or a detached hat or wand; dimming or recolouring the player light; moving the cast
origin.
