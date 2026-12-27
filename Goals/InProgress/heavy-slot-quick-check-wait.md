---
id: heavy-slot-quick-check-wait
title: Analyze whether quick checks can stop waiting behind slow runs
status: inprogress
priority: 9
complexity: 4
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

Quick checks, full checks, full compiles and unit test runs share one machine-wide pool, `heavy`, with 2 slots,
served in arrival order (`~/.config/opencode/skills/noirpx-loop-v2/scripts/with-slot.sh`). A short run can wait
behind long ones. Observed 2026-12-26: a quick check had not started after 11 minutes, third in the queue behind
two unit test runs; both slots were held by quick checks already running for 14 and 16 minutes; load average
was about 72.

## Scope

- Measure from the existing logs and slot records: queued time against run time per kind of run, and what quick
  checks take on an idle and on a loaded machine.
- Find where the time goes: waiting, too much work counted as "quick", or slowdown from load (including work
  that runs outside the pool).
- Compare options against the current pool, for example a reserved slot or priority for short runs, taking the
  slot per step instead of per whole checks run, a different slot count, or a smaller quick set. Include the
  effect on timing-sensitive tests and on starvation of long runs.
- Non-goals: implementing the change, weakening the merge gate.

## Acceptance

- `## Result` holds the measured figures and states whether a meaningful improvement exists.
- If one does, it names the recommended change with its expected saving and risks, and files a follow-up goal for
  it. If none does, it says why.
- What could not be measured is listed.
