---
id: test-suite-quiet-timing
title: Report the merge check time trend and decide on hosted test splitting
status: todo
priority: 7
epic: testing
depends: [checks-lanes-group-signal-survivor, test-suite-lane-saving, starting-run-cache-hosted, merge-gate-without-tsan-replay]
blocked-by: []
areas: [tests-infra, tooling]
runner: claude
complexity: 3
group: test-suite-quiet-timing
refinement-costs: 3.42
refinement-costs-architect: 0.71
refinement-costs-manager: 2.36
refinement-costs-po: 0.35
---

## Why

The project owner finds progress slow because the merge checks take too long, and asked for the tests to be profiled and
made faster. `test-suite-profile-and-prune` did that work, but measured only on a loaded machine: it judged no overall
change, and left open whether its test lanes save time. The sub-goals close the open items. This goal then says how the
merge check time moved, and whether splitting the hosted tests is still worth a goal of its own.

The first version of this goal asked for `checks.sh --full` to be timed before and after on a quiet machine, with a
target of half the starting time. The product owner dropped both: no unattended pass can produce a quiet machine, the
gate, tests and seeds changed since the starting commit, and `--full` is no longer what a merge runs.

## Scope

- Sub-goals, delivered before this one: `checks-lanes-group-signal-survivor` (no process left after a group signal) and
  `test-suite-lane-saving` (the lanes are kept only if they save time).
- Trend, with no pass or fail: from the `checks-run` lines of the loop's `state/autoloop/run.log`, take
  `seconds - queued_seconds` of passing runs. Compare `mode=full` in the 7 days before 2026-12-30 with `mode=merge` since
  the merge gate stopped running the ThreadSanitizer replay. Leave out runs whose queue time is `unknown`.
- Hosted split decision: from at least 3 named merge-check logs made after `starting-run-cache-hosted` landed, give each
  step and lane time. If the lanes remain, the possible saving is at most the gap between the hosted lane and the next
  longest lane. Without lanes it is taken from the hosted step time. Splitting means either moving tests that need no app
  host to package targets (preferred: `Package.swift` and the Xcode project), or two hosts from two product copies, each
  with its own path and watchdog (the watchdog stops by path, and two hosts need about twice the memory of one against
  the 3072 MB headroom).
- Update row (d) of the table in `docs/test-suite-audit.md`, which names the dropped goal `test-suite-hosted-shards`,
  and the sentence that calls the quiet measurement this goal.

Not in scope: splitting or moving any test, timing old commits, a quiet-machine window, any change to `checks.sh`.

## Acceptance

- `## Result` gives count, median, minimum and maximum of `seconds - queued_seconds` for the passing `mode=full` and
  `mode=merge` runs described in Scope. It says that load, suite growth and the gate change are mixed together. With
  fewer than 10 `mode=merge` runs it says "no trend yet".
- `## Result` names the merge-check logs used (at least 3, all after the run cache landed) and gives their step and lane
  times.
- If the possible saving of splitting the hosted tests could reach 120 s, `## Result` holds the text of the follow-up
  goal (Why, Scope, Acceptance) and that goal is added to `Goals/Planning/`. Otherwise it says none is needed and shows
  the figures.
- `docs/test-suite-audit.md` no longer names `test-suite-hosted-shards` or a quiet measurement as open work.

## Result

Written at delivery.
