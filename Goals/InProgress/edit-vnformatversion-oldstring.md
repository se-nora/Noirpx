---
id: edit-vnformatversion-oldstring
title: Edit-tool oldString mismatch guidance for vNFormatVersion in SaveCodec.swift
status: inprogress
priority: 35
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
group: ""
---

## Why

Tooling digest finding `pass-tool :: edit :: N: public static let vNFormatVersion: UIntN = N` (3 occurrences, at the pass-tool threshold of 3, hard: False) inside the rigid-bodies goal pass (worktree /Users/nora/Noirpx-worktrees/rigid-bodies, session ses_de84b33cdffewnbMifYOp8fTyY, 2026-11-26T14:32-14:33). The OpenCode edit tool rejected `oldString` because it did not exactly match file content at `Sources/SimulationCore/Persistence/SaveCodec.swift` line 9 (`public static let v2FormatVersion: UInt16 = 3`): the model's `oldString` wrapped the comment differently than the file's two-line comment, so the edit could not be applied. The edit tool itself works correctly; the failure is a model slip in constructing an exact oldString inside a goal pass.

This is a recurring tool failure inside a goal pass (count 3 >= pass-tool threshold 3), not a defect in autoloop.sh/goalq.py/toolreview.py and not game-repository tooling (scripts/, checks, build, Xcode project, capture tool). Per process-improvement.md "Tooling review", a recurring tool failure inside goal passes triggers a dev loop.

## Scope

Add guidance to the implementer prompt or a runbook so goal-pass models construct exact-match oldStrings (copy from the file verbatim, preserve line wrapping/whitespace, verify against the target file before calling edit). Scope: loop prompt/instructions only; no changes to game sources, tests, or Xcode project.

## Acceptance

- No recurrence of `pass-tool :: edit :: Could not find oldString` at the pass-tool threshold (3) inside goal passes.
- Implementer prompt (or runbook) updated to instruct verbatim oldString construction with whitespace/line-wrap preservation.
- toolreview.py mark sets the finding status to goal-filed with the dev-loop goal id.

## Result

Added verbatim oldString construction guidance to the implementer prompt template in `references/roles.md` (lines 171-177). The `pass-tool :: edit :: N: public static let vNFormatVersion: UIntN = N` finding (3 occurrences) was marked `goal-filed` with this dev-loop goal id via `toolreview.py mark`. No changes to game sources, tests, or Xcode project.
Unverified: long-term recurrence prevention cannot be confirmed in this pass; will be observed over subsequent goal passes.