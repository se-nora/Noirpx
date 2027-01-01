---
id: ragdoll-hem-settles-after-blast
title: Let her hem settle back to its usual hang after a blast
status: planning
priority: 50
complexity: 3
epic: player
depends: [ragdoll-world-response]
blocked-by: []
areas: [ragdoll, character]
runner: claude
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation). After a blast moves her loose parts, her hem should go back
to hanging as it usually does.

## Findings

From `ragdoll-world-response`. 256 is one cell.

- After a blast the hem can come to rest up to about a cell from where it usually hangs (a probe measured up to
  230 Q8).
- It is still and not stretched there, and it stays there while she stands.
- It shows in the last frame of the `witch-loose-parts` showcase as a flared skirt.
- Nobody has checked whether walking or turning brings the hem back.

## Scope

- First check whether walking or turning already brings the hem back after a blast. If it does, this goal may close
  with that finding and no code change.
- Otherwise, let the hem settle back to its usual hang after a blast while she stands.
- The response stays cosmetic and deterministic: no writes to cells or commands, no randomness, no version bump.
- No decision on looks is needed: the target is the hang she already has.

Non-goals: how her hair and hat tip react to water currents (`ragdoll-hair-in-currents`).

## Acceptance

- The result states what walking and turning each do to a hem left out of place by a blast.
- After a blast, her hem ends at its usual hang: by walking or turning if the check shows that is enough, or else
  while she stands still.
- If code changes: a blast still moves the hem visibly and a current still drags it downstream.
- If code changes: `sessionDigest`, encoded saves and existing scenario fingerprints are identical with the response
  on and off, and the same input gives the same motion.
- If code changes: the `witch-loose-parts` showcase shows the hem settling back, a test confirms it within the time
  box, and the MP4 path is part of the QA evidence.
