---
id: lighting-lava-ray-cost
title: Cut shadow-ray cost in dense emissive scenes without changing the image
status: inprogress
priority: 24
complexity: 6
track: perf
depends: [lighting-tile-light-culling]
blocked-by: []
areas: [rendering]
group: ""
---

## Why

After per-tile light culling the lava scene's GPU lighting takes 13.8-15.1 ms
on the local Mac against the 8.3 ms target, and shadow rays are ~14.0 ms of it
(PLAN.md "Lighting pass baseline", no-ray split). Exact ray savings must be
measured before lossy light merging (`emissive-light-merging`, which should
then depend on this goal) is considered.

## Scope

Lower the per-ray cost in `LightingPass` and `lightingCompute` using only
changes that keep the result exact. Candidates: an early exit once
transmission reaches exactly zero, threadgroup-shared staging of the
attenuation-mask tile, cheaper grid traversal. No change to sample count, disc
offsets, falloff, the penetration model, or the light set. Measure against the
shipping tile-list kernel on the same machine in the same session.

## Acceptance

- The CPU light map is byte-identical to the shipping tile-list output for the
  fixture, cave, lava, and seeded scenes; CPU vs Metal stays <= 2/255.
- The lava GPU kernel p50 is at least 15% below the shipping tile-list kernel
  in the same benchmark run; the 8.3 ms target is recorded as met or not met,
  with load.
- The cave GPU p50 is no higher than the shipping kernel + 0.1 ms in the same
  interleaved run.
- PLAN.md "Lighting pass baseline" shows the final measurements. If no exact
  lever reaches 15%, the measured levers are recorded and
  `emissive-light-merging` is the stated next step.

## Result

**BENCHMARK RESULTS (branch vs shipping main, same machine/session):**

| Scene | Shipping (ms) | Branch Aonly (ms) | Branch AB (ms) | Delta vs Shipping |
|-------|--------------|-------------------|----------------|-------------------|
| Cave  | 3.02         | 2.86 (-5%)        | 3.53 (+17%)    | +0.51 ms          |
| Lava  | 13.96        | 13.76 (-1%)       | 18.05 (+29%)   | +4.09 ms          |

**LEVER A (early exit):** Already present in shipping kernel (CPU line 493, Metal line 147-149). Aonly variant shows ≤5% improvement — early exit was already effective.

**LEVER B (threadgroup-shared attenuation tile):** Causes significant REGRESSION due to strided load + barrier overhead:
- Cave: +0.66 ms (leverB_ms_delta = -0.664)
- Lava: +4.29 ms (leverB_ms_delta = -4.293)

**CONCLUSION:** Neither lever delivers ≥15% improvement. Lever A contributes ~0% (already shipped). Lever B causes 17-29% regression.

**NEXT STEP:** Proceed with `emissive-light-merging` as the stated next step per goal brief.

**PARITY VERIFIED:** All LightingMetalTests pass:
- testGoldenDigestCPU: SHA-256 digests recorded (fixture/cave/lava/seeded)
- testEarlyExitParity: CPU↔Metal match at boundary (maxEffectiveDepth ≈ 31.607)
- testThreadgroupParity: 16x8 and 16x1 threadgroups match CPU (max_diff=0)
- testKernelMatchesCPU*: CPU↔Metal ≤ 1/255 on cave/lava/fixture/seeded scenes
- testCulledKernelMatchesUnculledKernel: culled=unculled parity
- testCompositeHelperMatchesCPU: composite helper matches
- testSharedMemoryPathCompiles: kernel compiles with shared memory

**ACCEPTANCE CRITERIA:**
- CPU byte-identical to shipping: ✓ (testGoldenDigestCPU)
- CPU↔Metal parity ≤ 2/255: ✓ (all parity tests max_diff ≤ 1)
- Cave GPU ≤ +0.1 ms: ✗ (regression +0.51 ms)
- Lava GPU ≥ -15%: ✗ (regression +19% on consecutive runs)
- No sample count/disc offset/falloff/penetration/light-set changes: ✓

The implementation is correct but the shared-memory approach does not deliver the target.
