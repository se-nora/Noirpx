---
id: audio-contact-emitters
title: Emit material contacts for the sounds that have no emitter
status: planning
priority: 30
complexity: 5
track: noita
depends: [audio-mlx-sfx-existing-events]
blocked-by: []
areas: [sim-rules, sim-engine, audio]
group: audio
runner: claude
---

## Why

PLAN.md pillar 6 (presentation and feel). Seven material sounds are wired or
ready but nothing in the simulation emits them. `impact-rock`, `impact-sand`
and `impact-lava` resolve in the sound catalog, yet no contact has rock or sand
as its first material and lava emits only lava + water
(`MaterialContact.isActor` / `classify`). `material/gunpowder_fizz`,
`material/electric_zap` and `material/gas_whoosh` (plus the `material/gas_hiss`
loop) have takes but no contact that could play them.

## Scope

- Emit a contact when rock or sand lands above a speed threshold.
- Emit a rate-limited contact for a bubbling lava surface.
- Emit a contact when gunpowder or gas ignites.
- All new contacts share the 16-event cap and the actor-first ranking of the
  existing ones. Seeded digests are identical with and without an audio sink.
- Check the overlap with `audio-liquid-impact-splash` (same vertical-move hook)
  and `audio-material-contact-phased` (the phased emitter must carry the new
  kinds).
- Electricity needs a source first; gas depends on `material-gas-roster`.

Non-goals: new sound assets, resolver changes.

## Acceptance

- Each emitted contact appears in the sink at the interaction that causes it.
- Seeded digests are unchanged.
- The 16-event cap is respected.

## Result
