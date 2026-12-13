---
id: audio-contact-sand-landing
title: Emit a contact when sand lands above a speed threshold
status: todo
priority: 30
complexity: 4
track: noita
depends: [audio-liquid-impact-splash]
blocked-by: []
areas: [sim-rules, sim-engine, audio]
group: audio-contact-emitters
runner: claude
---

## Why

PLAN.md pillar 6. `impact-sand` resolves but never plays because sand is not a
contact actor. Sand pouring onto a floor is one of the most frequent events in
the game and is silent.

## Scope

Files: the vertical-move handling in `Sources/SimulationCore/Session/Simulation.swift`
(the `verticalMove` actions currently `continue` before `MaterialContact.classify`,
about lines 1085-1100) and `Sources/SimulationCore/Session/PhasedWorker.swift`,
`Sources/SimulationCore/Session/MaterialContact.swift`, tests in
`Tests/SimulationCoreTests/`, `docs/interfaces/host-and-input.md` and
`docs/sfx-plan.md`.

1. Reuse the vertical-move contact hook and threshold that
   `audio-liquid-impact-splash` adds; a falling sand cell whose
   `MaterialVerticalMove.stepCount` reaches that threshold and that lands on a
   non-empty cell emits `materialContact(material: .sand, secondaryMaterial: nil)`
   with sand as primary so the key resolves to `impact-sand`.
2. Intensity comes from `stepCount`, bounded to the existing `UInt8` range; one
   landing emits one contact per bucket per tick.
3. Same 16-event cap and actor-first ranking; the phased path carries the same
   contacts.

Non-goals: rock (static), gunpowder, new assets, resolver changes, liquid
splashes (`audio-liquid-impact-splash`).

## Acceptance

- A sand cell falling from a height above the threshold onto a floor produces
  one sand contact at the landing cell; a short fall below the threshold
  produces none.
- Sand pouring continuously never produces more than 16 contacts per tick.
- The seeded simulation digest is identical with and without an audio sink, on
  the scan path and the phased path.
