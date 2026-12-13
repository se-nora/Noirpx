---
id: discovery-scan-cost
title: Measure and bound the per-frame material discovery scan
status: planning
priority: 40
complexity: 3
track: perf
depends: []
blocked-by: []
areas: [app-host]
runner: claude
---

## Why

`GameModel.scanAndDiscover(bundle:)` scans every cell of every visible chunk
into a `Set` each frame until every material has been discovered. It already
stops early once everything is discovered (`AppleHost/GameModel.swift`, near
line 1850). Whether the scan before that point costs frame time is unmeasured.

## Scope

- Measure time and allocations per frame in a Release streamed run before
  every material is discovered.
- Change the scan only if the measurement exceeds the threshold below. If it
  does, scan only dirty chunks and chunks newly in view, so that unchanged
  chunks entering view are still scanned.
- Out of scope: what counts as discovered, and when.

## Acceptance

- `## Result` records the median and p95 scan time per frame and the
  allocations per frame.
- If the median is under 0.2 ms and allocations are zero, the goal ends with
  that evidence and no code change.
- Otherwise:
  - A test shows that a material in a non-dirty chunk entering view is
    discovered.
  - Discovery results over a recorded session match the full scan exactly.
  - Median scan time drops by at least 75%.
