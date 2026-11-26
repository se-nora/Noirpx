---
id: rigid-bodies
title: Rigid body entities
status: todo
priority: 45
track: noita
depends: []
blocked-by: []
areas: [physics, sim-rules]
group: ""
# Previously incorrectly marked as merged (version 0.94.1).
# Worktree and branch exist but were never actually merged to main.
# The branch has a "fake merge commit" (4ab53d6 "rigid-bodies: merge agent/rigid-bodies into main")
# but no real merge commit on main. The goal was incorrectly marked done.
# Worktree: /Users/nora/Noirpx-worktrees/rigid-bodies
# Branch: agent/rigid-bodies
# Last commit: 4ab53d6 (ahead of main by N commits)
# Working tree: clean
# Action needed: Rebase branch onto current main, verify work, then run merge-goal.sh
---

## Why

Materials move as particles (sand, water, lava) or static blocks (solid, ice).
There is no middle ground: objects that hold a shape but can be pushed, stacked,
and collapse under their own weight. PLAN.md pillar 1 lists "rigid bodies (not
yet queued)" as missing. Rigid bodies enable structural puzzles, breakable
terrain features, and more varied destruction.

## Scope

Add a rigid-body entity type (bounding box, velocity, angular orientation) that
interacts with the material grid through simulation commands: collision with
solid/sand cells, gravity, and impulse from explosions and character contact.
Out of scope: fluid-like or soft-body rigid bodies, player riding on bodies.

## Acceptance

- A rigid body can be spawned at a position, pushed by explosion or character
  contact, collide with solid cells without interpenetration, and fall under
  gravity.
- The simulation remains deterministic: same seed, same inputs, same rigid-body
  trajectories bit for bit.
- Rigid bodies are created and removed through explicit simulation commands,
  never by the renderer.

## Result

Previously marked as merged but never actually merged to main. Worktree and branch exist at /Users/nora/Noirpx-worktrees/rigid-bodies with branch agent/rigid-bodies. Needs rebase and proper merge via merge-goal.sh.