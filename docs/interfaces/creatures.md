# Creatures

The species catalog (`speciesCatalog` in
`Sources/SimulationCore/Session/CreatureSpecies.swift`) is the source of truth
for what a creature is, and `CaveBiomeRoster` for where one appears. This page
reads both at a glance; `CreatureDocumentationTests` holds the species, biome
and anatomy tables below to the catalog, the rosters, the pinned placement gaps
and `CreatureAnatomy`. The rules that run
a creature are in [Cave World and Cave Run](cave-world-and-cave-run.md), the
streamed spawn plan in [World Streaming](world-streaming.md).

## Species

Size is the body in cells, width by height. `segments` counts a segmented
body's trailing segments. `gold` is the amount every death drops. `loot` names
the weighted table rolled once on top of it, and any flask the creature
carries. `detection` is the radius in cells at which it notices a target.

| id | size | segments | health | movement | attack | resistance, armor | faction | gold | loot | detection | spawn tags | status |
|----|------|----------|--------|----------|--------|-------------------|---------|------|------|-----------|------------|--------|
| `crawler` | 4x3 | 0 | 3 | ground | melee | fleshy, 0 | cavern | 5 | standard | 30 | ground | rostered |
| `basher` | 5x4 | 0 | 6 | ground | melee | armored, 4 | cavern | 8 | standard | 25 | ground | rostered |
| `scuttler` | 3x2 | 0 | 2 | ground | melee | fleshy, 0 | cavern | 3 | standard | 35 | ground | rostered |
| `bounder` | 3x3 | 0 | 3 | hopper | melee | fleshy, 0 | cavern | 5 | standard | 30 | ground | rostered |
| `skitter` | 2x2 | 0 | 2 | hopper | melee | fleshy, 0 | cavern | 4 | standard | 28 | ground | rostered |
| `emberwing` | 3x3 | 0 | 4 | flyer | melee | elemental, 0 | cavern | 4 | emberwing (oil flask) | 40 | air, fire | rostered |
| `slimeskimmer` | 3x2 | 0 | 2 | swimmer | melee | fleshy, 0 | cavern | 3 | standard | 25 | liquid, slime | rostered |
| `crystalstalker` | 4x3 | 0 | 5 | climber | melee | mechanical, 2 | cavern | 6 | standard | 35 | solid, crystal | rostered |
| `spitling` | 4x4 | 0 | 4 | flyer | aimedBolt | soft, 0 | cavern | 5 | standard | 40 | air, fire | rostered |
| `chargeshade` | 4x4 | 0 | 5 | ground | chargeDash | soft, 0 | cavern | 6 | standard | 45 | ground | rostered |
| `burstback` | 5x4 | 0 | 6 | flyer | burst | soft, 0 | cavern | 6 | standard | 40 | air | rostered |
| `turretmoth` | 4x4 | 0 | 8 | ground | stationaryTurret | armored, 4 | cavern | 6 | standard | 50 | solid | rostered |
| `healmender` | 4x4 | 0 | 3 | flyer | allyHealer | soft, 0 | cavern | 3 | standard, carries 8 water | 40 | air | rostered |
| `cowardmite` | 2x2 | 0 | 2 | ground | cowardFlee | soft, 0 | cavern | 2 | standard | 30 | ground | rostered |
| `suicidegrub` | 3x3 | 0 | 3 | ground | suicideBlast | soft, 0 | cavern | 3 | standard | 25 | ground | rostered |
| `smallworm` | 1x1 | 8 | 20 | burrower | melee | soft, 0 | cavern | 0 | none | 128 | burrower, soft | not spawned: no roster row |
| `largeworm` | 1x1 | 20 | 60 | burrower | melee | soft, 0 | cavern | 0 | none | 160 | burrower, hard | not spawned: no roster row |
| `broodmaw` | 5x4 | 0 | 8 | ground | melee | standard, 0 | brood | 6 | none | 25 | splitter, ground | rostered |
| `broodmite` | 3x3 | 0 | 4 | ground | melee | standard, 0 | brood | 4 | none | 20 | splitter, ground | split child |
| `splitwing` | 4x3 | 0 | 5 | flyer | melee | standard, 0 | brood | 5 | none | 30 | splitter, air | rostered |
| `splitling` | 2x2 | 0 | 2 | ground | cowardFlee | soft, 0 | brood | 2 | none | 15 | splitter, ground | split child |
| `hexmage` | 4x6 | 0 | 6 | ground | caster | soft, 0 | cavern | 6 | standard | 40 | none | not spawned: no roster row |
| `summoner` | 4x4 | 0 | 8 | ground | cowardFlee | soft, 0 | cavern | 6 | standard | 40 | none | not spawned: no roster row |
| `minion` | 3x2 | 0 | 2 | ground | melee | soft, 0 | cavern | 0 | none | 35 | none | not spawned: no roster row |

- **Movement.** `MovementStepperFactory` gives `ground` the ground walker,
  `hopper` the hopper stepper and `burrower` the burrower stepper. `flyer`,
  `swimmer` and `climber` have no stepper of their own: they move with the
  ground walker's rules, so they fall, stand and walk like ground creatures.
  The mode still sets Cave Run group size (flyers and swimmers arrive one or
  two at a time).
- **Resistance.** `DefenseProfiles` defines `fleshy`, `armored`, `mechanical`
  and `elemental`. `soft` and `standard` are not defined there and resolve to
  `fleshy`.
- **Loot.** Species with no table still drop their gold.
- **Neutrality.** The `skitter` is neutral to the player until hurt.
- **Splits.** `broodmaw` splits into two `broodmite`; a `broodmite` and a
  `splitwing` each split into two `splitling`.
- **Summons.** A living `summoner` attempts to call one `minion` every 180 ticks
  (`CreatureSpecies.summonProfile`), the first time 180 ticks after it starts
  living. It needs no sight of the player and keeps calling while it wanders or
  flees; the schedule uses no RNG. The minion takes the first of the offsets
  (4,0), (4,-1), (-3,-1), (-3,0), (-3,1) and (4,1) from the summoner's
  lower-left cell (y up) where its whole body is inside the world, stands as a
  ground walker does, touches no blocking or damaging cell and overlaps neither
  the player nor a living creature. An attempt is lost, with nothing banked,
  when the summoner is attack-blocked (frozen) or dead, the living creature cap
  is full, or no offset is valid; the next one comes a full interval later. The
  minion neither acts nor is hurt on the tick it appears. The interval is read
  from `Creature.phase`, so the timer survives Save and Continue in Cave Run; a
  streamed save holds no creatures ([streamed run](world-streaming.md)), so
  there it restarts after a load. A `minion` appears only through a `summoner`,
  and neither is in any roster. A `minion` lives 600 creature ticks
  (`CreatureSpecies.lifetimeTicks`), frozen and stunned ones included: called on
  tick S, it dies on tick S+600 without moving or attacking. The death leaves its
  normal remains and frees its place under the living creature cap, but gives no
  kill credit and no loot, even if it is hit on that tick.

## Biome matrix

Columns are biome levels 1 to 8, which are the streamed world's bands 0 to 7.

- `R` rostered and placed in both Cave Run and the streamed world.
- `C` placed by Cave Run only.
- `B` placed by the streamed world only.
- `0` rostered but placed in neither.
- `S` not rostered; appears only as a split child.
- `-` not rostered.

"Placed" refers to the fixed-seed samples of `CreatureRosterBreadthTests` (Cave
Run) and `StreamedCreatureSpawnPlanTests` (streamed).

| id | L1 | L2 | L3 | L4 | L5 | L6 | L7 | L8 |
|----|----|----|----|----|----|----|----|----|
| `crawler` | R | C | - | R | R | - | - | - |
| `basher` | - | R | R | - | R | - | R | - |
| `scuttler` | R | - | - | R | - | R | - | - |
| `bounder` | B | - | R | - | - | - | - | R |
| `skitter` | - | B | R | - | - | - | - | - |
| `emberwing` | - | R | 0 | - | - | - | R | - |
| `slimeskimmer` | 0 | - | - | 0 | - | 0 | - | - |
| `crystalstalker` | - | - | - | R | 0 | - | - | 0 |
| `spitling` | - | - | R | R | R | R | R | R |
| `chargeshade` | - | - | R | - | - | - | R | - |
| `burstback` | - | - | - | R | R | R | R | R |
| `turretmoth` | - | - | - | - | R | R | R | R |
| `healmender` | R | R | - | R | R | - | - | R |
| `cowardmite` | R | R | - | - | - | R | - | R |
| `suicidegrub` | - | R | - | - | R | - | R | - |
| `smallworm` | - | - | - | - | - | - | - | - |
| `largeworm` | - | - | - | - | - | - | - | - |
| `broodmaw` | - | - | - | - | - | R | - | - |
| `broodmite` | - | - | - | - | - | S | - | - |
| `splitwing` | - | - | R | - | - | - | R | - |
| `splitling` | - | - | S | - | - | S | S | - |
| `hexmage` | - | - | - | - | - | - | - | - |
| `summoner` | - | - | - | - | - | - | - | - |
| `minion` | - | - | - | - | - | - | - | - |

## Placement gaps

A gap is a rostered row that places nothing in one mode: over Cave Run seeds
42 and 1 to 8 (the breadth test), or in the streamed sweep's sample of 4,096
chunks per band (the sweep test). Three causes recur:

- **Rounding.** The Cave Run budget
  `round(countBudget × depthScaling × bandWeight × levelScale)` comes to 0
  ([budget formula](cave-world-and-cave-run.md)). The streamed plan rounds no
  per-kind budget.
- **No site.** No body position satisfies the floor requirement and all the
  kind's spawn rules together. For the rows below this is a count over every
  open floor position in those nine Cave Run worlds, or over 256 chunks of the
  streamed band; it does not prove that no seed or chunk holds one.
- **Rare site.** That count finds a few sites, but the sweep's sample places
  the kind on none.

| Mode | Rows | Cause |
|------|------|-------|
| Cave Run | `slimeskimmer` L1, L4, L6 | No site, by construction: `inSlime` needs slime in the floor row, every floor cell must block a body, and slime does not. |
| Streamed | `slimeskimmer` b0, b3, b5 | The same contradiction. |
| Cave Run | `skitter` L2 | Rounding: 1 × 0.5 × 0.6 = 0.3. It reaches 1 only if every candidate lies in the surface band. |
| Cave Run | `emberwing` L3 | Rounding: 1 × 0.5 × 0.75 is at most 0.375 at any band weight. |
| Cave Run | `bounder` L1 | Rounding: 1 × 0.8 × 0.6 = 0.48, the weight of the deep band just below the spawn. |
| Cave Run | `crystalstalker` L5 | No site: few floors have a ceiling within 2 rows above the body, and none of those has ice within 2 cells (`onCeiling`, `inIce`). The budget, 1 × 0.8 × 0.6 = 0.48, would also round to 0 in the deep band. |
| Cave Run | `crystalstalker` L8 | No site: none satisfies both `onCeiling` and `inCrystal`; crystal comes only from crystal clusters. |
| Streamed | `crawler` b1 | Rare site: 5 of 5,249 floor positions have lava or gunpowder within 3 cells of the body (`nearLava`). |
| Streamed | `emberwing` b2 | No site: the sample holds neither lava nor gunpowder (`nearLava`). |
| Streamed | `crystalstalker` b4 | Rare site: 4 of 5,227 floor positions satisfy both `onCeiling` and `inIce`. |
| Streamed | `crystalstalker` b7 | No site: the sample holds no crystal (`inCrystal`). |

## Axis coverage

"Spawned" means rostered or produced by a split, whether or not the row places.

| Axis | Spawned in generated worlds | Catalog only |
|------|-----------------------------|--------------|
| Movement | ground, hopper, flyer, swimmer (rostered, never places), climber | burrower |
| Attack | melee, aimedBolt, chargeDash, burst, stationaryTurret, allyHealer, cowardFlee, suicideBlast | caster |
| Defense | fleshy (also named `soft` and `standard`), armored, mechanical, elemental | none |
| Faction | cavern, brood; one species neutral to the player | none |
| Body footprint | 2x2, 3x2, 3x3, 4x3, 4x4, 5x4 | 1x1 segmented, 4x6 |
| Loot | standard, emberwing, none, one carried flask (healmender) | none |

The catalog holds 24 species: 17 are rostered, 2 appear only as split children
and 5 are not spawned.

## Anatomy

`CreatureAnatomy` is the skeleton of one kind: a tree of joints, the ragdoll rig
made from it, and what a cut at each joint takes off and costs. It gives
everything that poses, draws, wounds or drops a creature the same joints under
the same names. Each kind is one compact row in `CreatureFigure`, from which
`CreatureAnatomyBuilder` derives the rest, so a new kind adds a row and no code.
No system of a run reads it.

```swift
public struct CreatureAnatomy: Sendable {
    public struct Region: Equatable, Sendable { public let minX, minY, maxX, maxY: Int32 }
    public struct Joint: Equatable, Sendable {
        public let name: String
        public let parent: Int?                 // lower than its own index; nil for the root alone
        public let role: CreaturePartRole
        public let referencePosition: FixedPoint
        public let radius: Int32                // of the flesh around the joint
        public let segmentRadius: Int32         // half thickness of the segment to its parent
        public let isThick: Bool                // the segment is at least half a cell thick
        public let isWorkingEnd: Bool           // an attack ends once every such joint is gone
        public let region: Region
        public let bodyCells: Int
    }
    public let plan: CreatureBodyPlan
    public let strength: CreatureStrength
    public let joints: [Joint]
    public let rig: RagdollRig
    public let referencePose: [FixedPoint]
    public static func anatomy(for kind: Creature.Kind) -> CreatureAnatomy
    public static func boxOrigin(of kind: Creature.Kind, at position: CellPosition) -> FixedPoint
    public func jointsBeyondCut(at joint: Int) -> [Int]
    public func canBeCutAlive(_ joint: Int) -> Bool
    public func basicShotsToPart(_ joint: Int) -> Int
}
```

### Coordinates

Positions are Q8 with y up, relative to the box origin, which is the bottom
centre of the collision box, and face right. Facing left mirrors x about that
origin. Near and far mean the viewer's side, so a joint keeps its name when the
creature turns. A worm's box is its head cell, with the other segments behind it.

### Joints and cuts

- Joint 0 is the root: the trunk, or the head of a worm. Every other joint
  stands for the segment to its parent, and a cut is named by the joint at the
  far end of the segment it goes through.
- **A cut takes the joint and everything beyond it** (`jointsBeyondCut`). For
  that to be exact, the rods of the rig are the pairs of parent and child and
  nothing else: a bracing rod would hold a cut part to the body.
- The root, the neck and the spine part only on death, so a living creature
  keeps them (`canBeCutAlive`). A worm can lose any segment behind its head.
- Legs and arms have two segments, so a cut can fall above or below the knee.
- `region` is where a hit on a standing creature strikes the segment: its
  bounding box in the reference pose, grown by its radius and clipped to the
  collision box. Regions overlap.
- `bodyCells` shares the species' corpse and bone cells among the segments by
  their size. The shares add up to the species' total; worms leave none.

### Plans and strength

The strength and the thickness of a segment give the basic shots that part it.

- frail: 1 thin, 1 thick
- ordinary: 1 thin, 2 thick
- sturdy: 2 thin, 3 thick
- massive: 6 thin, 10 thick

| id | plan | strength | joints | working ends |
|----|------|----------|--------|--------------|
| `crawler` | crawler | ordinary | 16 | `jaw` |
| `basher` | crawler | sturdy | 13 | `jaw` |
| `scuttler` | crawler | frail | 20 | `jaw` |
| `bounder` | hopper | ordinary | 11 | `jaw` |
| `skitter` | hopper | frail | 11 | `jaw` |
| `emberwing` | winged | ordinary | 9 | `jaw` |
| `slimeskimmer` | finned | frail | 7 | `jaw` |
| `crystalstalker` | crawler | sturdy | 18 | `jaw` |
| `spitling` | winged | ordinary | 9 | `spitter` |
| `chargeshade` | upright | ordinary | 13 | `handNear`, `handFar` |
| `burstback` | winged | sturdy | 10 | `jaw` |
| `turretmoth` | winged | sturdy | 10 | `spitter` |
| `healmender` | winged | ordinary | 13 | `jaw`, `feeler1Segment2`, `feeler2Segment2` |
| `cowardmite` | crawler | frail | 13 | `jaw` |
| `suicidegrub` | grub | ordinary | 18 | none |
| `smallworm` | worm | ordinary | 8 | none |
| `largeworm` | worm | massive | 20 | none |
| `broodmaw` | crawler | sturdy | 16 | `jaw` |
| `broodmite` | crawler | ordinary | 15 | `jaw` |
| `splitwing` | winged | ordinary | 8 | `jaw` |
| `splitling` | crawler | frail | 12 | `jaw` |
| `hexmage` | upright | ordinary | 14 | `handNear`, `handFar` |
| `summoner` | upright | sturdy | 13 | `handNear`, `handFar` |
| `minion` | crawler | frail | 14 | `jaw` |

### Tuning

The rig falls as the witch's does: gravity 64, 4 sub-steps, 8 iterations,
damping 4, friction 32, speed cap 4096. Trunk, neck, spine and worm segments
have inverse mass 1, limbs 2 and their ends 4, so the body leads and the limbs
trail. Knees and elbows alone have bend limits, with half their reference span
as the minimum. On the ground the solver leaves a rod up to 64 Q8 off its
length.

## Pose

`CreatureMotion` computes the pose of a living creature from its `Creature`
alone. Nothing is remembered between ticks, so there is no state to save, to
digest or to restore, and the same creature always gives the same pose.

```swift
public enum CreatureMotion {
    public static func writeWorldPose(of creature: Creature, into buffer: inout [FixedPoint])
}
```

It writes world Q8 positions in the order of `CreatureAnatomy.joints` into a
buffer with one element per joint, in integers only, and does not allocate. A
buffer of another size stops the program. In every body plan but the worm's,
each segment keeps its reference length within 3 Q8, and no joint is more than
two cells outside the collision box, once that box is moved back by the glide.

### States

Each body plan has its own posture for each state: chasing leans after the prey
with an open mouth, fleeing is low and stretched, winding up draws back further
with every tick until the attack, while the [figure](#figure) lights up, and
attacking is thrown forward. `idle` and
`wander` share the upright posture and differ by the gait. A hit adds a recoil
that fades with `hitFlashTicksRemaining`. A dead creature gets its reference
pose. An attack starts and ends at once, because it should read as a strike: the
body moves by up to 0.75 cells, the tip of a limb by up to 3.25. Only casters glide
while attacking, so for any other kind a strike out of an unfinished step also
covers the rest of that step at once. Hits use this pose.

`RenderCreature.joints` publishes the pose for drawing and eases it into an
attack, so that the figure does not jump. On the tick a creature enters
`Creature.State.attack`, `CreatureAnimationTracking` keeps the offset of every
joint, the root included, from the new pose to the last published one, and adds
3/4 of it to that tick's pose, then 2/4 and 1/4 to the next two. The rest of an
unfinished step is part of that offset. The tick decides the share, so building
the same tick again changes nothing. There is no ease for a worm, for a creature
that turned around, or when the root is further away than `width + 1 + height`
cells in x or `2 + height` in y. Leaving the state or turning ends it.
`RenderFrame.drawnCreatures(previous:alpha:)` blends the published joints of two
frames; across a turn, for any plan but the worm's, and across a jump of more
than 32 cells it takes the current ones.

### Ground

Crouching, bowing, breathing and flinching each lower or tilt the body, and
together they would push it into the floor. `CreatureMotion` therefore raises a
posed body until no joint but the feet, with the flesh around it, is below the
collision box; the knees are checked after the rest. Feet that stand limit the
lift to what the legs can span, so they keep their places. A hop, an attack, a
hit and a grub curling up take them off their places anyway and lift the body in
full. A hopper tilts
its trunk towards its prey or away from a threat but keeps its hips where they are,
because hips ahead of standing feet would fold its thighs into the ground. No
standing figure paints body more than one picture pixel below the box, outline not
counted. Worms lie along the ground without this lift, and the jaw of a large one
dips two pixels into it.

### Glide

A creature moves in whole cells, once every `moveInterval` ticks: usually by one
cell, but by up to its own width, and one row up or down, where a path follower or
a caster crosses a ledge. The figure is drawn back by the part of the last step not
yet covered, so it arrives when the next step is due. `velocity` outlives its step,
so the glide applies only while a step can still be underway: not when a status
blocks movement, not after a rest, and never by more than the last step. A resting or winding-up creature only
finishes the step it was on. `Creature` does not record when it last moved, so
where its fields leave this open, a change of state can shift the figure once by
at most one step.

### Gait

- The distance travelled drives the feet, not the time, so a foot on the ground
  keeps its world x while the body passes over it, then lifts and swings. For a
  climber the distance up the wall counts as well.
- The stride of a kind is the longest one, up to the one its row asks for, that
  every leg can take in every posture it walks in without the foot slipping.
- For the first 8 ticks of `wander` the walk fades in from the standing pose and
  the feet slide. It fades out the same way at rest.
- Hoppers do not walk. They crouch while the next hop builds up, point along
  the arc in the air and fold up on landing.
- Flyers, swimmers and feelers beat with `phase`.

### Worms

A worm's joints are the centres of its segment cells, whatever its state. One
that lost segments keeps the spare joints on its last segment. A worm always has
at least one segment and never more than its species has: `CaveRun.restore`
rejects a save that says otherwise with
`SaveError.invalidGameplayField(.creatureSegments)`.

## Figure

Every renderer draws a creature as shapes that hang on its published joints, with
4 pixels to a cell. It is presentation only: no simulation code reads it.

- `CreatureFigurePlan` holds the look of a kind: its capsules, polygons, spots and
  marks from back to front, and its colours. A part turns and mirrors with the bone
  it belongs to, so a new kind adds a row of shapes and no pictures.
- `CreatureFigureRasterizer` paints one `RenderCreature` in integers only, with an
  outline of one pixel. Alpha is the class mark of the
  [witch picture](ragdoll.md#witch-picture): 0 is empty, 128 glows and 255 is lit.
- A hit turns every colour white while `hitFlashTicks` is above 0. A frozen creature
  is tinted toward ice and does not glow. A hit flash covers ice, and a dying
  creature does not flash.
- A creature that winds up warns of its strike: its outline glows in warm yellow and
  its body is tinted toward it, both more with every tick. `Creature.windUpProgress`
  is the measure, in Q8 of `Creature.windUpLength`: 256 on the last tick before the
  strike and 0 on the tick it strikes, dies or gives up. The body shows a hit flash,
  else ice, else this tint, but the outline shows the cue over a flash and ice too.
  A creature that is frozen, stunned or without a target in its wind-up keeps the
  progress it has and goes on later; a caster breaks its wind-up off instead.

`CreatureFigureLayer` holds the figures as the camera sees them. A figure can be
larger than a picture, so the visible cells it reaches are cut into tiles of 14 by
14 cells. A tile with a painted pixel gets a window: a picture of 16 by 16 cells,
one of them a margin on each side in which the outline finds its neighbours. At most
`maximumWindowCount` (1024) windows are kept; `droppedCount` tells how many were
left out.

- **Draw order:** by ascending id, over the terrain, the hazard marks, the witch, her
  hat, projectiles and particles. Those never cut a figure. The boss, pickups, the
  blast flash, the exit marker and the HUD are in front of it.
- **Resolving what is in front:** as for the witch. An opaque cell in front empties
  its 16 pixels, and the blast flash is blended onto their colour.
- **Call order:** `draw`, `hideOpaqueCells` of the boss and pickup layer (or `hide`
  for each of their cells), `applyFlash`, `hideExitDashes`, `hideOpaqueCells` of the
  UI layer, then `composite`.
- **Light:** each pixel is lit from the light map read bilinearly. A glowing one gets
  at least `LightingPass.selfLightFloor`. Nothing else lifts a figure out of the
  dark: without light a creature may go unseen, and that is wanted.
- **Paths:** `MetalRenderer` uploads the windows
  ([host-and-input.md](host-and-input.md#renderframe-actual-fields)).
  `FixturePixels.rasterize` with a character and `rasterizeFromRenderFrame` return the
  resolved layer in `CellRaster.figures`, `RenderGraph.image` returns the finished
  picture, and the capture tool composites the layer after the witch. Cell-sized
  pictures (`RenderGraph.composite`, `FixturePixels.rasterize` without a character)
  hold no creatures.
- **Allocation:** the buffers are reused. Keep one `var`: a copy of the layer, or of a
  picture's pixels, alive during the next `draw` makes it allocate.
