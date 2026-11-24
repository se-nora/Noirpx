---
id: cave-side-areas-edit-retry
title: Fix implementer edit retry loop in cave-side-areas goal pass (newString already in file)
status: planning
priority: 26
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why

The tooling digest (pass-tool source, 3 occurrences, all in this review) reports `edit :: newString is already in the file, so this edit may already be applied.` inside the cave-side-areas goal pass (session ses_df372c1e1ffeqrUCUEEWKjjZ9O). The implementer re-applies edits that are already present, a recurring tool failure inside a goal pass that burns pass time without progress. Per process-improvement.md, a recurring tool failure inside goal passes is handled by filing a dev-loop goal; the process engineer never edits the game repository.

## Scope

Game-repository editing tooling behavior inside goal passes, specifically the implementer's edit application in cave-side-areas (CaveWorldGenerator.swift). The implementer should not resubmit edits whose newString is already present. Loop machinery (autoloop.sh, goalq.py, toolreview.py, prompts, agents) is unchanged.

## Acceptance

- cave-side-areas pass applies edits without "newString is already in the file" errors.
- Edit tool oldString matches exactly; no duplicate re-application.
- Tooling digest no longer reports this pass-tool edit signature.