# Ragdoll Interface

## Overview

A `RagdollBody` is a set of joints held together by rods. It moves by integer Verlet steps and stops at blocked cells. The caller owns the body, steps it once per tick, and answers which cells block it. The body holds no reference to a `Simulation`, uses no random numbers and no clock, and is not `Codable`. The runs use one for [the witch's body](#witch-body-of-a-run), which the renderers draw ([Witch layer](#witch-layer)); it is not part of any digest, snapshot, save or replay.

All positions, distances and speeds are Q8 (256 = 1 cell) with y up. A joint is a point: it collides with the one cell it is in, and its ground radius holds it above the floor it falls onto.

## RagdollRig

The immutable description of a body, checked once at construction. Joints are named in the definitions and addressed by index afterwards, in the order of the `joints` array.

```swift
public struct RagdollRig: Equatable, Sendable {
    public struct JointDefinition { name, referencePosition, inverseMass, groundRadius }
    public struct RodDefinition { from, to, stiffness }
    public struct BendLimitDefinition { upper, middle, lower, direction, minimumSpan }

    public init(joints: [JointDefinition], rods: [RodDefinition],
                bendLimits: [BendLimitDefinition], tuning: RagdollTuning) throws
    public let jointNames: [String]
    public let tuning: RagdollTuning
    public var jointCount: Int { get }
    public func jointIndex(named: String) -> Int?
}
```

- The reference pose is drawn facing right. A rod's rest length is the distance between its joints in that pose.
- `inverseMass` is 1...256: a joint with a higher value gives way more. `groundRadius` is 0...1024. `stiffness` is 1...256, where 256 corrects the whole length error in one solver pass.
- One joint without rods and repeated rods are valid.
- A bend limit keeps `middle` on one side of the line from `upper` to `lower`: `.forward` for a knee, `.backward` for an elbow. Facing left mirrors it. When `upper` and `lower` come closer than `minimumSpan`, they are pushed apart, so the line keeps a direction.
- **Middle rule:** the middle joint of a limit must not be any joint of an earlier limit. Consecutive limits along one chain, (a, b, c) with (b, c, d), are therefore refused in either order. An earlier limit's middle may be an end of a later limit.

### RagdollTuning

| Field | Default | Range |
|---|---|---|
| `gravity` | 64 | 0...4096 Q8 per tick squared, a multiple of `substeps` squared |
| `substeps` | 4 | 1...16 per tick |
| `iterations` | 8 | 1...64 solver passes per sub-step, fewer when a pass changes nothing |
| `damping` | 1 | 0...256, the Q8 fraction of the speed lost per sub-step |
| `friction` | 32 | 0...4096 Q8 per tick |
| `speedCap` | 4096 | `substeps`...4096 Q8 per tick (16 cells) |

### RagdollRigError

| Case | Cause |
|---|---|
| `noJoints` | The rig has no joint |
| `duplicateJointName(name)` | Two joints share a name |
| `invalidInverseMass(joint)`, `invalidGroundRadius(joint)` | Value outside its range |
| `referencePositionOutOfBounds(joint)` | The joint's cell is outside `Simulation.coordinateBounds` |
| `rodJointMissing(rod, name)`, `rodJoinsJointToItself(rod)` | A rod does not join two joints of the rig |
| `rodHasNoLength(rod)` | Both ends are in one place in the reference pose |
| `invalidStiffness(rod)` | Value outside its range |
| `bendLimitJointMissing(bendLimit, name)`, `bendLimitRepeatsJoint(bendLimit)` | A limit does not name three joints of the rig |
| `bendLimitMiddleInEarlierLimit(bendLimit)` | The middle rule; the index is that of the later limit |
| `invalidMinimumSpan(bendLimit)` | Negative span |
| `bendLimitBrokenByReferencePose(bendLimit)` | The reference pose has the middle joint on the wrong side, or the ends in one place or closer than `minimumSpan` |
| `tuningOutOfRange(field)`, `speedCapOutOfRange(value)` | Value outside its range |
| `gravityNotDivisible(gravity)` | Not a multiple of `substeps` squared |
| `gravityTooWeak(gravity)` | Gravity is not 0, and a fall of one tick from a standstill covers at most 8 Q8. A resting body would never notice that its support is gone. A low `speedCap` causes this too |

Integer payloads are indices into the arrays given to `init`.

## RagdollBody

```swift
public struct RagdollBody: Equatable, Sendable {
    public init(rig: RagdollRig, pose: [FixedPoint], facing: RagdollFacing) throws
    public let rig: RagdollRig
    public private(set) var positions: [FixedPoint]   // rig joint order
    public var facing: RagdollFacing                  // applies from the next step
    public private(set) var isResting: Bool
    public var isBuried: Bool { get }                 // any joint is buried
    public mutating func place(_ pose: [FixedPoint], facing: RagdollFacing) throws
    public mutating func drive(joint: Int, to target: FixedPoint) throws
    public mutating func release(from anchorCell: CellPosition, impulse: FixedPoint, tipPerCell: Int32 = 0,
                                 isBlocked: (CellPosition) -> Bool) throws
    public mutating func step(isBlocked: (CellPosition) -> Bool)
}
```

A joint is either driven or free. A driven joint follows its targets and ignores cells. A free joint is moved by gravity and the rods, and stops at blocked cells.

### Calls

- **`init` and `place`** put every joint where the pose says, free and without velocity, and forget all other state. The pose may lie in blocked cells: the next step pushes those joints out. Use `place` for teleports.
- **`drive`** moves the joint to the target at once and keeps it there, through any number of steps, until the next `drive` or `release`. During a step the joint travels from its previous target to the current one, so its rods are pulled smoothly. A second `drive` before the next step replaces the target. The first `drive` of a body without driven joints clears the velocity, rest and buried state of all its joints.
- **`release`** frees every driven joint.
  - Each keeps the motion between its last two targets, plus `impulse` in Q8 per tick, up to the speed cap. A joint that the last step held in place has no motion to keep.
  - `tipPerCell` topples the body about its lowest driven joint. Each driven joint gets `tipPerCell * height / 256` more motion along x, where `height` is how far (Q8) its last target lies above the lowest one. A positive value tips towards positive x. The speed cap holds for the sum.
  - Each is swept from the centre of `anchorCell` straight to its place and stops at the first wall. It also stays back when its rod would lie across a blocked cell; the rods pull it into place in later steps. In open space every joint stays exactly where it was.
  - Joints that were already free are neither moved nor given the impulse. If `place` left one in a wall, the next step pushes it out, possibly through a thin wall.
- **`step`** advances one tick. It cannot fail.
- **`velocity(of:)` and `addVelocity(_:to:restartsRest:)`** (internal) read and add to the motion of a free joint in Q8 per tick. A driven or buried joint reads zero and takes nothing. `addVelocity` holds the sum to the speed cap and moves nothing: the next step moves the joint, under the same collision, rods and cap as ever. With `restartsRest` it restarts the joint's [rest watch](#accuracy-and-rest) and clears `isResting`; a zero vector changes nothing at all.

### Refused calls

A refused call throws and leaves the body unchanged.

| Call | Error, in the order of the checks |
|---|---|
| `init`, `place` | `poseJointCountMismatch(expected, actual)`; `positionOutOfBounds(joint)` for the first joint whose cell is outside `Simulation.coordinateBounds` |
| `drive` | `unknownJoint(index)`; `positionOutOfBounds(joint)` |
| `release` | `noDrivenJoint`; `anchorOutOfBounds(cell)`, without calling `isBlocked`; `anchorBlocked(cell)` |

### Caller duties

- Build `isBlocked` from `Material.blocksCharacter`. The body knows a cell only as blocked or not.
- A caller with a streamed world answers `true` for cells in chunks that are not resident.
- Answers must not change during one call. Between calls they may.
- The body checks world bounds itself: cells outside `Simulation.coordinateBounds` count as blocked, and `isBlocked` is never asked about them.
- Release from an anchor next to the body, and keep the targets of driven joints close to each other. The sweeps and rod checks of a release are not limited by the speed cap: their cost grows with the distance from the anchor and with the current rod lengths.
- A step of a uniquely owned body allocates nothing. Keeping a copy of `positions`, or of the body, makes the next step allocate.

## Witch rig

`WitchRig` holds the data of the witch's ragdoll, so that everything which moves or draws her agrees on her joints, their names and their pose. The [`WitchBody`](#witch-body-of-a-run) of a run is built from it.

```swift
public enum WitchRig {
    public enum Joint: Int, CaseIterable, Sendable   // raw value = index in the rig, in poses and in positions
    public static let rig: RagdollRig
    public static let referencePose: [FixedPoint]    // relative to the box origin, facing right
    public static let drivenJoints: [Joint]
    public static let hatJoints: [Joint]            // hatBase, hatFront, hatBack, hatTip
    static let hatRig: RagdollRig                   // the hat off her head
    public static func boxOrigin(at position: CellPosition) -> FixedPoint
    public static func writePose(_ pose: [FixedPoint], from drawnFacing: RagdollFacing,
                                 to facing: RagdollFacing, into buffer: inout [FixedPoint])
    public static func writeWorldPose(_ pose: [FixedPoint], boxOrigin: FixedPoint,
                                      into buffer: inout [FixedPoint])
}
```

### Coordinates

The box origin is the bottom centre of the 7 by 16 character box: `(256 * position.x + 896, 256 * position.y)`. The reference pose is Q8 relative to it, with y up, facing right. The rows of the rig and the pose tables describe a figure 9 cells tall (2304 units); `WitchRig.scaled` turns them into Q8 of the box, times 16/9, rounded to the nearest. Facing left mirrors x about the root. Near and far mean the viewer's side, so the near limbs stay near when she turns.

### Joints

Driven joints follow a pose while she lives; the free ones hang from them. Free joints are lighter (inverse mass 4, driven joints 1). The feet use a ground radius of 228, so their soles meet the bottom of the box. The radii of `root`, `chest` and `head` are above 256, so a raise at once can carry one of their rods over a floating cell ([Collision](#collision)).

| # | Name | x, y | Mode | Ground radius |
|---|---|---|---|---|
| 0 | `root` (pelvis) | 0, 1707 | driven | 370 |
| 1 | `chest` (both shoulders) | 0, 2560 | driven | 327 |
| 2 | `head` | 28, 3072 | driven | 384 |
| 3 | `hatBase` | 0, 3356 | driven | 199 |
| 4 | `hatFront` | 484, 3328 | driven | 85 |
| 5 | `hatBack` | -484, 3385 | driven | 85 |
| 6 | `hatTip` | -171, 4011 | free | 85 |
| 7 | `kneeNear` | 366, 999 | driven | 156 |
| 8 | `footNear` (ankle) | 171, 228 | driven | 228 |
| 9 | `kneeFar` | 197, 933 | driven | 156 |
| 10 | `footFar` | -171, 228 | driven | 228 |
| 11 | `elbowNear` | 142, 2062 | driven | 142 |
| 12 | `handNear` | 569, 2219 | driven | 142 |
| 13 | `wandTip` | 711, 2722 | driven | 85 |
| 14 | `elbowFar` | -171, 2076 | driven | 142 |
| 15 | `handFar` | -57, 1636 | driven | 142 |
| 16 | `hairTip` | -398, 2532 | free | 142 |
| 17 | `hemFront` | 398, 910 | free | 85 |
| 18 | `hemBack` | -455, 910 | free | 85 |

- **Rods:** 22 rigid rods (stiffness 256) make the body, hat, limbs and wand, and 4 soft rods (stiffness 8, first in rig order) hold `hatTip` from `hatFront` and `hatBack`, `hairTip` from `chest`, and `hemFront` from `hemBack`.
- **Bend limits:** both knees bend forward (minimum span 455) and both elbows backward (minimum span 228); the `elbowNear` to `wandTip` rod holds the wand, as the wrist has no limit.
- **Tuning:** gravity 64, 4 sub-steps, 8 iterations, damping 4, friction 32, speed cap 4096. Terminal fall speed is 772 Q8 per tick.
- **Hat rig:** `hatRig` holds the four `hatJoints` alone, all free, with the reference positions, inverse masses, ground radii and tuning they have on her. A rod joins every two of them: the three between `hatBase`, `hatFront` and `hatBack` are rigid, and the three to `hatTip` have stiffness 64. The tip yields under the hat's weight, so that the hat can come to lie still.

### Helpers

The writers fill a buffer of the caller with one position per joint, do not allocate, and stop the program on a pose or buffer of another size.

- `boxOrigin(at:)` is the box origin of a character at `position`.
- `writePose` copies a pose, mirroring x about the pose's own root when the two facings differ. It takes the reference pose as well as `RagdollBody.positions`.
- `writeWorldPose` adds the box origin to a pose that already has its facing. It does not check `Simulation.coordinateBounds`.

To turn a body, call `writePose(body.positions, from: old, to: new, into: &buffer)`, then `body.place(buffer, facing: new)`, then `drive` every joint of `drivenJoints` again: `place` frees all joints and clears their velocity, so no joint picks up speed from turning.

The root of a standing witch is in cell `(position.x + 3, position.y + 6)`, a usable anchor for `release`.

## Witch pose

`WitchMotion` poses the driven joints from what the character did, one tick at a time, in integers only. Neither `advance` nor `writePose` allocates. A run uses it through its [`WitchBody`](#witch-body-of-a-run).

```swift
public struct WitchMotion: Equatable, Sendable {
    public enum State: CaseIterable, Sendable { case idle, run, rising, falling, levitating }
    public private(set) var state: State            // starts idle
    public private(set) var phase: Int              // gait phase, 0 to 4095; starts 400
    public private(set) var facing: RagdollFacing   // starts right
    public internal(set) var impulseDip: Int        // the step-up and landing part of the dip
    public var isBlending: Bool { get }
    public var rootDip: Int { get }                 // 0 to 320, in units of the pose tables
    public init()
    public mutating func reset()
    public mutating func advance(_ input: WitchMotionInput)
    public func writePose(into buffer: inout [FixedPoint])
}
public struct WitchMotionInput: Equatable, Sendable {
    public var dx, dy: Int                  // cells moved across the tick, y up
    public var groundedBefore, groundedAfter: Bool
    public var verticalDirection: Int       // sign of the vertical velocity after the tick
    public var isLevitating: Bool
    public var facing: RagdollFacing?       // nil keeps the facing
    public var landingImpact: Int           // impact speed of a landing on this tick, else 0
    public var stepUpCells: Int { get }
    public init(dx: Int, dy: Int, groundedBefore: Bool, groundedAfter: Bool, verticalDirection: Int,
                isLevitating: Bool, facing: RagdollFacing?, landingImpact: Int)
    public init(before: FixtureCharacter, after: FixtureCharacter, horizontal: Int)
}
```

### Input

`init(before:after:horizontal:)` derives the input from the character on both sides of one `FixtureCharacter.advance`. `horizontal` is the value passed to that call, not the key held, so a status that blocks movement passes 0.

- `facing` is the sign of `horizontal`, or nil for 0, which keeps the last facing.
- `isLevitating` is true when `levitationEnergy` fell across the call.
- `verticalDirection` is the sign of `verticalVelocity`, since `dy` is 0 on some airborne ticks.
- `landingImpact` is `lastLandingImpactVelocity` when `landedThisTick`.
- `stepUpCells` is `dy` when she is grounded after, `dx` is not 0 and `dy` is 1 to 3. She may have landed on the same tick.

### States

- Grounded after the tick: `run` when `dx` is not 0, else `idle`. Blocked walking is idle, facing the wall.
- Airborne: `levitating` when levitating, else `rising` when the vertical velocity is up, else `falling`.
- **Grace:** a spell in the air that starts without either of those two keeps `idle` or `run` for up to 4 ticks, so walking down steps does not show falling. Only levitation or upward velocity ends the grace early.

`idle` is the rig's reference pose. The other states have their own anchors for the root dip, feet and hands; knees, elbows and the wand tip are solved from them.

### Gait

The gait, the dips and the anchors are in units of the pose tables: 144 of them are one cell.

- One cycle is 4096 units of distance, 28.4 cells. The phase advances 144 on each grounded `run` tick (one cell at most, whatever `dx` is) and holds otherwise. A gait that starts from a settled idle sets it to 400, where the near foot already is.
- The far leg is 2048 ahead of the near leg. A leg is in stance while its phase is 0 to 992 and swings for the rest.

### Dip, blend and facing

- The root sits `rootDip` below its reference height of 960: the state's own dip (the gait's 0 to 192, levitating 48) plus `impulseDip`, clamped to 0 to 320.
- `impulseDip` decays by 40 per tick, then gains 144 per cell stepped up and 20 per unit of landing impact speed, and is capped at 220.
- A state change blends the dip, feet and hands over 4 ticks. A foot moves at most 288 units per axis and tick, which holds the blend open for up to 6 ticks. When the gait starts from a settled idle the near foot follows the gait at once.
- `writePose` draws no foot higher than 288 below the root, so a dip never folds a leg past its minimum span.
- `writePose` applies the facing: facing left mirrors x about the root.

### Free joints and call order

`writePose` writes `WitchRig.drivenJoints` relative to the box origin and leaves `hatTip`, `hairTip`, `hemFront` and `hemBack` alone. Those hang from the driven joints in a `RagdollBody`.

1. Once per tick, after `FixtureCharacter.advance`, call `advance`.
2. Call `writePose` into a rig-sized buffer, then `WitchRig.writeWorldPose` into a second one.
3. When `facing` differs from the body's, turn the body first (see [Helpers](#helpers)).
4. `drive` every driven joint and `step`.

After a teleport call `reset()` and place the body anew.

### Foot lock

While the gait is shown and she moves 1 cell per tick either way, a stance ankle's world position changes by at most 2 Q8 per tick, including the near foot's first stance from idle. Exceptions:

- A stance foot can slide for up to 6 ticks after a jump or fall lands in a run, and when she runs again before the blend to idle has ended.
- Turning while running mirrors the pose, so a stance foot jumps in world x on that tick: a near foot at root-relative x 882, the front of its stance, moves 1764 Q8.
- On step-ups and while walking down steps the feet move vertically with the box, 256 Q8 per cell.
- On each airborne tick of a step down the gait phase holds while she moves 1 cell in x, so the feet also move 256 Q8 in world x: 2 such ticks for a 1-cell step, 4 for a 3-cell step.

### Evidence

`docs/comparisons/witch-pose/` holds `overview.png` (every state in both facings and 16 run phases) and `motion.mp4` (run at full and quarter speed, step-ups, a jump). Both need `ffmpeg` to regenerate:

```sh
NOIRPX_WITCH_POSE_EVIDENCE="$PWD/docs/comparisons/witch-pose" \
  python3 scripts/run-unit-tests.py -c release --filter WitchPoseEvidenceTests --scratch-path .build
```

## Witch body of a run

`WitchBody` is the witch's ragdoll in a run: a `RagdollBody` of `WitchRig`, posed by a `WitchMotion` and stepped once per character tick, and released from the pose to [collapse](#death) when she dies. It also owns her hat, on her head or [off it](#hat-off-her-head). `CaveRun` and `StreamedRun` each publish theirs as `witchBody`, and render frames carry a copy of it ([Published form](#published-form)), which the renderers draw ([Witch layer](#witch-layer)).

```swift
public struct WitchBody: Equatable, Sendable {
    public private(set) var discontinuityCount: UInt64
    public private(set) var lastError: RagdollBodyError?
    public private(set) var hat: DetachedPiece  // on her head, or off and on its own
    public var isHatWorn: Bool { get }          // !hat.isFree
    public internal(set) var isWandHeld: Bool   // true; no run changes it
    public static let maximumCollapseSteps = 180
    public private(set) var collapseSteps: Int       // 0 until she collapses
    public private(set) var isCollapseFinished: Bool // nothing moves until the body is placed anew
    public var positions: [FixedPoint] { get }  // world Q8, in WitchRig.Joint order
    public var facing: RagdollFacing { get }
    public init(at position: CellPosition)
    public mutating func place(at position: CellPosition)
    public mutating func advance(before: FixtureCharacter, after: FixtureCharacter, horizontal: Int,
                                 isBlocked: (CellPosition) -> Bool)
}
```

### What of her moves material

Of her body, only the character box moves or removes material: through the [body splash](character.md#body-splash), through gold pickup, which removes the gold cells within reach of the box ([`CaveRun`](cave-world-and-cave-run.md#tick-order-and-outcome-checks), step 2; [`StreamedRun`](world-streaming.md#streamed-run-in-the-app)), and, in `CaveRun`, through the [contact impulse](rigid-bodies.md#character-contact-impulse-enqueued-by-caverun-for-next-tick) on rigid bodies. Her ragdoll, hat and wand are cosmetic: they read the world and move nothing in it. Blasts push her loose parts and take off her hat; currents push only her loose parts. Kicks, digging, the flask, spells, blasts, creatures and rigid bodies move material by their own rules.

The body is session state, in no snapshot, digest, save or replay, and nothing it does changes a tick result, draws a random number or throws. A run made by a save load or a restore starts with a new body.

### Tick position

Each run advances its body in one place, right after the character has moved, with the character on both sides of the move and the horizontal input the move was given.

- `CaveRun`: directly after `FixtureCharacter.advance`. A status that blocks movement passes 0. A cell blocks a joint when its `materialForGameplay` has `blocksCharacter`.
- `StreamedRun`: after the step is committed, so a tick that throws leaves the body as it was. A cell in a chunk that is not resident blocks as well.

The hat steps right after the body ([Coming off](#coming-off)), and the [response to blasts and currents](#blasts-and-currents) comes after the hat.

A tick of a completed level does not advance the character and does not step the body. A tick of a dead run steps the [collapse](#death) instead: `CaveRun` does nothing else in it, `StreamedRun` does it at the same place in the tick.

### Blasts and currents

The blasts of a tick and the flow of liquid push her loose joints: the tip of her hat and of her hair and both corners of her hem while she lives, every joint once she collapses. The response adds to joint velocities ([`addVelocity`](#calls)) and writes no position, so the joints move from the next step on and a push cannot by itself put one into terrain or stretch a rod. A body that was only placed holds no pose and is not pushed.

- **Blast:** each of the tick's `explosionDamageEvents` with a radius above 0 pushes a joint away from the middle of its centre cell: `blastPush` = 512 Q8 per tick within the radius, fading linearly to nothing at `blastReachPerRadius` = 2 radii, and straight up from the middle itself. Every blast counts, her own too, with no line of sight. The pushes of a tick add up and the speed cap clamps the sum. A push restarts the joint's rest watch. After a blast the corners of her hem can come to rest up to about a cell from where they would otherwise hang, and stay there while she stands.
- **Current:** a joint in a liquid takes the flow of its cell's chunk. On each axis it gains 1/`currentDragDivisor` = 1/4 of the flow per tick, never past the speed of the flow, and a faster joint is not slowed. A current does not restart the rest watch, so a body it cannot move still comes to rest, and one that has held still long enough for the rest test is tested without the current. A current of ordinary strength, a chunk mean near 256 Q8 per tick, drags her hem by more than a cell, but not the tips of her hair and hat: their soft rods hold them within about a fifth of a cell. Still liquid and air push nothing, nor does a chunk of a `StreamedRun` that is not resident.

A turn on the tick after a blast places the joints anew ([`place`](#calls)), which clears the velocity of the free ones and with it the push. A current pushes again on every tick.

### Discontinuity

`place(at:)` puts every joint in the idle pose, facing right and without velocity, raises `discontinuityCount`, clears a collapse, and puts a hat that is off back on her head. A reader that interpolates between two ticks does so only while the count is the same on both. Only whether two counts differ means anything, not by how much.

- `init` places the body, so a new or restored run starts at 1.
- `CaveRun` places it on sanctuary entry, on loading a level, and in the boss arena. The run of the next level starts from a count the previous run never had.
- `advance` places it when the character is not where the body last followed her to, or moved more than 2 cells across or 7 cells along y in the tick. A hat that is off stays off then: only her pose was lost.

A turn is not a discontinuity: the body is mirrored about its root and keeps its count.

### Errors

An error of the ragdoll is kept in `lastError`, and the body is placed anew as `advance` does it: the count rises and a hat that is off stays off. Where the pose does not fit in `Simulation.coordinateBounds` the joints stay where they are.

### Published form

`RenderWitch` (GamePresentation) is the body as a render frame carries it in `RenderFrame.witch`: `joints` (world Q8, in `WitchRig.Joint` order), `facing`, `isHatWorn`, `isWandHeld`, `discontinuityCount` and `freeHat`. Its joints are a copy with their own storage. A frame that shared the body's array would make the next step copy it, because the renderer holds the last frames while the run steps on.

`EntityInterpolation.blendedWitch` blends two of them. It decides once for the whole body: every joint is blended, rounded half away from zero, or every joint is the current one. She snaps to the current joints without a previous witch, when the count differs, and when the root moved more than 32 cells on an axis. A limb's own distance does not matter. Facing and the two flags are always the current ones. A turn blends like any other tick, so halfway through it the mirrored joints lie close to the root's x.

`freeHat` is a `RenderFreeHat` while the hat is off, and nil while she wears it: `joints` (world Q8, in `WitchRig.hatJoints` order, a copy of their own too), `facing` and the hat's own `discontinuityCount`. `blendedWitch` decides it with her:

- When she snaps, the hat is the current one.
- Off in both frames with the same count, it moves along its flight.
- In the frame it comes off, it moves from the hat joints of the previous frame's witch.
- Off in both frames with another count, it was put back and came off again in between: it is the current one.
- Back on her head, it is drawn there at once. No frame shows it between the ground and her head.

## Hat off her head

A blast that reaches the witch blows her hat off. The hat flies, collides, comes to lie on the ground, and returns to her head when she touches it, after a time, or when she changes place.

`DetachedPiece` holds the rules for any part of her that can come off. The hat is one `DetachedPieceDefinition`: a rig, and the `WitchRig` joint each of its joints starts from.

```swift
public struct DetachedPiece: Equatable, Sendable {
    public private(set) var isFree: Bool
    public private(set) var ticksFree: Int              // steps since it came off, 0 while worn
    public private(set) var facing: RagdollFacing       // hers when it came off
    public private(set) var discontinuityCount: UInt64  // raised when it comes off and when it returns
    public var positions: [FixedPoint] { get }          // world Q8; meaningful only while isFree
}
struct DetachedPieceDefinition: Equatable, Sendable {
    let rig: RagdollRig
    let sourceJoints: [WitchRig.Joint]
    static let hat: DetachedPieceDefinition             // WitchRig.hatRig, WitchRig.hatJoints
}
enum DetachedPieceCell { case open, blocked, unavailable }
```

**Cosmetic.** The hat only reads the world and the character. It is in no snapshot, digest, save or replay. It protects her from nothing, pushes nothing, and neither burns nor floats. Two runs that differ only in the hat have equal digests and saves on every tick. It uses integers only, no random number and no clock; it never throws, and its step allocates nothing.

### Coming off

Both runs call `WitchBody.advanceHat` right after the body's step, with the `explosionDamageEvents` of the tick's `Simulation`. It steps a hat that is off, and then the first blast that reaches her takes off a worn one.

- **Reach:** `CreatureTick.blastReachesBody`: the blast's centre is within its radius of the nearest cell of her box, the box after the tick's move. A blast at the edge of its reach misses when she steps away on that tick.
- **Which blasts:** every one, her own included, whether or not it hurts her. A `CaveRun` perk against explosions keeps her health, not her hat. No other hit takes it off.
- **Flight:** 384 Q8 per tick up and 320 across, away from the column of the blast's centre. With the centre in her middle column it flies backwards. It takes over none of her motion.
- **Start:** it is released from the highest open cell in the middle column of her box. With no such cell, or with a joint out of bounds, it stays on.

While the hat is off, another blast neither pushes it nor restarts its time.

### Off her head

The hat moves as a free `RagdollBody` ([Collision](#collision), [Accuracy and rest](#accuracy-and-rest)). Cells whose `materialForGameplay` has `blocksCharacter` stop it, and it falls on when the ground under it goes. Rest is not guaranteed on rough ground, and nothing waits for it.

### Return

| Condition | Meaning |
|---|---|
| Touch | One of its joints is in a cell of her box, from the 30th tick off. Until then it can fly through her. |
| Time | The 1800th tick off. |
| Unavailable cell | Its step asks for a cell outside the level in a `CaveRun`, or outside the simulated region or in a chunk that is not resident in a `StreamedRun`. |
| Sanctuary | A `CaveRun` enters its sanctuary, or her camera centre enters the interior of a sanctuary room in a `StreamedRun`. |
| Change of place | `place(at:)`: a level is loaded, or she is put into the boss arena. |
| New body | A new run, a restart, the next level, a save load or a restore starts with the hat on. |

The next blast takes it off again, also in the tick of its return and inside a sanctuary.

### Death

A dead witch collapses: her ragdoll is released from the pose she died in, falls and comes to lie. The tick that kills her still poses the body, and a lethal blast takes her hat off in it. The next tick is the first step of the collapse.

```swift
// CaveRun and StreamedRun
public mutating func advanceCollapse()       // nothing before death, or once finished
public var isCollapseFinished: Bool { get }  // witchBody.isCollapseFinished
```

`advance` of a dead run steps the collapse. `advanceCollapse()` is the collapse step without blasts and currents, for a host that does not advance a dead run: it is the whole step of a dead `CaveRun`, while `advance` of a dead `StreamedRun` also applies the tick's blasts and currents. Call one of the two per tick, not both. `advanceCollapse()` changes nothing of a run but `witchBody`.

- **Release:** the first step frees the driven joints, once. They keep the motion of her last tick, whatever killed her, plus a tip backwards of `WitchBody.collapseTipPerCell` = 24 Q8 per tick for each cell of height ([`release`](#calls)), so that she falls over when she dies standing still. The anchor is the root's cell, or the highest open cell in the middle column of her box when the root is in a blocked one.
- **Collision:** as for the living body, against the cells as they are on that step. A cell in a chunk that is not resident blocks. In a dead `CaveRun` the cells no longer change; the streamed world goes on, and she reacts to it until the collapse is finished.
- **Hat and wand:** a worn hat and the wand stay with her. A hat that is off is stepped along with her, and nothing returns it: not her touch, not time, not a cell outside the simulated region. While she lives, a hat in a `StreamedRun` returns to her head on such a cell; after death it collides with every resident chunk, and a chunk that is not resident blocks it. No blast pushes the hat or takes it off.
- **Blasts and currents:** in a streamed world tick, they [push her collapsing body](#blasts-and-currents), after the release and before the step. A dead `CaveRun` applies neither. A push of the tick that killed her carries into the release.
- **Finish:** the first step after which one of these holds is the last one. Body and hat then stay as they are, a hat in the air too, until the body is placed anew.

| Condition | Meaning |
|---|---|
| Rest | The body `isResting`. |
| Buried | The body `isBuried`: any one joint is trapped. A covered tip of her hair or hat is enough, and ends the collapse on its first step with her nearly upright. |
| No pose | The body was only placed and never posed, or no cell is open to release it from. It does not move. |
| Out of the world | The root's cell is below the lowest row of the level, or of the streamed world. |
| Limit | `maximumCollapseSteps` = 180 steps. |

The collapse is as cosmetic as the living body: it changes no rule, tick result, digest or save. It uses integers only, no random number and no clock, and two runs with equal ticks collapse alike. A step allocates nothing while the body is uniquely held.

### Publish and draw

`RenderWitch.freeHat` carries the hat into the frame ([Published form](#published-form)), `WitchRasterizer.rasterizeHat` draws its picture ([Witch picture](#witch-picture)), and `WitchLayer` places it, takes away what is in front of it, and draws it over her ([Witch layer](#witch-layer)). The CPU and the Metal renderer show the same picture.

## Witch picture

`WitchRasterizer` (GamePresentation) turns the fields of a `RenderWitch` into a picture with 4 sub-pixels per cell. It reads nothing else, uses integers only, and has no random numbers and no clock: equal arguments give equal bytes in every build.

```swift
public struct WitchRasterizer: Sendable {
    public static let width = 96, height = 96, pixelsPerCell = 4
    public static let byteCount = width * height * 4
    public static let emptyAlpha: UInt8 = 0, glowAlpha: UInt8 = 128, litAlpha: UInt8 = 255
    public init()
    public mutating func rasterize(joints: [FixedPoint], facing: RagdollFacing,
                                   isHatWorn: Bool, isWandHeld: Bool,
                                   into pixels: inout [UInt8]) -> CellPosition
    public mutating func rasterizeHat(joints: [FixedPoint], facing: RagdollFacing,
                                      into pixels: inout [UInt8]) -> CellPosition
}
```

- **Input:** one world position per `WitchRig.Joint`, already mirrored for the facing, as `RenderWitch.joints` holds them. The hat joints are ignored without the hat, `wandTip` without the wand. The call stops the program when `joints` or `pixels` has another size.
- **Hat alone:** `rasterizeHat` draws the hat that is off her head, from its joints in `WitchRig.hatJoints` order, with the shape, colours and outline it has on her. Buffer, origin, alpha, clipping and allocation are as below, with the cell of `hatBase` in place of the root's; joints that lie on each other fall back to upright.
- **Buffer:** RGBA, row by row, row 0 on top. Every byte is overwritten; an empty pixel is four zeros.
- **Origin:** the returned cell is the lower left of the 24 by 24 cells the picture covers, 12 cells left of and below the root's cell. Pixel (column, row) covers a quarter cell from x `origin.x + column / 4` and y `origin.y + (95 - row) / 4`. Moving every joint by whole cells changes only the origin.
- **Alpha is a class mark, not opacity:** 0 is empty, 128 is glow and 255 is lit. A glow pixel is drawn fully opaque with its RGB as stored. Never blend with this alpha.
- **Glow:** a held wand puts a block of 5 by 5 glow pixels, and no others, around the pixel of `wandTip`. That pixel lies in the floored cell of the joint.
- **Clipping:** every unstretched pose fits. Parts outside the picture are cut off, joints anywhere in `Int32` are accepted, and joints that lie on each other fall back to the direction of the torso, or to upright.
- **Floor:** the figure has an outline of 1 sub-pixel. Standing, its lowest row is the one directly above the box bottom. When she lies, the picture reaches into the floor, outline included: 3 sub-pixels in the hand-written pose on her back, at most 2 where she rests after a collapse. This overlap is accepted: a raised picture would not sit on her joints.
- **Allocation:** a call allocates nothing while the rasteriser and the pixel array are each uniquely held. Copying the `WitchRasterizer`, or keeping a copy of the pixel array, makes the next call allocate through copy-on-write. Keep one `var` of each and pass the array `inout`.

## Witch layer

The player is drawn as the witch picture of her run's body. `RenderFrame.drawnWitch(previous:alpha:)` is the source of the drawn joints of a frame: the frame's `witch`, blended from the previous frame's by [`EntityInterpolation.blendedWitch`](#published-form), or an idle witch facing right at `RenderFrame.playerPosition` when the frame publishes none. Any other reader of the drawn joints takes them from `drawnWitch` as well, so that it moves with her picture.

`WitchLayer` (GamePresentation) is that picture placed on the cell grid, with everything in front of her resolved into it. A [hat off her head](#hat-off-her-head) has a second picture of the same kind:

```swift
public struct WitchLayer: Sendable {
    public static let texelBias: Float = 1.0 / 128
    public var pixels: [UInt8] { get }          // WitchRasterizer.byteCount, row 0 on top
    public var column: Int { get }              // grid cell of the top left corner,
    public var row: Int { get }                 // may lie outside the grid
    public private(set) var isHatDrawn: Bool    // the last draw had a hat off her head
    public var hatPixels: [UInt8] { get }       // the same three for the hat's picture,
    public var hatColumn: Int { get }           // meaningless while isHatDrawn is false
    public var hatRow: Int { get }
    public init()
    public mutating func draw(_ witch: RenderWitch, cameraX: Int, cameraY: Int, columns: Int, rows: Int)
    public mutating func hide(column: Int, row: Int)
    public mutating func hideHazardMarks(in snapshot: SimulationSnapshot, player: CellPosition)
    public mutating func applyDynamicLayers(_ layers: [LayerOutput])
    public mutating func applyFlash(_ coverage: BlastFlashCoverage?)
    public mutating func hideExitDashes(boundaryRow: Int?, tick: UInt64)
    public func composite(onto image: inout [UInt8], width: Int, height: Int, lightMap: [UInt8], ambient: Float)
}
```

- **Draw order:** she is over the materials. Hazard marks, projectiles, debris, particles, creatures, the boss, pickups, the blast flash, the exit marker and the HUD are in front of her. A creature covers her only where its [figure](creatures.md#figure) is painted, so she shows between its limbs. Hazard marks stay whole cells on the cells of her box and beside it, placed from `playerPosition`, which is never interpolated.
- **Hat off her head:** its picture is right in front of hers. Every call treats both alike, so what covers her covers the hat, and a picture partly or fully outside the grid is clipped.
- **Resolving what is in front:** a picture is aligned to whole cells, so each texel belongs to one cell. An opaque cell in front empties its 16 texels and the cell picture shows through. A translucent particle or the flash is blended onto its colour with the integer formula the cells use, and the texel keeps its class alpha.
- **Call order:** the draw order of the cells: `draw`, `hideHazardMarks`, `applyDynamicLayers`, `applyFlash`, `hideExitDashes`, then `composite`. An emptied texel stays empty until the next `draw`.
- **Output:** `composite` draws her and then the hat over the upscaled scene, lit from the light map read bilinearly; a glow texel gets at least `LightingPass.selfLightFloor`. `texelBias` settles which texel a pixel centre on a texel edge takes, on the CPU and in the shader.
- **Paths:** the Metal renderer uploads `pixels`, and `hatPixels` while `isHatDrawn`, and draws them in its fragment shader ([host-and-input.md](host-and-input.md#renderframe-actual-fields)). `FixturePixels.rasterize(snapshot:viewport:character:witch:frame:)` with a character and `rasterizeFromRenderFrame` return the resolved layer beside the cell pixels, `RenderGraph.image` returns the finished picture, and the capture tool composites the layer after its upscale. `RenderGraph.composite` is one pixel per cell and does not hold her.
- **Allocation:** the buffers are reused. Keep one `var`: a copy alive during the next `draw` makes it allocate.

### Wand light

The tip of the wand in her hand is a light source (`Sources/GamePresentation/WandLight.swift`). It is presentation only: the simulation never reads it.

```swift
extension RenderWitch {
    var wandTipCell: CellPosition? { get }     // nil while she holds no wand
}
extension RenderLightSource {
    static let wandLightId: UInt64 = 2
    static let wandLightColor: SIMD3<Float>
    static let wandLightIntensity: Float
    static let wandLightRadius: Float
    static func wandLight(of witch: RenderWitch) -> RenderLightSource?
}
extension RenderFrame {
    public func drawnLightSources(previous: RenderFrame?, alpha: Float) -> [RenderLightSource]
}
```

- **Light:** id 2, type `.player`, colour (0.2, 0.55, 1.0), intensity 0.4, radius 8, casting shadows with the default softness. Its falloff reaches zero at twice the radius, 16 cells. Id 0 is the player light, 1 the ambient light, and emissive cells start at 1000.
- **Position:** `wandTipCell`, the `wandTip` joint floored to a whole cell, below zero too. It is the cell the centre of the drawn glow lies in.
- **Without a wand:** a wand that is not held gives no light. A frame built without a witch has the light of the idle witch drawn at `playerPosition`.
- **Between ticks:** `RenderFrame.lightSources` holds the light at the tick's tip. `drawnLightSources` moves it to the tip of the witch that `drawnWitch(previous:alpha:)` returns for the same arguments and leaves every other light at the tick. Host code that draws lights uses `drawnLightSources`, with the pair and alpha it draws her with; `RenderGraph.execute` does the same through `EntityInterpolation.blend`.

## Collision

- Free joints move only through sweeps that visit every cell on the way, so no speed and no rod correction carries one through a wall. Two blocked cells that touch at a corner leave no gap, neither for a joint nor for a rod.
- A joint that hits a wall slides along it. A falling joint stops at its ground radius above a blocked cell below it.
- A free joint can be closer to the floor than its ground radius: it came in sideways over a column edge, was placed there, or was left at the anchor by a release. It sinks no further. Once it has held still for 30 ticks (within 16 Q8 per axis), each step raises it by up to 8 Q8, without adding velocity, until it is at its ground radius. The raise stops at a ceiling and is refused where it would lay a clear rod across a blocked cell. A joint on the move is not raised: that would kick it at every column edge, and the body might never rest.
- On level ground these raises have no limit, so a joint that holds still on a flat floor gets to its ground radius, whatever happened to it before; only a ceiling or a rod ends the raise early. Ground is level where neither neighbouring column is lower: both have a blocked cell at the height of the ground cell under the joint, as part of the floor or of a wall.
- Anywhere else, on a pillar or in the last column before a drop, the raises lift a joint by at most its ground radius in all. That count starts anew after `init`, `place`, `release`, the first `drive` of a free body, and when a resting body wakes. A joint on the lip of a column can slip back after every raise. **Once its raises are used up it stays below its ground radius there**, so that the body can rest.
- Release and push-out raise the joints they move to their ground radius at once, as far as the ceiling allows.
- A move that would lay a clear rod across a blocked cell is refused, so a rod comes to rest on a post. This holds for joints moving less than 1 cell per tick. **Faster rods may skip a floating cell.** So may the raise at once by a release or a push-out with a `groundRadius` of 256 or more. Keep the radius below 256 where that matters; the witch's root, chest and head do not.
- A rod that already lies across a blocked cell, for example because a driven joint pulled it there, does not hold its joints back until it is clear again.

### Push-out

When a cell closes on a free joint, the next step moves the joint to the nearest free cell at most 4 cells away (distance between cell positions). Equally near cells are tried from the highest down, then from left to right. The joint enters the cell at its nearest point and loses its velocity. Rods are ignored, and the way out can cross a thin wall.

With no free cell in reach the joint is buried: it keeps its position, `isBuried` is true, and the other joints move on around it. It resumes without velocity once its cell, or one in reach, is free.

## Accuracy and rest

- Without contact, a default-tuned figure 9 cells tall keeps its rods within 16 Q8 of their rest length once it hangs still, and its knees and elbows within 16 Q8 of the allowed side on every tick.
- Friction runs after the rods are solved, so on a floor it can leave rods and bend limits off. At default friction, its own contribution is estimated at roughly 64 Q8. This is not a measured bound, and landing impacts may exceed it.
- A body without driven joints whose joints have all held still for 30 ticks, and none of which is still being raised to its ground radius, is tested on every following tick: would a step from zero velocity move every joint by at most 8 Q8 per axis? If so, `isResting` is true and the pose stays exactly the same. The answer depends only on the pose and the cells, so the body wakes in the step after all its support goes. A body that moves less than that per step stays at rest even if it would go on creeping, for example a steeply leaning rod that loses only part of its support.
- Coming to rest within 600 ticks after a throw is tested on a flat floor with a two-joint and a four-joint body, and on rough ground with four throws each of the same four-joint body and an 11-joint figure. It is not guaranteed: of 600 random throws per body and ground, these were still awake after 2000 ticks, when the measurement ended. Never wait for `isResting` without a time limit.

  | Body | Rough ground | Flat floor |
  |---|---|---|
  | Two joints, ground radius 64 | 1 | 0 |
  | Two joints, ground radius 300 | 1 | 0 |
  | Four joints | 0 | 0 |
  | 11-joint figure | 4 | 3 |

- With gravity 0, a still body rests in the air. A buried body can be resting too.

## Determinism

- Equal rigs, calls and cell answers give equal bodies on every tick, and a copy continues like the original.
- The arithmetic is integer only. Joints, rods and bend limits are processed in rig order.
- A scene shifted by whole cells gives exactly shifted positions, in every quadrant.
