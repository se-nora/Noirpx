---
id: goals-tree-hygiene
title: One goal-group layout, restored delivery records, no stray top-level files
status: todo
priority: 3
complexity: 2
track: tooling
depends: []
blocked-by: []
areas: [goals-tree]
---

## Why

A review of the loop's history found the goal tree and the repository root
carrying drift that misleads readers and passes:

- Grouped parents sat in three layouts (inside their group folder, beside it,
  or under a different folder name), and the loop's own docs disagreed on
  which one is right. Files inside group folders named other groups in
  `group:`, and group members sat beside their folder instead of in it.
- `light-translucent-filtering` waited in `Goals/Planning/` although its
  sub-goals were already in `Goals/Todo/`, so a refinement pass could split it
  a second time.
- Two delivered goals (0.105.0 `creature-splitting-summons`, 0.115.0
  `audio-assets-material-pairs`) had lost their `Goals/Merged/` record: the
  files carried `status: inprogress`, which made them invalid, and the repair
  job deleted them.
- `test_replacement.swift` and `edit_pbxproj.py` are scratch files committed
  to the repository root and used by nothing.

The loop skill now documents one layout (a parent inside the folder named
after its id, every file there naming the folder or a parent inside it in
`group:`), and `goalq.py validate` warns about anything else. This goal
migrates the tree to that layout.

## Scope

- Move the parents that sit beside their group folder inside it, in Todo and
  Merged; rename `Goals/Todo/phase-change/` to the id of its parent,
  `gas-liquid-phase-change`, and move the parent inside.
- Move `light-translucent-filtering` from Planning into its group folder in
  Todo.
- Set `group:` on every file inside a group folder, and move root goals whose
  `group:` names an existing folder into it (InProgress excluded: its files
  belong to running passes).
- Restore the two lost `Goals/Merged/` records with `status: done`.
- Delete the two stray root files; describe the wider top-level gate in
  `AGENTS.md`.

Non-goals: no goal's content, priority, dependencies, or status changes
beyond the moves above; no app source changes.

## Acceptance

- `goalq.py validate` exits 0 with no layout warning outside
  `Goals/InProgress/`.
- `Goals/Merged/` holds `0.105.0.creature-splitting-summons.md` and
  `0.115.0.audio-assets-material-pairs.md`, both `status: done` with their
  original `## Result`.
- `test_replacement.swift` and `edit_pbxproj.py` are gone and nothing
  references them; `scripts/checks.sh` passes.
- The goal count is unchanged apart from the two restored records and this
  goal's own file.
