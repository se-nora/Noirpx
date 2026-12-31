---
id: streamed-guard-presentation
title: Show the streamed guard fight
status: todo
priority: 24
complexity: 4
epic: run
depends: [streamed-guard-encounter]
blocked-by: []
areas: [app-host, simulation-worker, hud, host]
runner: claude
group: streamed-run-boss
---

## Why
The guard fight needs its health bar in the streamed run, and the arena belongs
on the streamed map. PLAN.md pillar 4.

## Scope
- The streamed builder in `AppleHost/SnapshotPublisher.swift` publishes the
  guard's health for the existing bar, using the marking `boss-as-creature`
  gives such creatures. The bar shows only during the fight.
- The streamed map draws the arena as it draws other rooms, once explored.
- Add a `UICatalog.swift` entry if the bar looks different from Cave Run's.
- Docs: `docs/interfaces/hud.md`.
- Non-goals: new art, new sounds, boss music, simulation changes.

## Acceptance
- A host test shows the bar during the fight with the guard's health, and no bar
  before or after it.
- A map test shows the explored arena.
- From the `arena` start, a headless capture of the fight shows the guard and its
  bar; the PNG is opened and described.
- Cave Run's boss bar pictures are unchanged.
- The showcase scenario of `streamed-guard-encounter` is rendered again and one
  fight frame is checked.
