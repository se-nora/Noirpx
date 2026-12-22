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
