---
id: hud-active-wand-spell
title: Show the active wand and its spells in the in-game HUD
status: inprogress
priority: 4
complexity: 4
track: noita
depends: [ingame-hud-bar-missing]
blocked-by: []
areas: [ui]
runner: claude
---

## Why

While playing, the player cannot see which wand is active or which spells
it carries, so a cast that does nothing (or the wrong spell) cannot be
understood. The HUD shows health, energy and flasks but nothing about the
wand.

## Scope

- Extend the in-game HUD (`HudBar` / `GameUI` display state fed from the
  published `SnapshotBundle`) with the active wand: its slots in order with
  each spell's name or glyph, the slot that fires next, empty slots, and
  per-slot cooldown or recharge state.
- Update when the wand is edited, the slot cycles, or a new run starts.
- Non-goals: wand editing UI changes, new spell art.

## Acceptance

- [ ] In the macOS app the HUD shows the active wand's spells and which one
      fires next, and it changes after editing the wand and after casting
- [ ] A headless display-list test covers the wand readout for a wand with
      empty and filled slots
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds and the app launches
