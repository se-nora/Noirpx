# worldgen-2: Fable verdicts. Recorded only: carry out later.

Judge: Fable, 2027-01-01. Nothing here was carried out in this pass; follow-up `test-suite-apply-judged-batches`.
45 tests: keep 31, duplicate 5, cheaper 5, covered 4. No `duplicate` or `covered` row is proved by a deliberate break
yet; that proof comes before the test is deleted.

## worldgen-2

| test | verdict | covering_test | what_is_lost | change | reason |
|---|---|---|---|---|---|
| SimulationCoreTests.CaveWorldGenTests/testSameSeedIdenticalGrid | keep | - | - | - | Instant same-seed check at the non-fitting 64x48 size on the daily seed. |
| SimulationCoreTests.CaveWorldGenTests/testDifferentSeedDifferentGrid | keep | - | - | - | Instant check that the seed changes the world, and it holds the distinct-seed part of the deleted matrix. |
| SimulationCoreTests.CaveWorldGenTests/testBoundedExtents | keep | - | - | - | Instant coordinate-bounds check. |
| SimulationCoreTests.CaveWorldGenTests/testConnectivity | covered | SimulationCoreTests.CaveWorldGenTests/testConnectivityStillHolds | - | - | The covering test makes the identical call at 80x60 for all five daily seeds, the first being DailyWorld.seed; break: the generator leaves the goal unreachable from the spawn. |
| SimulationCoreTests.CaveWorldGenTests/testStampingAndAdvanceNoCrash | duplicate | SimulationCoreTests.CaveWorldGenTests/testStampedSettlesWithoutCrash | - | - | The two bodies are identical line for line; break: stamp(into:) or an advance of the stamped world throws. |
| SimulationCoreTests.CaveWorldGenTests/testSpawnAndGoalInsideExtents | keep | - | - | - | Instant check that spawn and goal lie inside the extents. |
| SimulationCoreTests.CaveWorldGenTests/testNewMaterialsAppear | keep | - | - | - | Only check that all eight generated materials appear, and it covers the biome presence test. |
| SimulationCoreTests.CaveWorldGenTests/testSafetyMargin | keep | - | - | - | Only check of the hazard-free margin around spawn and goal. |
| SimulationCoreTests.CaveWorldGenTests/testGoldVeinsEmbedded | keep | - | - | - | Distinct gold-vein rule for one cheap world. |
| SimulationCoreTests.CaveWorldGenTests/testGunpowderAdjacentToFlammablePocket | keep | - | - | - | Distinct placement rule for 0.1s. |
| SimulationCoreTests.CaveWorldGenTests/testConnectivityStillHolds | keep | - | - | - | Connectivity on all five daily seeds without the template, and it covers testConnectivity. |
| SimulationCoreTests.CaveWorldGenTests/testStampedSettlesWithoutCrash | keep | - | - | - | Surviving copy of the stamp-and-settle smoke test. |
| SimulationCoreTests.CaveWorldGenTests/testSpawnContractMatrix | cheaper | - | Nothing but the comboCount == 15 guard, which restates the loop bounds. | Add the spawn-height assertion (isHigh) to the loop of testSpawnContractSpotCheck and delete this test. Its other assertions already run on the same 15 results in testSpawnContractSpotCheck and testShaftFootprintExposureStampsSpotCheck. | Since the daily-seed change the matrix and the spot checks iterate the identical five seeds and three sizes, so 24.9s repeats work for one unique assertion. |
| SimulationCoreTests.CaveWorldGenTests/testShaftContractMatrix | duplicate | SimulationCoreTests.CaveWorldGenTests/testShaftFootprintExposureStampsSpotCheck | - | - | Same checkShaftContract on the same 15 worlds; break: the stamp leaves a shaft band cell filled or the exit opens a flank. |
| SimulationCoreTests.CaveWorldGenTests/testShaftDescent32At256x128 | cheaper | - | Nothing: same worlds and the same termination value. | Assert res.term.descent >= 32 for the 256x128 rows inside the loop of testShaftFootprintExposureStampsSpotCheck and delete this test. | The spot check already builds the same five results in every tier, so this generates them again for a one-line assertion. |
| SimulationCoreTests.CaveWorldGenTests/testShaftDescent32At1024x512 | cheaper | - | Nothing: same worlds and the same termination value. | Assert res.term.descent >= 32 for the 1024x512 rows inside the loop of testShaftFootprintExposureStampsSpotCheck and delete this test. | Five full-size worlds are generated twice over only to read a field the spot check already has. |
| SimulationCoreTests.CaveWorldGenTests/testDescentsAreWideAndStayOpen | keep | - | - | - | Only check of descent width, depth and open interior on the daily seeds. |
| SimulationCoreTests.CaveWorldGenTests/testShaftFeasibilityGate | keep | - | - | - | Boundary test of which world sizes may place shafts. |
| SimulationCoreTests.CaveWorldGenTests/testShaftDeterministicReplayAndDigestVersion | keep | - | - | - | Shaft layout determinism and seed sensitivity for 0.1s, and it holds the digest version assert for the deleted duplicate. |
| SimulationCoreTests.CaveWorldGenTests/testFootprintContainmentMatrix | duplicate | SimulationCoreTests.CaveWorldGenTests/testShaftFootprintExposureStampsSpotCheck | - | - | Same checkFootprintContainment on the same 15 worlds; break: the stamp changes a cell outside the template footprint or opens the world border. |
| SimulationCoreTests.CaveWorldGenTests/testNoNewExposureMatrix | duplicate | SimulationCoreTests.CaveWorldGenTests/testShaftFootprintExposureStampsSpotCheck | - | - | Same checkNoNewExposure on the same 15 worlds; break: the stamp leaves a hazard cell with more empty neighbours than before. |
| SimulationCoreTests.CaveWorldGenTests/testDeterminismMatrix | covered | SimulationCoreTests.CaveWorldGenTests/testDeterminismSpotCheck (distinct seeds: SimulationCoreTests.CaveWorldGenTests/testDifferentSeedDifferentGrid) | - | - | The spot check runs the same two equality assertions on the same 15 combinations in every tier; break: generation depends on anything but the seed, or the seed is ignored. |
| SimulationCoreTests.CaveWorldGenTests/testFitsPredicate | keep | - | - | - | Instant boundary test of the template layout predicate. |
| SimulationCoreTests.CaveWorldGenTests/testLooseMaterialStartsSupported | keep | - | - | - | Only check that no loose material starts in mid-air. |
| SimulationCoreTests.CaveWorldGenTests/testLevelFiveGeneratesWithoutOverflow | keep | - | - | - | Regression for an arithmetic overflow, and the only default-tier construction of level 5 at this size. |
| SimulationCoreTests.CaveWorldGenTests/testNonFittingRegression | keep | - | - | - | Stored checksums make it the cross-process determinism anchor of the generator, with two recorded seeds. |
| SimulationCoreTests.CaveWorldGenTests/testMatrixActuallyStamps | duplicate | SimulationCoreTests.CaveWorldGenTests/testShaftFootprintExposureStampsSpotCheck | - | - | Its two spawn equalities are the closing assertions of the covering test on the same 15 worlds; break: generateInspected(stampSpawnTemplate: true) does not stamp the template. |
| SimulationCoreTests.CaveWorldGenTests/testDeterminismSpotCheck | keep | - | - | - | Surviving same-seed determinism check over all sizes, run in every tier. |
| SimulationCoreTests.CaveWorldGenTests/testSpawnContractSpotCheck | keep | - | - | - | Surviving spawn contract check in every tier and the host for the folded assertions. |
| SimulationCoreTests.CaveWorldGenTests/testSpawnRoomDimensions | cheaper | - | Nothing: each assertion still runs on the same inputs. | Move the room-interior-empty loop into testSpawnContractSpotCheck. Assert the layout numbers once per size from CaveSpawnTemplate.layout without generating: room 21x22, body clearances, shaft columns 8 and 16, shaftWidth. Then delete this test. | All but one assertion depend only on the layout, yet the test generates 15 worlds twice over and repeats them per seed. |
| SimulationCoreTests.CaveWorldGenTests/testShaftFootprintExposureStampsSpotCheck | keep | - | - | - | Surviving union of the shaft, footprint, exposure and stamp checks, run in every tier. |
| SimulationCoreTests.CaveWorldGenTests/testSyntheticTermination | keep | - | - | - | Instant unit test of the shaft termination scan on synthetic grids. |
| SimulationCoreTests.CaveWorldGenTests/testBiomeLayerBoundaries | keep | - | - | - | Instant check that the default bands are contiguous and cover the height. |
| SimulationCoreTests.CaveWorldGenTests/testBiomeMaterialPresence | covered | SimulationCoreTests.CaveWorldGenTests/testNewMaterialsAppear | - | - | It only reads total counts of acid, lava and slime over the same five seeds, size and default bands; break: the default bands stop placing any one of those three. |
| SimulationCoreTests.CaveWorldGenTests/testTerrainTiersStayInTheBandsThatListThem | keep | - | - | - | Distinct tier rule on the shared cached worlds. |
| SimulationCoreTests.CaveWorldGenTests/testBandsWithoutTierDensitiesPlaceNoTier | keep | - | - | - | Negative test for bands without tier densities. |
| SimulationCoreTests.CaveWorldGenTests/testFallingTiersStartOnTheGround | keep | - | - | - | Distinct support rule on the shared cached worlds. |
| SimulationCoreTests.CaveWorldGenTests/testFallingTiersStayPutInTheFirstTicks | keep | - | - | - | Only simulated check that generated falling tiers are at rest. |
| SimulationCoreTests.CaveWorldGenTests/testStaticTiersTouchRock | keep | - | - | - | Distinct rule on the shared cached worlds. |
| SimulationCoreTests.CaveWorldGenTests/testRemoveUnsupportedClearsAFloatingStaticTierPiece | keep | - | - | - | Instant unit test of the cleanup pass. |
| SimulationCoreTests.CaveWorldGenTests/testRemoveUnsupportedTurnsAFloatingPieceBesideWaterIntoRock | keep | - | - | - | Instant unit test of the water edge case. |
| SimulationCoreTests.CaveWorldGenTests/testBiomeDeterministicReplay | cheaper | - | Run-level equality and the 60-tick digest at 1024x512 for four of the five daily seeds. | Keep all five seeds at 256x128 and 128x64, and run 1024x512 for DailyWorld.seed only. | Ten full-size runs of 60 ticks are most of the 11.3s, and world equality for those four seeds stays in testDeterminismSpotCheck. |
| SimulationCoreTests.CaveWorldGenTests/testBiomeTransitionBlend | keep | - | - | - | Only check of the band transition multipliers. |
| SimulationCoreTests.CaveWorldGenTests/testBiomeConfigChangeChangesDigest | keep | - | - | - | Only check that the biome config reaches the run digest. |
| SimulationCoreTests.CaveWorldGenTests/testBiomeValidConfigDoesNotTrap | covered | SimulationCoreTests.CaveWorldGenTests/testBiomeDeterministicReplay | - | - | The covering test constructs the same two runs with try (daily seed, default bands, 256x128 and 128x64); break: CaveRun init throws or traps for a valid default config. |
