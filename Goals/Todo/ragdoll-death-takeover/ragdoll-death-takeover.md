---
id: ragdoll-death-takeover
title: Death hands the body to the ragdoll
status: todo
priority: 9
complexity: 2
track: noita
depends: [ragdoll-death-collapse, ragdoll-death-summary-delay]
blocked-by: []
areas: [character]
runner: claude
group: ragdoll-death-takeover
refinement-costs: 6.18
refinement-costs-architect: 2.02
refinement-costs-manager: 4.16
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation) and pillar 4 (permadeath): the witch visibly goes down where
she died, and then the run summary appears. Today a death freezes the body and covers it at once.

## Scope

Parent umbrella goal. Sub-goals deliver:

- `ragdoll-death-collapse`: a dead run releases the cosmetic rig and steps it until it settles.
- `ragdoll-death-summary-delay`: the app shows the collapse before the death summary.

Rule shared by both: the collapse is presentation only. After death the world does not advance for it (decision 2,
default: presentation only), nothing reads the body back, and it is absent from digests, snapshots and saves.

Closing pass after the sub-goals: the interface docs state this rule once, and no leftover of the old instant
summary remains.

## Acceptance

- Both sub-goals are merged.
- `docs/interfaces/` states when the collapse starts, when it counts as finished and that it changes no rule.

## Non-goals

A killing hit that throws the body (no damage source carries a direction yet; follows `ragdoll-wand-detach` and
`player-knockback`), the body pushing materials (`ragdoll-world-interaction`), the world simulating after death,
saving collapse state, and a richer summary screen.
