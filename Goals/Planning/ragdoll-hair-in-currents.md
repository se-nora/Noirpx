---
id: ragdoll-hair-in-currents
title: Decide whether her hair and hat tip should flow in water currents
status: planning
priority: 45
complexity: 4
epic: player
depends: [ragdoll-world-response]
blocked-by: [nora-decision-hair-in-currents]
areas: [ragdoll, character]
runner: claude
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation). `ragdoll-world-response` lets water currents push her
loose parts, but in an ordinary current only her hem visibly reacts. Her hair and the tip of her hat look still.

## Findings

Measured in `ragdoll-world-response`. 256 is one cell, and an ordinary current is a flow of about 256.

- Her hem moves by 2 to 3 cells.
- The tip of her hair stays put in a current to the right and moves about an eighth of a cell in a current to the
  left.
- A soft rod from her chest holds the hair tip (stiffness 8). Softening it to 4, 3, 2 or 1 helps only to the left
  (up to 0.85 of a cell). In the current to the right the tip still moves less than a hundredth of a cell.
- Removing the rod lets the hair follow the current both ways, by about two cells. It also changes how her hair
  hangs in still air, by 1.6 cells, and changes rods that `WitchRigTests.testRodsLimitsAndDrivenJoints` pins.
- Even in a much stronger current, about 1024, the hair tip and the hat tip move only about a quarter of a cell or
  less. Only the hem clearly follows, by about 3.5 to 5 cells.
- The hat tip is held by two soft rods. Changes to its rods were not tried.

## Scope

To be written after the answer. This is a question of looks, so no way of doing it is chosen here. The response
stays cosmetic: it reads the world and changes nothing in it.

## Acceptance

To be written after the answer.

## Blocked

In an ordinary water current her hem drifts, but her hair and hat tip hardly move. How should it look?

- A: Keep it as it is. Only the hem reacts to ordinary currents; this goal is dropped.
- B: Make the hair flow by changing how it is rigged or how it hangs. Her hair may then look different even when
  there is no water or wind.
- C: Keep how her hair hangs today and look for another way to show the current on her hair and hat tip. No way
  has been worked out yet.
