---
id: audio-spatial-doc-cleanup-filename-fix
title: Fix filename mismatch on audio-spatial-doc-cleanup goal file
status: planning
priority: 1
track: infra
depends: []
areas: [tests-infra, goals-infra]
---

## Why

`goalq validate rc=1` reports `Goals/Todo/0.93.7.audio-spatial-doc-cleanup.md: file name must be <id>.md for 'audio-spatial-doc-cleanup' (or <ParentFolder>.md)`. 6 occurrences in the tooling digest. The goal id is `audio-spatial-doc-cleanup` but the file is named `0.93.7.audio-spatial-doc-cleanup.md`, which does not match the required `<id>.md` pattern. This blocks dispatching.

The file was moved between Goals/Merged and Goals/Todo by repair commits (658bf43a40, 3e6e70737d) that preserved the old version-prefixed name instead of renaming to the id-based name.

## Scope

Rename `Goals/Todo/0.93.7.audio-spatial-doc-cleanup.md` to `Goals/Todo/audio-spatial-doc-cleanup.md` (and any equivalent in Goals/Merged/Goals/Planning) so the filename matches the goal id. Update any references if needed. Do not modify game source files.

## Acceptance

- `goalq validate` exits 0 on main (no filename mismatch errors)
- `goalq ready --limit 2` exits 0
- No game source files modified