---
id: witch-rig
title: Witch ragdoll rig data, reference pose and coordinates
status: inprogress
priority: 9
complexity: 3
track: noita
depends: [ragdoll-core]
blocked-by: []
areas: [ragdoll]
runner: claude
group: witch-pose
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): `ragdoll-core` ships the rig type and test rigs only. The
gait (`witch-pose`), the rasteriser (`ragdoll-witch-raster`) and the hat and wand pieces all need one agreed
witch: her joints, their names and their reference pose. The witch data that `ragdoll-core` assigns to
`witch-pose` is this goal.

## Scope

Data and small integer helpers in SimulationCore on the `RagdollRig` type as `ragdoll-core` merged it, wired into
no run.

### Coordinates

Q8, y up, reference pose facing right; facing left mirrors x about the root. The box origin is the bottom centre
of the character box: `(256 * position.x + 640, 256 * position.y)`. Near and far mean the viewer's side, so the
near limbs stay near when she turns.

### Joints (stable order)

| # | Name | x, y | Mode | Rods to earlier joints |
|---|---|---|---|---|
| 0 | root (pelvis) | 0, 960 | driven | |
| 1 | chest (both shoulders) | 0, 1440 | driven | root |
| 2 | head | 16, 1728 | driven | chest |
| 3 | hatBase | 0, 1888 | driven | head |
| 4 | hatFront | 272, 1872 | driven | head, hatBase |
| 5 | hatBack | -272, 1904 | driven | head, hatBase, hatFront |
| 6 | hatTip | -96, 2256 | free | hatBase; soft: hatFront, hatBack |
| 7 | kneeNear | 206, 562 | driven | root |
| 8 | footNear (ankle) | 96, 128 | driven | kneeNear |
| 9 | kneeFar | 111, 525 | driven | root |
| 10 | footFar | -96, 128 | driven | kneeFar |
| 11 | elbowNear | 80, 1160 | driven | chest |
| 12 | handNear | 320, 1248 | driven | elbowNear |
| 13 | wandTip | 528, 1456 | driven | handNear, elbowNear |
| 14 | elbowFar | -96, 1168 | driven | chest |
| 15 | handFar | -32, 920 | driven | elbowFar |
| 16 | hairTip | -224, 1424 | free | head; soft: chest |
| 17 | hemFront | 224, 512 | free | root |
| 18 | hemBack | -256, 512 | free | root; soft: hemFront |

- Rest lengths are measured from these positions. Rods have stiffness 256; soft rods about 4 to 8.
- Bend limits: (root, knee, foot) forward, minimum span 256; (chest, elbow, hand) backward, minimum span 128. A
  wrist limit is not possible in `ragdoll-core`; the `elbowNear` to `wandTip` rod holds the wand.
- Ground radius is the drawn limb radius, below 256; the feet use 128, so soles meet the box bottom. Free joints
  are lighter (higher inverse mass) than the body.
- Tuning: gravity 64, 4 substeps, speed cap 4096, damping 4 (gravity matches the character's; terminal speed
  comes out near the character's 768 Q8 per tick).
- Hat pieces use joints 3 to 6 and the wand uses `handNear` and `wandTip`; on the witch rig they stay joints. The
  wand butt, boots and skirt outline are not joints.

### Helpers

The box origin from a character position, rig to world positions, and mirroring a whole pose for a facing into a
caller-owned buffer. A facing change is applied by mirroring every position about the root and `place`, so no
joint picks up speed from turning.

## Non-goals

Gait, tick input, motion state, wiring into a run, drawing, changes to `ragdoll-core`.

## Acceptance

- The rig builds and `RagdollBody` accepts the reference pose in both facings; a test fixes names and order.
- Every reference joint is inside the 5x9 box (x -640 to 640, y 0 to 2304) and each foot's y equals its ground
  radius.
- Mirroring twice returns the original pose, and every rod keeps its length when mirrored.
- Released from the reference pose onto flat ground, with and without an impulse, in both facings, the body comes
  to rest with no joint inside terrain; `## Result` records the ticks taken.
- In free fall the root's terminal speed is within 32 Q8 per tick of 768.
- No floats. No change to digests, saves or `Tests/ScenarioFingerprints`; no showcase scenario because nothing is
  wired, and `## Result` says so.

## Result

`WitchRig` in SimulationCore holds the witch's 19 joints, 26 rods, 4 bend limits, reference pose, tuning and the
box-origin, world-position and facing-mirror helpers. No run uses it. `docs/interfaces/ragdoll.md` describes it.
There is no showcase scenario because nothing is wired.

Values: soft rod stiffness 8, inverse mass 1 (driven) and 4 (free), ground radii from the planned limb widths (feet
128; they may not match the final drawing), iterations 8, friction 32, gravity 64, 4 substeps, damping 4, speed cap 4096. Terminal root speed is
772 Q8 per tick (measured facing right).

Ticks to rest on flat ground, released from the reference pose:

| Facing | No impulse | Impulse (768, 768) |
|---|---|---|
| right | 62 | 129 |
| left | 62 | 224 |

In the throws the four free joints (`hatTip`, `hairTip`, `hemFront`, `hemBack`) start still, because release gives
the impulse only to driven joints.

Unverified: the look of the witch (nothing draws her), the step cost of this rig, rest for any throw, anchor or
terrain other than these four flat-ground cases, and the documented turn sequence (mirror, `place`, `drive`) run end
to end on a body; only the mirroring is tested. The helpers do not allocate only when the caller's buffer is
uniquely owned.

QA skipped: the change touches no app, presentation, input, asset or Metal path, and the code review (APPROVE) and
the tester (PASS, with command results) cover the acceptance criteria.
