---
id: save-store-test-folder
title: Confirm app host tests stay inside the temporary save folder
status: inprogress
priority: 2
track: infra
depends: []
blocked-by: []
areas: [persistence-io, app-host]
complexity: 2
runner: opencode, claude
---

## Why

A test run must never read or write the player's saves (PLAN.md: saves are
authoritative state with explicit failure handling). The `Noirpx` scheme's Test
action sets `NOIRPX_SAVE_DIR` to `$(PROJECT_DIR)/.build/test-saves`, and
`SaveStore.shared` resolves its folder from that variable, but nothing checks
that the test host process receives it: most `AppleHostTests` inject their own
store with `SaveStore.setSharedForTesting`, and no `AppleHostTests` run has
been observed against the real folder.

## Scope

- One `AppleHostTests` test (next to the existing host tests, for example in
  `GameModelTitleScreenTests.swift` or its own file) asserts, with no injected
  store, that `SaveStore.shared.savesDirectory` is the absolute
  `.build/test-saves` folder of the checkout and that the process environment
  carries `SaveStore.directoryEnvironmentKey`. It fails when the scheme stops
  passing the variable, so the guard stays after this goal.
- One observed full `AppleHostTests` run with a checksum listing of
  `~/Library/Application Support/Noirpx` taken before and after.
- If the variable does not reach the host, fix the scheme
  (`Noirpx.xcodeproj/xcshareddata/xcschemes/Noirpx.xcscheme`) and keep the
  README "Save folder" paragraph true.

Non-goals: the save format, the default folder, the headless mode's own save
folder, the Release `MetalRendererTests` hang (`full-gate-test-host-hang`).

## Acceptance

- `xcodebuild test -project Noirpx.xcodeproj -scheme Noirpx -destination 'platform=macOS,arch=arm64' -only-testing:AppleHostTests`
  executes with 0 failures; `## Result` states the executed test count and
  names the new test as passed.
- The new test fails when run with the scheme's `NOIRPX_SAVE_DIR` entry
  disabled (shown once, then restored).
- `find "$HOME/Library/Application Support/Noirpx" -type f -exec shasum -a 256 {} +`
  (or the fact that the folder does not exist) is identical before and after
  the run; both outputs are in the QA evidence.
- If the test host cannot start in this session, `## Result` records the exact
  error and the goal is blocked on a GUI session instead of looping.
- No showcase scenario: tests-only.

## Result

Written at delivery.
