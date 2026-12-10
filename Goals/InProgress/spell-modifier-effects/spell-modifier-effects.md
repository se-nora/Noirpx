---
id: spell-modifier-effects
title: Spell modifier effects
status: inprogress
priority: 10
complexity: 2
track: noita
depends: [spell-modifier-core-effects, spell-modifier-multicast, spell-modifier-divide-by, spell-modifier-payloads]
blocked-by: []
areas: [spell-system]
group: spell-modifier-effects
---

## Why

Spellcraft pillar is ⚠️ — wands, spells, mana, and the crafting grid exist, but
`WandController.applyModifier` has STUBS for every modifier. The 9 modifiers
(`double_cast`, `speed_up`, `heavy_shot`, `trigger`, `timer`, `death`,
`multicast`, `divide_by`, `damage_plus`) are the core of Noita's spell depth.
This is the single highest-impact gap: infrastructure is ready, immediate
player-visible payoff.

This parent goal aggregates four independently deliverable sub-goals:
- **spell-modifier-core-effects** — foundation + stat modifiers (speed_up,
  heavy_shot, damage_plus) plus double_cast
- **spell-modifier-multicast** — multicast with per-wand deterministic RNG
- **spell-modifier-divide-by** — divide_by split with perpendicular spread
- **spell-modifier-payloads** — trigger/timer/death payload mechanism

Each sub-goal ships observable simulation behavior and deterministic replay
verification.

## Scope

Orchestrate the four sub-goals in dependency order. No additional code changes
in this parent goal; delivery is the merge of the sub-goals.

Out of scope: wand UI, spell book UI, specific spell roster (data-driven
later), visual/audio feedback, recursive/nested payloads (belongs to
`spell-modifier-chaining`).

## Acceptance

- [ ] `spell-modifier-core-effects` merged (foundation + speed_up + heavy_shot +
      damage_plus + damageBonus plumbing)
- [ ] `spell-modifier-multicast` merged (multicast + per-wand RNG + aimOffset)
- [ ] `spell-modifier-divide-by` merged (divide_by + perpendicular fan)
- [ ] `spell-modifier-payloads` merged (trigger + timer + death + payload
      lifecycle)
- [ ] Deterministic replay verified across all modifiers (same wand + inputs =
      bit-identical)
- [ ] `swift test --parallel -c release` passes on each integration

## Result

All four sub-goals merged:
- `spell-modifier-core-effects` (0.107.0): foundation + speed_up, heavy_shot, damage_plus, double_cast, damageBonus plumbing
- `spell-modifier-multicast` (0.113.0): multicast with per-wand SplitMix64 RNG and aimOffset
- `spell-modifier-divide-by` (0.136.0): divide_by with perpendicular fan using same RNG/aimOffset
- `spell-modifier-payloads` (0.269.0): trigger/timer/death payload mechanism with single-level wand wiring

All acceptance criteria verified: deterministic replay tests pass across all modifiers (replay-gate OK), full unit test suite passes (2294 XCTest + 31 swift-testing), `scripts/checks.sh --quick` passes. Nine core Noita modifiers now functional.

Unverified: no manual launch/visual check of the app; showcase videos rendered for sub-goals but not viewed; no physical-device or performance measurement. Payload chain limits (nested payloads, configurable timer, spawn offset) tracked in `spell-modifier-chaining` follow-up.