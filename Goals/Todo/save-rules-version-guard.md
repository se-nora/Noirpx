---
id: save-rules-version-guard
title: Save tests catch a persisted enum change without a rulesVersion bump
status: todo
priority: 22
complexity: 3
track: infra
depends: []
blocked-by: []
areas: [persistence-core]
runner: claude
---

## Why

PLAN.md requires seeded reproducibility and explicit save failure handling. A
save written under one rule set must not replay under another. Today nothing
fails when an enum that `SaveCodec` writes by raw value or case index gains,
loses or reorders a case while `SaveCodec.rulesVersion` stays the same. An old
save would then decode into the wrong case without any error. The decoder also
rejects v4 headers only through its strict version check, and no test pins
that. One test comment is stale too.

## Scope

- A test in `Tests/SimulationCoreTests/` pins, for each enum that `SaveCodec`
  persists, its ordered case list or raw values, together with the
  `SaveCodec.rulesVersion` they were recorded at. Changing an enum without
  updating the table and bumping `rulesVersion` fails, and the failure message
  names the enum and says to bump `SaveCodec.rulesVersion`. The architect
  derives the enum list from `SaveCodec.swift`. Adding `CaseIterable` to a
  persisted enum is allowed. No behaviour change.
- A test that a v5 save with format version bytes 4-5 set to 4 is rejected
  with `SaveError.unknownFormatVersion(4)`.
- Fix the stale doc comment above `testResumeAfterLevelTransition`
  (`SaveResumeTests.swift`, "known restore bug for level >= 2"):
  `testLevelTwoSaveRestoresSameWorld` shows that level-2 restore works.
- Non-goals: no format, `rulesVersion`, digest, golden or fingerprint change;
  no new decoder behaviour. Tests-only: no showcase scenario.

## Acceptance

- [ ] The new guard test passes on current main.
- [ ] Temporarily adding one case to one persisted enum makes the guard test
      fail, with a message naming that enum and `SaveCodec.rulesVersion`. The
      failure output is quoted in the Result, and the edit is reverted before
      delivery.
- [ ] The v4-header rejection test passes and asserts `unknownFormatVersion(4)`.
- [ ] The stale "known restore bug" comment is gone, and grep for it in `Tests/`
      is empty.
- [ ] `SaveCodec.rulesVersion`, `v5FormatVersion` and `digestVersion` are
      unchanged in the diff.
- [ ] `scripts/checks.sh <worktree> --quick` exits 0 (warning-gate shows none
      new); the full release suite runs in the merge gate.

## Result
