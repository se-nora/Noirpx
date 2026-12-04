---
id: world-dynamic-events
title: Seeded world events (cave-in, flood pulse, gas sweep)
status: planning
priority: 45
track: noita
depends: [world-continuous-descent, sim-explosion-queue-ring]
blocked-by: []
areas: [sim-rules, worldgen, hud]
---

## Why

Runs currently vary only by seed layout; Noita-like runs have timed world events (quakes, floods, gas waves). This is the cheapest large lever on run variety and "world feels alive" (matches the 2026-11-25 feedback about the world feeling alive when things happen near the player).

## Scope

A seeded, tick-scheduled event scheduler in CaveRun (deterministic, uses the sim RNG stream): event types cave-in (debris + rock fall at a region), flood pulse (water injection wave), gas ignition sweep, falling rigid-body debris shower. Each event is a batch of existing commands (explosions, debris spawns, material writes) — no new physics. Presentation gets an event banner/flash via DisplayListState. Out of scope: biome-specific event tuning beyond one per biome registry entry; boss-triggered events.

## Acceptance

- Same seed + same tick budget → identical event schedule and identical world digest (replay test).
- At least 3 event types fire in a scripted 600-tick fixture; each produces observable world change asserted via digest/snapshot diff and at least one existing damage/debris path.
- HUD shows a named event banner for ≥5 s of ticks in GamePresentation tests.

## Evidence Required

EventTests with digests + snapshot diff; HUD test; default tier green.