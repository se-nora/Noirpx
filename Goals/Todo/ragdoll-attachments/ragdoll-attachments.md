---
id: ragdoll-attachments
title: Hat and wand come off and are recovered
status: todo
priority: 9
complexity: 2
track: noita
depends: [ragdoll-hat-detach, ragdoll-wand-detach]
blocked-by: []
areas: [character]
runner: claude
group: ragdoll-attachments
refinement-costs: 6.37
refinement-costs-architect: 1.65
refinement-costs-manager: 4.16
refinement-costs-po: 0.56
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): the witch visibly takes the force of what hits her. Her
hat and wand are knocked off, lie in the cave and come back.

## Scope

Parent umbrella goal. Sub-goals deliver:

- `ragdoll-hat-detach`: explosions blow the hat off; it flies, rests and is recovered.
- `ragdoll-wand-detach`: the wand comes off too, and knockback, bites and projectile hits knock both away.

Rule shared by both: a detached piece is cosmetic. It is deterministic and advances per fixed tick, reads cells
and tick events, and nothing feeds back: no gameplay rule reads it, it writes no cells or commands, it draws no
randomness, and it is absent from digests, snapshots and saves. The wand casts the same whether held or free.

Closing pass after the sub-goals: the interface docs state this rule once, and nothing left over from the split
(dead code, duplicated detach logic for hat and wand) remains.

## Acceptance

- Both sub-goals are merged.
- `docs/interfaces/` describes the detached-piece rule and the return conditions for hat and wand.
- Hat and wand use one detached-body implementation, not two copies.

## Non-goals

Pieces pushing materials (`ragdoll-world-interaction`), death animation (`ragdoll-death-takeover`), saved
attachment state, and a dropped wand that stops casting.
