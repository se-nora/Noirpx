---
id: audio-contact-emitters
title: Emit material contacts for the sounds that have no emitter
status: todo
priority: 30
complexity: 2
track: noita
depends: [audio-contact-lava-bubble, audio-contact-sand-landing]
blocked-by: []
areas: [sim-rules, sim-engine, audio]
group: audio-contact-emitters
runner: claude
refinement-costs: 0.39
refinement-costs-general-purpose: 0.36
refinement-costs-manager: 0.03
---

## Why

PLAN.md pillar 6 (presentation and feel). `impact-sand` and `impact-lava`
resolve in the host's sound catalog (`resolveMaterialContactKey`,
`docs/interfaces/host-and-input.md`, "Keys") but never
play, because no contact has sand as its primary material and lava emits only
lava + water (`MaterialContact.isActor` / `classify` in
`Sources/SimulationCore/Session/MaterialContact.swift`). This parent tracks the
two emitters that have a real source today; each child lands alone.

## Scope

Children:

- `audio-contact-lava-bubble`: a rate-limited contact for a bubbling lava
  surface.
- `audio-contact-sand-landing`: a contact when sand lands above a speed
  threshold, on the vertical-move hook shared with `audio-liquid-impact-splash`.

Not emitted, with the reason:

- Rock landing: `.solid` is a static phase and never moves or acts, so nothing
  lands. `impact-rock` stays unhooked until a rock-removal or falling-rock
  source exists.
- Gunpowder fizz: `GunpowderBehavior` detonates in the tick it detects fire or
  lava (an `ExplosionInput` and deletion), so the explosion sound already covers
  the moment and there is no window for a fizz.
- Gas whoosh and hiss: owned by `material-gas-roster` and the gas goals.
- Electricity: no material or spell produces it yet.

## Acceptance

- Both children are merged, and the "No emitter yet" paragraph of
  `docs/interfaces/host-and-input.md` and rows 122-132 of `docs/sfx-plan.md`
  name only the sounds that are still unhooked, with the reasons above.
