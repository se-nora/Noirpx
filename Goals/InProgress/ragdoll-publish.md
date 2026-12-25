---
id: ragdoll-publish
title: Character rig in CaveRun and StreamedRun, published and interpolated
status: inprogress
priority: 9
complexity: 6
track: noita
depends: [witch-pose]
blocked-by: []
areas: [character, ragdoll, rendering]
runner: claude
group: ""
---

## Why

The witch's body becomes live game state: her joints follow the character in cave and streamed runs, are
published each tick and blend between ticks, so `ragdoll-render-layer` can replace the flat player block with a
moving character (PLAN.md pillar 6, readable and atmospheric presentation). Nothing on screen changes in this
goal.

## Scope

Decided in refinement: the player block and its hazard contrast marks are not touched here. Their removal is
part of `ragdoll-render-layer`, in the change that first draws the witch, so no merge leaves the player undrawn.

One delivery pass, two module briefs in this order. Type names are suggestions; line numbers are from 2026-12-22,
and the `ragdoll-core` and `witch-pose` APIs are whatever those goals merged.

### 1. Simulation

- A value beside `FixtureCharacter` (for example `WitchBody`) holds the `RagdollBody`, the `witch-pose` motion
  state and a discontinuity counter. Both `CaveRun` and `StreamedRun` own one. None of this state goes into
  `FixtureCharacter`: streamed saves rebuild and compare it (`StreamedRunSaveLimits.validateCharacter`).
- Derive the pose input from the character each tick (movement, grounded before and after, vertical direction,
  levitating, facing). If `witch-pose` landed without a tick-input type or a derivation rule it needs, add it here.
- `CaveRun.advance`: step the rig directly after `character.advance` (CaveRun.swift:886), after the material tick,
  so the later death returns do not skip it.
- `StreamedRun.advance`: the character moves before `world.advance`, which may throw; step the rig after the new
  state is committed, only while alive (StreamedRun.swift:269-315).
- One collision closure per run type. `CaveRun`: `materialForGameplay(at:)` with `blocksCharacter`. `StreamedRun`:
  a non-resident cell is also blocked. Do not reuse `contactMaterial(at:)`, which returns empty there, and do not
  share one closure (`isResident` is false everywhere in a non-streamed world).
- While alive the root follows the 5x9 box: x at the box centre, y at the `witch-rig` standing height minus the
  dip `witch-pose` gives it (0 to 320 Q8). The box stays authoritative for damage, pickups and knockback. Every
  driven joint takes its `witch-pose` target; `hatTip`, `hairTip` and the hem joints are free. After death the
  joints keep the last driven pose (`ragdoll-death-collapse` takes over from there).
- On a facing change, mirror all joints about the root and `place` them (`witch-rig` helper) before driving, so a
  turn adds no joint speed.
- Re-place the body at the idle pose and raise the discontinuity counter wherever the character is replaced (run
  init, `enterSanctuary`, `loadCaveRun`, `restore(from:)`, both `StreamedRun` initialisers) and when the box moves
  farther than one tick allows.
- A rig error never makes `advance` throw or changes the tick's result: re-place the body, raise the counter, and
  record the error where a test can read it.

### 2. Presentation

- New `RenderFrame` field: joints (Q8), facing, hat worn, wand held, discontinuity counter. Copy the joint values:
  keeping the body's own array makes the next rig step allocate.
- Pass it through every `RenderFrameBuilder.make` caller (AppleHost/SnapshotBundle.swift, three sites;
  CaptureComparison/ScenarioRender.swift).
- Blend with `EntityInterpolation`, deciding once for the whole body: snap all joints when the root moved past the
  teleport limit, the counter changed or the run is new; otherwise blend every joint. Calling `blendedPoint` per
  joint with its own limit could blend some joints and snap others.
- Cosmetic state stays out of `sessionDigest`, `stateDigest` and both save codecs (precedent: `kickReadyTick`).
  Document this. No save version change.

### Non-goals

Any drawing, removing the block draws, moving hazard marks, death collapse, detaching pieces, new save fields.

## Acceptance

- Both run types own a rig: a scripted walk, step-up, jump and levitate run gives identical joints on two runs
  with the same seed and input.
- On every living tick, including the tick that enters the sanctuary, the root is at the box-centre x and 0 to
  320 Q8 below the standing height.
- For scripted runs of both types, `sessionDigest`, `stateDigest` and save bytes equal values recorded before the
  change; no file under `Tests/ScenarioFingerprints` changes.
- Captured frames are byte-identical to before, and existing pixel, parity and golden tests pass unmodified.
- In a streamed run a free joint stops at the edge of a non-resident chunk, also at negative coordinates (test).
- Each reset path listed in Scope has a test showing the idle pose and a raised counter.
- A forced rig error leaves the tick's result and digest unchanged and is recorded.
- After death the joints stay fixed and are still published.
- `RenderFrame` carries the joints and flags from every builder caller.
- Blending: at alpha 0.5 every joint is at its midpoint, including a move of 4 cells per tick; at alpha 1 the
  joints are the current tick's; a root move over 32 cells, a counter change or a new run gives the current
  positions at every alpha.
- The `SimBenchmark --snapshot-churn` budgets that `scripts/checks.sh --full` enforces pass without being raised.
  `## Result` records the measured per-tick rig step time and joint publish cost for a walking witch (that
  benchmark builds no `RenderFrame`, and its streamed character stands still).
- No showcase scenario: nothing on screen changes, and `## Result` says so. The walk, step-up and jump scenario
  belongs to `ragdoll-render-layer`.

## Result

Cave and streamed runs each own a `WitchBody` that follows the character once per tick. Every render frame
carries a copy as `RenderFrame.witch`, and `EntityInterpolation` blends it as one body. Nothing draws it: frames
0, 5 and 11 of `jump-buffer-landing` and 0, 15 and 30 of `streamed-fall-then-hazard`, and both videos, are byte
for byte the ones `main` renders. The digests of a scripted run of each type and the cave save bytes equal the
values recorded before the change. The streamed save bytes equal them too once the empty gold section added by
`streamed-run-gold` is taken out; this comparison was made with `main` at 0.441.0.

Visual check: recorded as unverified. A headless Release build showed walking right in both run types and the
sanctuary panel. Its jump check was inconclusive: the position was read more than two seconds after the key was
released, so a rise and landing would have been missed, and the build before the change was not given the same
input. Unit tests and the recorded digests cover a scripted jump, and the `jump-buffer-landing` comparison above
is the only drawn evidence of one.

Not verified: nothing on a physical iPhone. The unit tests, the digest and save comparison, the hosted tests and
the timings below are from before the branch was last rebased onto `main`; delivery reruns
`scripts/checks.sh --full`, including the churn budgets, on the merged tree.

Measured in the release configuration on a MacBook Air (Mac15,12, Apple M3, macOS 27.3.1) while other builds ran
on the same machine: a witch walking back and forth on a flat floor, 200 batches of 1000 ticks or copies. This is
not iPhone evidence.

| Cost | Median | Slowest batch | Allocations | Bytes |
|---|---|---|---|---|
| Rig step, body held by nothing else (streamed runs) | 20.5 us | 37.1 us | 0 | 0 |
| Rig step, a copy of the run held (cave runs) | 20.2 us | 27.0 us | 3 | 1464 |
| Copying the body into a render frame | 0.11 us | 0.12 us | 1 | 184 |

An earlier run of the same two step cases had medians of 27.0 and 26.6 us, and its slowest held-copy batch took
165 us per tick.

No showcase scenario: nothing on screen changes. The walk, step-up and jump scenario belongs to
`ragdoll-render-layer`.

For `ragdoll-render-layer`: a turn mirrors the body about its root within one tick and blends like any other tick,
so near alpha 0.5 her joints lie close to the root's x and she would look squashed for part of that tick. That goal
decides whether a turn should snap instead.
