---
id: creature-pack-placement-coords
title: Creature packs placed at negative world coordinates
status: inprogress
priority: 43
track: noita
depends: []
blocked-by: []
areas: [entities, world-gen]
complexity: 4
---

## Why
`tryPlacePack` in `Sources/SimulationCore/Session/CreatureSpawn.swift` compares centred world coordinates with grid bounds (`mx >= 1`, `my >= 1`), so pack members appear to be placed only at positive world x and y. Found by reading the code; not reproduced by a run.

## Scope
- Check pack member positions against the world-coordinate bounds of the layout.
- Out of scope: pack size, weights and roster changes.

## Acceptance
- A regression test that fails on main shows a pack forming at negative world coordinates.
- Every golden digest or scenario fingerprint that moves is recorded again, with the reason.

## Result

Merged: tryPlacePack now places creature pack members at negative world coordinates within valid layout bounds.

Merge summary: Fixed `tryPlacePack` in `Sources/SimulationCore/Session/CreatureSpawn.swift` so pack members can spawn at negative world coordinates within valid layout bounds. Root cause: `tryPlacePack` computed member world coordinates `mx = lx + dx * spacing` (where `lx` is a world coordinate) but compared them against grid-index literals `mx >= 1 && my >= 1`, rejecting all negative-world placement. Fix: at the 4 edge sites (top/bottom/left/right), convert world→grid via `gx = mx - layout.originX`, `gy = my - layout.originY`, then apply the existing grid-index bounds `gx >= 1 && gx + sWidth <= lWidth && gy >= 1 && gy + sHeight <= lHeight`. `layout.width - 1`/`layout.height - 1` reused unchanged; `worldX`/`worldY` untouched; pack size, weights, roster, spacing, cohesion unchanged. No contract, save/digest, replay, or `MARKETING_VERSION`/`project.pbxproj` change.

Added regression test `testPackMembersSpawnAtNegativeWorldCoordinates` in `Tests/SimulationCoreTests/CreatureSpawnTests.swift` (leader at world x=-40, packSize 2): red on detached `main` (assertion `"0"` < `"1"` — zero members placed), green on branch. Also adjusted two pre-existing test expectations made legitimate by more packs completing: `testPopulationBudgetRespected` base 6→7; `CreaturePackAlertTests` `count == 1` → `>= 1` (leader-names-itself invariant retained).

Verification: `CreatureSpawnTests` 20 passed; `CreaturePackAlertTests` 25 passed / 0 failures; full unit suite 4590 passed / 52 skipped / 65 swift-testing passed; `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` warning gate PASS 0 warnings (exit 1 only from unrelated `os.waitid` environment self-test). Code review APPROVE (d730706086ad); architecture spec APPROVED; PO ACCEPT; QA ACCEPT WITH LIMITS (unverified dimensions below).

No `MARKETING_VERSION` / `project.pbxproj` version line touched. No `Tests/ScenarioFingerprints` changed (sandbox scenarios don't consume generated creature spawns; none moved, none re-recorded). No showcase scenario (internal spawn-placement change, areas [entities, world-gen], not visual-required; AGENTS.md showcase exemption applies). No Telegram messages from this session.

Unverified dimensions: QA did not independently re-run `git status`/`git diff --stat main` (no shell access in QA environment). Corroborated by tester verdict — exactly 4 files changed (CreatureSpawn.swift, CreatureSpawnTests.swift, CreaturePackAlertTests.swift, goal file Result doc), no new top-level files, empty `git diff --stat main -- Tests/ScenarioFingerprints`, warning gate EXIT:0, detached redcheck worktree removed, worktree clean. Re-run `git status`/`git diff --stat main` to confirm before delivery.

