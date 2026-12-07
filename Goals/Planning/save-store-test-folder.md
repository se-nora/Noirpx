---
id: save-store-test-folder
title: Confirm app host tests stay inside the temporary save folder
status: planning
priority: 12
track: infra
depends: []
blocked-by: []
areas: [persistence-io, app-host]
runner: claude
---

## Why

`NOIRPX_SAVE_DIR` overrides the save folder, the `Noirpx` scheme's Test action
sets it to `.build/test-saves`, and the README gives the visual-check launch
command. The generated test run file carries the variable, but no
`AppleHostTests` run has been observed with it.

## Scope

- Run `AppleHostTests` and confirm that the test host reads and writes saves
  only under `.build/test-saves`.
- Out of scope: the save format and the default folder.

## Acceptance

- A draft for the refinement pass: an `AppleHostTests` run leaves
  `~/Library/Application Support/Noirpx` unchanged.

## Result

Written at delivery.
