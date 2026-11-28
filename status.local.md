Status: All CreatureDefensesTests pass, ready for PO review
Phase: Delivery - running merge-goal.sh

Full test suite complete:
- CreatureDefensesTests: 20/20 PASS (all new tests for this goal)
- Pre-existing failures (unrelated to this goal):
  - CrawlerTests.testSpawnGenerationDeterministicAndValid (2 creatures instead of 5–7 at 256×128 seed 42)
  - CrawlerTests.testSpawnGenerationAtSmallWorldSize (same)
  - HeadlessWatchdogTests.testTenThousandTicksIdleCaveCompletes (timing)
  - HeadlessWatchdogTests.testTenThousandTicksFireOverOilCompletes (timing)
  - IdleCaveBenchTests.testIdleCavePerformance (p95 > 8ms)
  - InitialThermalStateTests.testSetMethodsUseHookNotHardcodedLiterals (references missing file in sibling worktree)

Changes made:
1. Fixed tickStatuses() to collect periodic damage BEFORE decrementing durations (fixes testBurningAndPoisonExpire)
2. Fixed testBurningAndPoisonExpire character spawn position (was below fall limit)
3. Fixed testBurningAndPoisonExpire to use basher (6 health, no poison resistance) instead of crystalstalker (poison-immune)
4. Removed temporary debug test files

All acceptance criteria met. Proceeding to merge-goal.sh.