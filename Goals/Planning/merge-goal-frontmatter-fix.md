---
id: merge-goal-frontmatter-fix
title: merge-goal.sh should update frontmatter status to 'done' when moving goal to Goals/Merged/
status: planning
priority: 24
track: noita
depends: []
areas: [tooling]
created: 2026-12-07T08:45:00+0100
---

## Why

The goalq ready and goalq validate commands fail on main because merge-goal.sh doesn't update the frontmatter status field when moving goal files to Goals/Merged/. This creates data inconsistency that blocks goal selection and validation.

## Scope

Modify scripts/merge-goal.sh in the game repository to update the frontmatter status field from `inprogress` to `done` when moving a goal file to Goals/Merged/.

## Acceptance

- merge-goal.sh updates frontmatter status to `done` when moving to Goals/Merged/
- goalq ready and goalq validate pass on main after merge
- No regression on existing merges

## Tooling findings addressed

- exec :: goalq ready rc=1 :: frontmatter status 'inprogress' does not match folder 'Merged'
- exec :: goalq validate rc=1 :: frontmatter mismatch + group folder warning