---
id: input-controls
title: Input and controls system
status: planning
priority: 44
track: noita
depends: []
blocked-by: []
areas: [platform, input]
group: ""
---

## Why

PLAN.md pillar 3 lists "input/controls (stub only)" as incomplete. The simulation needs a clean, platform-agnostic input contract: a fixed-tick input snapshot (buttons, axes, touch) that the simulation consumes deterministically. Currently there is no input abstraction; platform input (macOS/iOS) feeds directly into game logic without a stable interface.

## Scope

- `InputSnapshot` struct: digital buttons (move left/right, jump, dig, paint, kick, cast, pause), analog axes (move x, aim x/y), touch points (for iOS)
- Input mapping: configurable key/gamepad/touch bindings -> logical actions
- Platform adapters: macOS (keyboard, mouse, gamepad), iOS (touch, gamepad)
- Input buffering: hold/press/release events, analog dead zones, tap/double-tap detection
- Simulation consumes `InputSnapshot` each tick; no platform types in simulation core
- Replay support: record/playback input snapshots for deterministic replay

Out of scope: on-screen touch UI layout, haptics, input settings UI, accessibility remapping (later).

## Acceptance

- `InputSnapshot` produced each tick from platform adapters; simulation reads only this type
- Keyboard, gamepad, and touch produce identical logical actions for same player intent
- Input recording/replay yields bit-identical simulation given same seed
- No platform types (NSEvent, UITouch, GCController) in SimulationCore
- Configurable bindings load from persistent settings