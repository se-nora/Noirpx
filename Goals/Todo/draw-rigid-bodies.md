---
id: draw-rigid-bodies
title: Draw rigid bodies
status: todo
priority: 41
epic: graphics
depends: []
blocked-by: []
areas: [rendering, sandbox-scenarios, sim-engine]
runner: claude
complexity: 5
refinement-costs: 7.33
refinement-costs-architect: 2.71
refinement-costs-manager: 4.62
---

## Why

Rigid bodies fall, collide and can be kicked, but nothing draws them.
`RenderFrameBuilder.make` takes `rigidBodySnapshots` and never reads it, and
`RenderFrame` has no field for them. No real run spawns a body yet, so nobody
has noticed. Kicking (`character-kick-input`, `player-kick`), buoyancy
(`rigid-body-buoyancy`) and the debris shower (`world-dynamic-events-debris`)
would act on invisible objects.

## Scope

### Drawing (`Sources/GamePresentation/`)

- `RenderFrame` gets `rigidBodies: [RigidBodySnapshot]`, empty by default and
  filled by `RenderFrameBuilder`. `replacingEntities` carries them too.
- A body covers exactly the cells of `RigidBodySnapshot.aabb`: `width` x
  `height`, lower-left cell at the floored position. (Collision at a fractional
  position may cover one more row or column; the picture does not.)
- One opaque, stone-like colour constant, different from the background and from
  every material colour. Bodies are lit like terrain. They do not glow, cast
  light or block it.
- Bodies are drawn in id order, right after terrain and before the hazard marks.
  The unloaded fill, the witch, projectiles, particles, creatures, the boss and
  pickups are in front of them, so a large body never hides the player.
- One shared drawing function, in the style of `RenderBoss.draw`, is called from
  `MaterialPassCPU` (the macOS and iOS app) and from the private
  `FixturePixels.rasterize(_ scene:)` (videos and tools). `AppleHost` should
  need no change.
- If `render-graph-composed-frame` or `captures-draw-composed-frame` has merged,
  use the one place that decides drawing order instead.
- `EntityInterpolation` treats bodies like projectiles: match by id and equal
  size, blend in Q8, and draw at the current position when either axis moved
  more than `teleportCells`.

### Spawning in scenarios

- `Simulation.allocateNextRigidBodyId()` (internal) returns `nextRigidBodyId`
  and increments it. `world-dynamic-events-debris` reuses it.
- A public `CaveRun` method spawns a body for the next tick through
  `RigidBodyCommand.spawn`. Like `enqueuePaintedBlast`, it refuses after the run
  has ended or the level is complete.
- `SandboxAction.spawnBody(SandboxRect, velocity: FixedPoint)` uses mass 256,
  restitution 0 and no lifetime limit.
- Validation, with a `SandboxError` for each: the rect lies inside the world,
  sides are 1...64, speed is at most 16 cells per tick on each axis, and a
  scenario has at most 64 bodies, so the 256-command tick budget never silently
  drops one.
- A spawn the run refuses is an error. Streamed scenarios reject the action in
  validation and in the runner.

### Showcase

Scenario `rigid-bodies`: bodies of different sizes fall and come to rest, one is
thrown in an arc by its spawn velocity, and the witch stands in front of one.

- Gravity is 1 cell per tick squared, so a throw at 8 cells per tick upward
  lasts about 16 ticks (8 video frames). Stagger the spawns.
- Bodies have no friction: one with sideways speed slides until a wall stops
  it, so give the thrown one a wall or lip to end against.
- Keep sideways speed below 1 cell per tick. A faster body on the floor collides
  along the wrong axis and twitches.
- Do not use a painted blast as the throw. Its impulse on a body is so large
  that the body reaches a wall within one tick
  (`rigid-body-blast-impulse-scale`).

### Docs

`docs/interfaces/rigid-bodies.md` describes how bodies are drawn and the real
sub-stepping (1-cell steps, no 16-cell cap). The comment in
`RigidBodySnapshot.swift` no longer says bodies are excluded from the digest.

### Out of scope

Rotation, textures, materials or contents; spawning bodies in real runs; saving
bodies; barrels and other props; body shadows; any change to body physics,
including the blast impulse.

## Acceptance

- [ ] In a lit scene, a 3 x 3 body at a known position shows the body colour,
      multiplied by the light there, on exactly those 9 cells. Tested at
      positive, negative and fractional positions.
- [ ] That test runs through the render graph and through the capture
      rasterizer, and both give the same cells.
- [ ] After a body moves, its old cells show what is behind them again.
- [ ] A body partly outside the view draws only its visible cells, and one fully
      outside draws nothing.
- [ ] A test with overlaps shows a body over terrain and behind a hazard mark,
      the witch, a projectile, a particle, a creature and a pickup.
- [ ] Halfway between two ticks a body is drawn at the blended position. One
      that moved more than 32 cells, is new, or changed size under the same id
      is drawn at its current position. One that is gone is not drawn.
- [ ] Frames with no bodies are pixel-identical to before this change, in the
      app path and in the capture path.
- [ ] Digest pins and all existing files in `Tests/ScenarioFingerprints/` are
      unchanged. Only `rigid-bodies.txt` is added.
- [ ] Each `spawnBody` validation rule has a test for its error, a streamed
      scenario rejects the action, and two spawns get different ids.
- [ ] A scenario test shows that within the time box every body comes to rest
      and the thrown one rises before it lands.
- [ ] The `rigid-bodies` video shows bodies falling, resting and being thrown.
      Its MP4 path is in the QA evidence.
- [ ] A headless capture of the macOS app playing that scenario
      (`goto sandbox-list`, then `click-tag sandboxScenario:<n>`) shows the
      bodies, with the witch in front of one.

## Result

Written at delivery.
