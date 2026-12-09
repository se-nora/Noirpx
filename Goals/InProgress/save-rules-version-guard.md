---
id: save-rules-version-guard
title: Save tests catch a persisted enum change without a rulesVersion bump
status: inprogress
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
save would then decode into the wrong case without any error. One test comment
is stale too. (A v4 header is already pinned by
`MaterialVelocitySaveTests.testV5RejectsOlderFormatRulesAndOutOfRangeMotion`.)

## Scope

- A test in `Tests/SimulationCoreTests/` pins, for each enum that `SaveCodec`
  persists, its ordered case list or raw values, together with the
  `SaveCodec.rulesVersion` they were recorded at. Changing an enum without
  updating the table and bumping `rulesVersion` fails, and the failure message
  names the enum and says to bump `SaveCodec.rulesVersion`. The architect
  derives the enum list from `SaveCodec.swift`. Adding `CaseIterable` to a
  persisted enum is allowed. No behaviour change.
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
- [ ] The stale "known restore bug" comment is gone, and grep for it in `Tests/`
      is empty.
- [ ] `SaveCodec.rulesVersion`, `v5FormatVersion` and `digestVersion` are
      unchanged in the diff.
- [ ] `scripts/checks.sh <worktree> --quick` exits 0 (warning-gate shows none
      new); the full release suite runs in the merge gate.

## Result

Added `Tests/SimulationCoreTests/SaveRulesVersionGuardTests.swift`: 14 rows
pin every enum/option set `SaveCodec` persists, with explicit literal case
lists and codes, recorded at `SaveCodec.rulesVersion` 17 (after the rebase, main
had bumped it from 16 to 17 and appended `Material` corpse=18, bone=19, ash=20;
the guard failed on exactly that in the first merge-gate run, as designed, and
the Material row and `recordedRulesVersion` were updated). Failure message names
the enum and says to bump `SaveCodec.rulesVersion` and update the row and
`recordedRulesVersion`. A second test pins the message format. Sources change:
`, CaseIterable` on `CaveRun.Outcome`, `CaveRun.DamageCause`,
`Creature.DamageSource`, `BeaconRun.Outcome`, `BeaconRun.DamageSource` (adds
`allCases` to those public enums). The stale "known restore bug" comment in
`SaveResumeTests.swift` now points at `testLevelTwoSaveRestoresSameWorld`;
`grep -rn "known restore bug" Tests/` is empty.

Enums covered (derived by reading every write/read site in `SaveCodec.swift`
and the other `Persistence/*` files; no other persisted enum found):
`Material`, `CreatureStatus`, `StatusSource` (raw probe over 0...255),
`PerkType` (codes from the real `Encoder.writePerkCode`), `Creature.Kind`,
`Creature.State`, `BiomeHazard.Kind`, `CaveRun.Outcome`,
`CaveRun.DamageCause` (real `writeDamageCauseCode`), `Creature.DamageSource`
(real `writeDamageSourceCode`), `BeaconRun.Outcome`, `BeaconRun.DamageSource`,
`RunModifiers` bits, `WandController.CastState` (exhaustive switch).

Mutation proof, run at rulesVersion 16 before the rebase (appended `case mutationProbe` to `PerkType` plus its two
exhaustive switches; reverted with `git checkout`, `git diff` of
`Session/Perks/` is empty):

```
SaveRulesVersionGuardTests.swift:226: error: -[... testPersistedEnumTablesMatchRecordedRulesVersion] : failed - PerkType persisted cases changed (u8 allCases index, bytes from the real SaveCodec.Encoder.writePerkCode). Pinned at SaveCodec.rulesVersion 16: [fireImmunity=0, extraLevitation=1, maxHealth=2, fasterManaRegen=3, explosionImmunity=4, goldMagnet=5, craftAnywhere=6]; live: [fireImmunity=0, extraLevitation=1, maxHealth=2, fasterManaRegen=3, explosionImmunity=4, goldMagnet=5, craftAnywhere=6, mutationProbe=7]. A save written before this change may decode into the wrong case or fail its digest: bump SaveCodec.rulesVersion, then update the PerkType row and recordedRulesVersion in SaveRulesVersionGuardTests.
xctest: 1 failed, 1 passed
```

Checks: `run-unit-tests.py --filter SaveRulesVersionGuardTests` 2 passed;
neighbours SaveResumeTests 11, SaveCodecTests 40, SaveDecodeHardeningTests 49,
SaveFormatValidationTests 9, MaterialVelocitySaveTests 5 passed;
`NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exit 0, no new
warnings. `rulesVersion`, `v5FormatVersion`, `digestVersion` and `Persistence/`
are unchanged. Code review APPROVE (opus), tester PASS. QA skipped: areas
`persistence-core`, tests-only plus `CaseIterable`, no app/visual paths, and
review plus tester give command evidence for every criterion. No showcase
scenario: tests-only goal.

Unverified: the full release suite (merge gate); the guard cannot detect a
swapped private code in `CaveRun.Outcome`, `BeaconRun.Outcome`,
`BeaconRun.DamageSource` or `CastState` (names are pinned, not codes), nor an
unnamed new `RunModifiers` bit; persisted string IDs (spell `blueprintId`,
modifier-queue ids, `biomeName`) are not pinned. Follow-ups, not done: stale
comments "sorted by description" (`PerkType`), "rulesVersion is now 10"
(`SaveFormatValidationTests`), "never persisted" (`BiomeHazard.swift:5-7`);
the test header over-claims that renaming a number-coded enum case needs a
bump (safe, just stricter).
