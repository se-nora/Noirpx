---
id: audio-contact-lava-bubble
title: Emit a rate-limited contact for a bubbling lava surface
status: todo
priority: 30
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [sim-rules, sim-engine, audio]
group: audio-contact-emitters
runner: claude
---

## Why

PLAN.md pillar 6. A lava pool is silent except where it touches water, so
`impact-lava` (resolved by `resolveMaterialContactKey`, never played) has no
emitter. A slow bubbling sound over an exposed lava surface makes lava
audible without a new asset.

## Scope

Files: `Sources/SimulationCore/Session/MaterialContact.swift` (a bubble outcome
next to `.reaction` and `.burning` in `classify`, rate-limited per bucket like
`fireCadence` with its own minimum interval), the scan schedule in
`Sources/SimulationCore/Session/Simulation.swift` and the phased schedule in
`Sources/SimulationCore/Session/PhasedWorker.swift` (`offerContact`), tests in
`Tests/SimulationCoreTests/`, `docs/interfaces/host-and-input.md` ("No emitter
yet" paragraph) and `docs/sfx-plan.md` row for `material/lava_*`.

1. A lava cell with an empty or gas cell above it, in a bucket whose cadence
   allows it, emits one `materialContact(material: .lava, secondaryMaterial: nil)`
   with `isActor` set so the host key resolves to `impact-lava`.
2. The bubble ranks after reactions and burning (reactions first, then burning,
   then bubbles, then distance to the character) and shares the 16-event cap.
3. Both schedules emit the same contacts for the same seed; the phased path
   carries the new outcome through `offerContact`.

Non-goals: new assets, resolver changes, lava damage or flow, sand and rock.

## Acceptance

- A seeded run with an exposed lava pool emits at least one lava contact per
  `minimumInterval` window per bucket and never more than the cadence allows;
  the same seed with a lava cell fully covered emits none.
- No tick offers more than 16 contacts, and with a bubble and a reaction both
  eligible the reaction is kept when the cap bites.
- The seeded simulation digest is identical with and without an audio sink, on
  the scan path and on the phased path.
- Scan and phased paths produce the same contact set for one seed.
