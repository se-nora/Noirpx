---
id: streamed-run-gold
title: Gold in the streamed run
status: inprogress
priority: 18
complexity: 6
runner: claude
track: noita
depends: [world-continuous-descent]
blocked-by: []
areas: [sim-rules, persistence-core, hud]
---

## Why
The one continuous world (world-continuous-descent) has sanctuaries but no gold, so a streamed run has nothing to collect or spend. Cave Run has both.

## Scope
Gold pickups and kill drops in the streamed run under Cave Run's rules, shown in the HUD and the death summary, saved with the run. Gold is kept across sanctuaries and save/load. The shop is a separate goal (streamed-sanctuary-shop).

## Acceptance
- A test shows gold from pickups and kills counted under Cave Run rules in a streamed run.
- The HUD shows gold and the death summary includes it.
- Gold is equal after save and load; the streamed save format version is bumped, older saves are refused, and docs/interfaces/save-format.md says so.
