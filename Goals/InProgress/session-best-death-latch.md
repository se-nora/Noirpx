---
id: session-best-death-latch
title: Session best updates on every death, not only the first
status: inprogress
priority: 30
complexity: 2
track: noita
depends: []
blocked-by: []
areas: [app-host, simulation-worker, host]
runner: claude
---

## Why
`GameModel.runDeathCaptured` (AppleHost/GameModel.swift:359) is set at the first died bundle (:1910-1916) and never cleared, so after the first death in an app session no later death raises `sessionBestLevel` or `sessionBestDepth`, and the death summary shows a stale best. Serves PLAN.md pillar 4 (run structure, death summary).

## Scope
- `AppleHost/GameModel.swift`: replace the Bool latch with the `runGeneration` of the captured death (`UInt64?`), capturing when a died bundle's generation differs. Restart, New Run and load all bump the generation; a dead run never reaches the next level.
- Non-goals: separating Cave Run and streamed bests, saving bests, the richer death screen (`run-death-summary-screen`).

## Acceptance
- An AppleHostTests test: die, Restart, die deeper; `sessionBestDepth` takes the second depth. Die shallower a third time; the best is kept. Covers Cave Run and a streamed run.
- An AppleHostTests test: die, Restart, die deeper; the stinger log shows `sting/new_best` for the second death (and `sting/death` for a later shallower one).
- The existing GameModelSandboxTests best-value assertions pass unmodified.
- No showcase: host bookkeeping with no new visual.

## Result
Every death now counts for the session best. `GameModel` remembers the `runGeneration` of the last captured death instead of a Bool that was never cleared, so a deeper death after Restart raises the best shown on the death screen and plays `sting/new_best`; a shallower one keeps the best and plays `sting/death`.

Three AppleHostTests cover three deaths in one session (first, deeper, shallower): Cave Run best depth, Cave Run stingers and streamed best depth. All three failed before the fix and pass with it; the existing `GameModelSandboxTests` pass unmodified.

Not verified: a second death in the launched app, on screen or audible (the Release app's first death screen was captured for a Cave Run and a streamed run, and the headless driver has no route to a second death); a second death after New Run or a load (only Restart is tested); the `new_best` stinger on a later streamed death (stingers are tested on Cave Run only); `sessionBestLevel` on a later death (same latch, no own test); running on iOS (the Simulator build passes).

No showcase: host bookkeeping with no new visual; sandbox frames never reach session best.
