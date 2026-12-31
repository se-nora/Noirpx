---
id: stuck-recovery-20261231
title: Autoloop stuck-recovery investigation
status: planning
priority: 1
epic: tooling
depends: []
blocked-by: []
areas: [tests-infra]
refinement-costs: 8.39
refinement-costs-architect: 3.38
refinement-costs-manager: 5.01
---

## Why

At 2026-12-31 10:44 the autoloop found no goal it could start (ready 0, conflict 157, blocked 12, waiting 243) with
four runners free. The goal tree was valid. Two things held the queue:

- Seven claims of three interactive sessions, all with a live heartbeat, hold `worldgen`, `streaming`, `tests-infra`,
  `character`, `ragdoll`, `entities`, `sim-rules`, `persistence-core`, `rendering` and `renderer`.
- 39 further goals share no area with those claims. They are held because an urgent goal that waits on a claim
  reserves all of its areas, `app-host`, `hud`, `audio` and `host` among them.

Both clear when the sessions merge or release their goals. No leaked claim, dependency cycle or pending delivery was
found. The blocked goals wait on owner decisions, an SDK or their own rule, and need no new goal.

## Decision needed

Whether a few of the 39 reserved goals start now, ahead of the urgent goals that reserve their areas. Three with
separate areas are `pause-on-focus-loss`, `streamed-world-map-explored-visible` and `hosted-audio-restart-crash`. The
owner starts them with `go <id>`. The cost is that an urgent goal can then wait for such a pass to finish after the
sessions free its other areas. Either answer closes this goal as dropped: it needs no game-repository work.

## Scope

- Record the owner's answer and move this file to `Goals/Dropped/` with a `## Drop reason`.
- A drop dated 2026-12-31 uses another id: the detector writes today's id again, and a duplicate id stops dispatch.
- Out of scope: the detector itself. It is loop machinery, which a process pass changes: a queue that shows any
  `conflict` goal is waiting, not stuck.

## Acceptance

- The root cause above and the owner's answer are on `main`.
- No goal file is added for work that does not exist.
