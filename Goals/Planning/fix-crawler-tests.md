---
id: fix-crawler-tests
title: Fix CrawlerTests flakiness
status: planning
priority: 55
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why
`CrawlerTests` failures block `audio-spatial-3d-doppler` (and likely other audio goals). PO: *"Fix failing tests with code changes, not re-runs. Same failure twice = change code or test with hypothesis."* Diagnose flakiness (likely timing/threading in `Crawler` creature), add deterministic seeding, fix race or update test hypothesis. If `Crawler` is legacy (Beacon Run no longer reachable), consider removing it and its tests.

## Scope
- Diagnose `CrawlerTests` flakiness root cause
- Add deterministic seeding or fix race condition
- If Beacon Run `Crawler` is dead code: remove `Crawler` + tests
- Update any dependent tests

## Acceptance
- [ ] `CrawlerTests` pass 10× in a row (Release, parallel)
- [ ] `audio-spatial-3d-doppler` unblocked (moves to Todo/Planning)
- [ ] No regression in `CreatureTests` or `BeaconCourseTests`