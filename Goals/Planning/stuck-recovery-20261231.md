---
id: stuck-recovery-20261231
title: Autoloop stuck-recovery investigation
status: planning
priority: 1
epic: tooling
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why

The autoloop detected that no goals are runnable: all remaining goals are blocked, conflicted, or waiting on blocked goals. This indicates a systemic blocker (area conflicts, dependency cycles, validation errors, or resource exhaustion) that needs investigation and resolution.

## Scope

- Analyze the current goal queue state: identify all blocked/conflict/waiting goals and their root causes
- Check for systemic issues:
  - Area conflicts preventing parallel dispatch (same `areas` values)
  - Dependency cycles or missing dependencies
  - Goal validation errors on main
  - Stale claims or zombie worktrees blocking areas
  - Resource exhaustion (every runner at its cap with long-running passes)
- Propose concrete fixes: new goal files, dependency edits, area adjustments, or tooling changes
- Deliver the first actionable fix as a new Goals/Todo file

## Acceptance

- Root cause of the stuck state identified and documented in the goal's Result section
- At least one actionable follow-up goal created in Goals/Todo/ (or fix applied directly if trivial)
- Autoloop can dispatch at least one goal after this investigation completes
