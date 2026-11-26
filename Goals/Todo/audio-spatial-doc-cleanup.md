---
id: audio-spatial-doc-cleanup
title: Correct audio-spatial doc version label and hypotf claim
status: todo
priority: 3
track: noita
depends: [audio-spatial]
blocked-by: []
areas: [audio, docs]
group: audio
# Previously incorrectly marked as merged (version 0.93.7).
# Worktree and branch exist but were never actually merged to main.
# The branch has a "fake merge commit" (06e0a05 "audio-spatial-doc-cleanup: merge agent/audio-spatial-doc-cleanup into main")
# but no real merge commit on main. The goal was incorrectly marked done.
# Worktree: /Users/nora/Noirpx-worktrees/audio-spatial-doc-cleanup
# Branch: agent/audio-spatial-doc-cleanup
# Last commit: 06e0a05 (ahead of main by N commits)
# Working tree: clean
# Action needed: Rebase branch onto current main, verify work, then run merge-goal.sh
---

## Why

Review found two documentation issues in `docs/interfaces/host-and-input.md`:
1. Line 116 labels the increment "this increment, v0.91.0" but MARKETING_VERSION in the codebase was 0.92.3 pre-merge (project.pbxproj four configs). Per AGENTS.md, version is only bumped at integration (merge-goal.sh set minor to 0.93.0). The doc should not cite a stale version.
2. Line 123 claims "Bit-identical across macOS/iOS" for `hypotf` — cross-platform bit-identity is unverified (hypotf is not an IEEE-correctly-rounded function).

## Scope

- Drop the version label from the heading, or replace with a generic reference (e.g., "this increment").
- Soften the hypotf claim to "deterministic for identical inputs on a given platform" or add evidence/cross-platform test.

## Acceptance

- docs/interfaces/host-and-input.md no longer cites a stale MARKETING_VERSION.
- hypotf claim is accurate or evidence-linked.

## Non-Goals

- Add cross-platform CI or test infrastructure.
- Change SpatialAudio.swift implementation.

## Result

Previously marked as merged but never actually merged to main. Worktree and branch exist at /Users/nora/Noirpx-worktrees/audio-spatial-doc-cleanup with branch agent/audio-spatial-doc-cleanup. Needs rebase and proper merge via merge-goal.sh.