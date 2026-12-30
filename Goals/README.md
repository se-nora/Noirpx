# Goals

One Markdown file per goal. The folder is the status:

| Folder | Meaning |
|---|---|
| `Planning/` | An idea being refined; not ready to dispatch yet. |
| `Todo/` | Ready to dispatch when its dependencies and areas allow. |
| `InProgress/` | Claimed by a running loop pass. |
| `Blocked/` | Needs a human decision. |
| `Dropped/` | Deliberately not doing it. |
| `Merged/` | Delivered, named `<version>.<id>.md`. |

A goal file is YAML frontmatter followed by `## Why`, `## Scope`, `##
Acceptance`, and, once delivered, `## Result`:

```markdown
---
id: example-goal
title: Short imperative title
status: todo
priority: 30
epic: engine
depends: [other-goal]
blocked-by: []
areas: [sim-rules]
complexity: 5
---

## Why
...
```

- `id` matches the file name and the branch `agent/<id>`; lowercase kebab-case.
- `priority` is a fleet-wide rank; lower numbers dispatch first.
- `epic` is the part of the game or its tooling the goal belongs to, as an epic
  in Jira: exactly one from the fixed list that `goalq.py epics` prints. It only
  groups goals; dispatch never reads it.
- `depends` are goal ids that must be done first.
- `areas` are coarse ownership tags; a goal does not start while a running goal
  shares one, unless a running pass takes it along as a related goal.
- `blocked-by` is free text: the external fact or decision that blocks it.
- `complexity` is the refinement pass's effort estimate, an integer from 1
  (trivial) to 10 (hardest): 1-3 low, 4-7 mid, 8-10 high. Every Todo goal
  carries one; it does not change dispatch order.

A goal whose change is visible or behavioral (simulation rules, materials,
spells, creatures, gameplay, rendering, UI) gets a showcase scenario under the
"Showcase scenarios" rule in [AGENTS.md](../AGENTS.md). Refinement writes the
showcase expectation into such a goal's acceptance: which interaction the
scenario shows and that its rendered MP4 path is part of the QA evidence.
Planning, refinement, docs-only, tests-only, tooling, and pure refactor or
performance goals are exempt.

Grouped goals keep a folder named after the id with a matching file, for
example `Goals/Todo/Audio/Audio.md` (`id: audio`) next to its sub-goals.

The loop claims a goal by moving its file to `InProgress/`. Delivery moves it
to `Merged/<version>.<id>.md` and fills `## Result`. Do not move these files by
hand while the loop runs: the integration worktree on `main` owns them.
