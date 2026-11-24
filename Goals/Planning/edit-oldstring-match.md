<!-- filed 2026-11-24T17:15:41+0100; findings: pass-tool :: edit :: N: } -->
---
id: edit-oldstring-match
title: Resolve ambiguous edit oldString matches in goal passes
status: todo
priority: 26
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why

The tooling digest reports `pass-tool :: edit :: Found N matches for oldString` (4 occurrences since last mark) and `pass-tool :: edit :: N: }` ("Could not find oldString", 3 occurrences since last mark) inside cave-side-areas and world-scale-baseline goal passes. These are recurring tool failures inside goal passes — the implementer submits edits whose oldString either matches multiple locations or no location — burning pass time without progress. Per process-improvement.md, a recurring tool failure inside goal passes is handled by filing a dev-loop goal; the process engineer never edits the game repository.

## Scope

Game-repository editing tooling behavior inside goal passes, specifically the implementer's edit application in cave-side-areas/world-scale-baseline. The implementer should qualify oldString with enough surrounding context to be unique, or avoid re-submitting edits whose newString is already present. Loop machinery (autoloop.sh, goalq.py, toolreview.py, prompts, agents) is unchanged.

## Acceptance

- cave-side-areas and world-scale-baseline passes apply edits without "Found N matches for oldString" or "Could not find oldString" errors.
- Edit tool oldString matches exactly one location; no duplicate or missing re-application.
- Tooling digest no longer reports these pass-tool edit signatures.