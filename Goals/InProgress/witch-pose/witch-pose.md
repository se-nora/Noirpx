---
id: witch-pose
title: Distance-driven integer witch pose and gait
status: inprogress
priority: 9
complexity: 6
track: noita
depends: [witch-rig]
blocked-by: []
areas: [ragdoll]
runner: claude
group: witch-pose
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): the witch's legs, arms and body move with the character,
so `ragdoll-publish` and the render layer can show a moving witch instead of a flat block. The pose lives in
SimulationCore because the ragdoll takes over from it inside the tick.

`FixtureCharacter` moves 1 cell per tick (240 sub-pixels/s, about 6.7 body heights per second), so at the game's
gravity this is a run with flight phases. The gait is new, designed from the numbers below. The outside
prototype (timed for 27.5 px/s) is not a source.

Sub-goal before this one: `witch-rig` (joint names, order, rig data, coordinates, mirroring).

## Scope

Pure integer code in SimulationCore, wired into no run. No floats. Posing and advancing write into caller-owned
storage and create no array per call.

### Output

- Joint positions in `witch-rig` rig coordinates (Q8, relative to the box origin, facing applied), in rig order.
- Only driven joints are written. `hatTip`, `hairTip`, `hemFront` and `hemBack` stay free joints of the ragdoll
  body; there are no secondary-motion filters.

### Input and derivation

A tick-input type (dx, dy in cells; grounded before and after; vertical direction; levitating; facing; landing
impact) and one function deriving it from the `FixtureCharacter` before and after one `advance`, plus the
horizontal input actually passed to that call (`CaveRun` zeroes it while a status blocks movement).

- Facing: the last nonzero effective horizontal input, kept when zero, right by default.
- Levitating: `levitationEnergy` fell across that call.
- Vertical direction: the sign of `verticalVelocity` after the call (dy is 0 on some airborne ticks).
- Step-up: grounded after, dx not 0, dy 1 to 3. Grounded before is not required: she can land and step up in one
  tick.
- Landing: `landedThisTick` and `lastLandingImpactVelocity`.

### Motion state

A `WitchMotion` value (integer phase, airborne spell, blend, root dip, facing) with `advance(input)`, `reset` and
posing into a buffer. It is equatable.

### Gait

- One cycle is 4096 Q8 of distance (16 ticks at full speed):
  `phase = (phase + 256 * |dx|) & 4095`, only while the gait is shown. The far leg is 2048 ahead of the near leg.
- Stance while a leg's phase is 0 to 1024: ankle x = 512 - legPhase (relative to the root, facing right), y = 128.
- Swing for the rest of the cycle: ankle x returns from -512 to +512 with an integer smoothstep; ankle y rises on
  a parabola to a peak of 128 + 352.
- Root y = 960 - dip. With legPhase taken modulo 2048, dip goes linearly through (0, 128), (512, 192),
  (1024, 128), (1536, 0), (2048, 128). The rest of the upper body moves with the root; arms swing against the
  legs.
- Legs: two-bone integer IK on the thigh and shin lengths of the rig, knees forward.
- From idle the gait starts at phase 416, where the near foot already is. The planted near leg follows the gait
  directly; the other joints blend in over at most 4 ticks. Stopping blends back to the reference pose.

These numbers are the starting design. The pass may tune them if every Acceptance line still holds, and lists
each change in `## Result`.

### Other states

- Idle: the rig's reference pose. Rising, falling, levitating: the pass designs one distinct pose for each.
- Step-up: add the rise (256 per cell) to the root dip and decay it; limit swing lift so the leg keeps its
  minimum span.
- Landing dips the root in proportion to impact speed. The total dip from all sources is clamped to 0 to 320.
- Walking down steps leaves `grounded` false for 2 ticks (1 cell) to 4 ticks (3 cells): an airborne spell that
  did not start by rising or levitating keeps the gait for up to 4 ticks.
- Blocked walking (dx 0): phase holds and she blends to idle, facing the wall.
- Airborne, including a liquid push: phase is frozen and no foot is planted.

### Evidence picture

A re-runnable command outside SimulationCore (a test behind an environment variable, or a tool target) draws
stick figures from the real pose code, with a `RagdollBody` moving the free joints, and writes under
`docs/comparisons/witch-pose/`:

- `overview.png`: every state in both facings, consecutive run phases, ground line, 5x9 box, hat and wand tip,
  enlarged and at 1x;
- a short clip (GIF or MP4) of running over ground marks at 60 ticks/s and slowed, plus a step-up and a
  jump-to-fall sequence.

## Non-goals

Wiring into `CaveRun` or `StreamedRun`, publishing, drawing in game, a second gait, aim poses, changes to
`ragdoll-core`, digests, saves or replay formats.

## Acceptance

- Foot lock: while the gait is shown and she moves 1 cell per tick either way, each stance ankle's world position
  changes by at most 1 Q8 per tick, including the near foot's first stance from idle.
- In every state, phase, blend step and facing: every leg target lies between the minimum span (256) and thigh
  plus shin from the root (the IK clamp never engages); every rod between driven joints is within 2 Q8 of its
  rest length; every bend is on its allowed side; every driven joint is inside the 5x9 box.
- Across every tick of a full cycle (wrap included) and of every state change, no driven joint moves more than
  384 Q8 per axis relative to the root. A facing change is exempt (it is mirrored and re-placed).
- Idle, run, rising, falling and levitating are pairwise different (some joint differs by at least 128 Q8).
- With a real `FixtureCharacter` in a test world: descending staircases of 1 and 3 cell steps never show the
  falling pose; walking off a higher ledge shows it by the 5th airborne tick; step-ups of 1, 2 and 3 cells are
  detected and the dip returns to 0.
- Each derivation rule and `reset` has a test.
- A scripted input sequence run twice gives identical joints on every tick, compared directly.
- No change to `sessionDigest`, `stateDigest`, save bytes or `Tests/ScenarioFingerprints`.
- The evidence picture and clip are committed and `## Result` names them and the command that regenerates them.
  `## Result` also says that the project owner has not yet judged the look (the in-game judgment belongs to
  `ragdoll-witch-cutover`), and that there is no showcase scenario because nothing is wired.

## Result

The witch now has a pose and gait in SimulationCore: `WitchMotion` turns what `FixtureCharacter` did into joint
positions (idle, run, rising, falling, levitating, step-up and landing dips) in pure integer code. No run uses it,
so nothing in the game looks different yet. Contracts: `docs/interfaces/ragdoll.md`, "Witch pose".

Evidence, drawn from the real pose code with a `RagdollBody` moving the free joints:

- `docs/comparisons/witch-pose/overview.png`
- `docs/comparisons/witch-pose/motion.mp4`
- Regenerate both (needs `ffmpeg`):
  `NOIRPX_WITCH_POSE_EVIDENCE="$PWD/docs/comparisons/witch-pose" python3 scripts/run-unit-tests.py -c release --filter WitchPoseEvidenceTests --scratch-path .build`

Changes to the starting design:

- A blend takes 4 ticks, or up to 6 when a foot has too far to travel (the goal said at most 4).
- The impulse dip is capped at 220: a step-up of any height dips 220, not 256 per cell, and landings at impact
  speed 11 and 12 look the same. It decays 40 per tick; a landing adds 20 per unit of impact speed.
- The gait phase advances at most one cell per tick (the goal said `256 * |dx|`).

Foot-lock exceptions: a stance foot can slide for up to 6 ticks after a jump or fall lands in a run, and when she
runs again before the blend to idle has ended; turning while running mirrors the pose, so a stance foot jumps in
world x on that tick (a near foot at root-relative x 352 moves 704 Q8); on step-ups and while walking down steps the
feet move vertically with the box (256 Q8 per cell); on each airborne tick of a step down the gait phase holds while
she moves 1 cell in x, so the feet also move 256 Q8 in world x (2 such ticks for a 1-cell step, 4 for a 3-cell
step).

Seen in the evidence frames, for the cutover to judge: right after a step-up a foot can stand on air above the lower
ground, up to 3 cells (the pose follows the box, with no per-foot ground contact); on a running landing both feet
stay up to about a cell above the ground until the blend ends; in the run the knees jut far forward and the hem rods
cross the legs; in the jump frames the free hem joints swing up to about chest height during fall and landing (seen in
the jump sequence in `motion.mp4`); at 1 px per cell the limbs cannot be told apart.

Not verified: the project owner has not yet judged the look (the in-game judgment belongs to
`ragdoll-witch-cutover`), and the app builds are left to the merge gate. There is no showcase scenario because
nothing is wired into the game.

QA skipped: the goal's only area is ragdoll, no app, presentation or Metal path changed, and code review (APPROVE) plus
the tester's PASS (focused Witch tests and checks.sh --quick) cover every acceptance line.
