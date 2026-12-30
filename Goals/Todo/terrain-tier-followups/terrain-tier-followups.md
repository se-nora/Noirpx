---
id: terrain-tier-followups
title: Verify the terrain tier follow-ups together
status: todo
priority: 55
complexity: 2
epic: graphics
depends: [terrain-tier-readability, burning-glow-from-presentation, hand-dig-rules]
blocked-by: []
areas: [sim-rules, rendering]
group: terrain-tier-followups
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why
PLAN.md pillar 1 (living material world). The terrain tiers must be visible in the dark, glow when they burn and answer to tools the way their hardness says.

## Scope
The three children do the work. This goal checks them together and changes code only to fix what that check finds.

Settled, no work: glass keeps hardness 200 and blasts treat it like every other material (`docs/interfaces/materials-reactions.md`: hardness decides blasting). No current spell (power 140) breaks it. `level-biome-terrain-tiers` already assumes this.

No showcase scenario is added here; the children own theirs.

## Acceptance
- [ ] A headless capture at the game ambient shows topsoil, dense rock and volcanic rock against the cave background, with coal and wood burning and glowing beside them.
- [ ] The `material-terrain-tiers` scenario and the `hand-dig-rules` scenario run and their fingerprint tests pass.

## Result

Written at delivery.
