---
id: firebolt-cast-not-spawning-frontmatter-fix
title: Fix missing frontmatter on firebolt-cast-not-spawning goal file
status: planning
priority: 1
track: infra
depends: []
areas: [tests-infra, goals-infra]
---

## Why

`goalq validate rc=1` on `Goals/Todo/firebolt-cast-not-spawning.md` and `Goals/InProgress/firebolt-cast-not-spawning.md`: missing frontmatter (file must start with ---), missing frontmatter fields 'track' and 'depends', missing '## Why' and '## Acceptance' sections, file name must be <id>.md. This blocks goal dispatching on main. 9 occurrences in the tooling digest, source: exec/goalq validate.

The file was created by direct commits on main (8d89ffe378, e1291429b3, 0ab7fded1c, bf354a3af4, 131e938028, ccc1d86572, 7f416dda07) without proper goal-file formatting. merge-goal.sh cannot validate goal files it never touches; the fix is to restore correct frontmatter and sections on a feature branch.

## Scope

Rewrite `Goals/Todo/firebolt-cast-not-spawning.md` with valid Goals/ frontmatter (id, title, status: todo, priority, track, depends, areas) plus `## Why`, `## Scope`, and `## Acceptance` sections. File name must match the goal id: `firebolt-cast-not-spawning.md`. Do not touch any game source files.

## Acceptance

- `goalq validate` exits 0 on main (no firebolt-cast-not-spawning validation errors)
- `goalq ready` lists firebolt-cast-not-spawning as dispatchable
- No game source files modified