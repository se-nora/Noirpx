---
id: save-store-test-folder
title: Tests and visual checks use a temporary save folder, never ~/Documents
status: planning
priority: 12
track: infra
depends: []
blocked-by: []
areas: [persistence-io, app-host]
runner: claude
---

## Why

`SaveStore` always uses ~/Documents/noirpx/saves, and it has no environment or
launch-argument override. The `run-load-transition` visual check therefore
wrote, and deliberately corrupted, a real slot 1 that the pass was not allowed
to delete. Reading ~/Documents from a test host may also trigger the macOS
privacy prompt suspected in `full-gate-test-host-hang`.

## Scope

- An environment variable or launch argument (for example
  `NOIRPX_SAVE_DIR`) that points `SaveStore.effectiveShared` at another
  folder, used by xcodebuild test runs and by the visual-check recipe in the
  project docs.
- Out of scope: the save format, and moving the default folder.

## Acceptance

- A draft for the refinement pass: launching the Release app with the override
  writes saves only under the given folder; AppleHost tests and the visual-check
  recipe never touch ~/Documents.

## Result

Written at delivery.
