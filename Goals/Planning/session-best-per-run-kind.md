---
id: session-best-per-run-kind
title: Keep Cave Run and streamed session bests apart
status: planning
priority: 60
complexity: 3
track: noita
depends: [session-best-death-latch]
blocked-by: []
areas: [app-host, host]
runner: claude
---

## Why
Cave Run and streamed runs share `sessionBestLevel` and `sessionBestDepth`,
although their depths differ greatly in scale. Every death now counts, so one
streamed death can hide every later Cave Run best. Serves PLAN.md pillar 4 (run
structure, death summary).

## Scope
- The death summary shows the best of the run kind that just ended.
- A headless route reaches a second death in one app session, so the best on a
  later death can be seen on screen.
- Tests for `sessionBestLevel` on a later death and for a second death after New
  Run and after a load.
- Non-goals: saving bests across launches, the richer death screen
  (`run-death-summary-screen`).

## Acceptance
- A test dies in a streamed run, then in a Cave Run: the Cave Run summary reads
  the Cave Run best, and the reverse order holds too.
- The headless route captures the death screen of a second, deeper death with
  the raised best.
