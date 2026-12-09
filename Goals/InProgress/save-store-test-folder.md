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

Tests-only. AppleHostTests/SaveFolderIsolationTests.swift adds a guard that
the hosted test process resolves the checkout's `.build/test-saves`. It
checks that NOIRPX_SAVE_DIR is set, non-empty and absolute, and that
SaveStore.shared.savesDirectory and SaveStore.effectiveShared.savesDirectory
both equal `<checkout>/.build/test-saves`, a path derived from #filePath.
HeadlessStateRouteTests now restores NOIRPX_SAVE_DIR after HeadlessHost.init
overwrites it, so later tests in the same host do not see a deleted temporary
folder. The class is registered in the pbxproj and added to the hosted step
of `scripts/checks.sh --full`, so the guard runs at every delivery. The
variable already reached the host, so the scheme, README and SaveStore did
not change.

Evidence: `xcodebuild test -project Noirpx.xcodeproj -scheme Noirpx
-destination 'platform=macOS,arch=arm64' -only-testing:AppleHostTests`
executed 381 tests with 0 failures (TEST SUCCEEDED).
SaveFolderIsolationTests.testSharedSaveStoreUsesCheckoutTestSavesFolder and
SaveFolderIsolationTests.testTestHostEnvironmentNamesAnAbsoluteSaveFolder
both passed. A focused run on the rebased tree (SaveFolderIsolationTests +
HeadlessStateRouteTests) executed 4 tests with 0 failures. With the scheme's
NOIRPX_SAVE_DIR entry disabled the class failed 3 assertions: the variable
was missing, and both stores pointed at ~/Library/Application
Support/Noirpx/saves. The scheme was then restored with no diff against main.
The SHA-256 sums of ~/Library/Application Support/Noirpx/saves
(slot_1.meta.json, slot_1.nrsv) were identical before and after all hosted
runs. Warning gate passed with none new; checks.sh --quick exited 0. Visual
check: the Release build launches to the normal title screen. No showcase
scenario: tests-only.

Unverified:
- The full 381-test hosted run predates the final rebase onto main; the
  merge gate's --checks full hosted step reruns the class on the merged tree.
- Write isolation: no hosted test writes through the un-injected shared
  store, so `.build/test-saves` was never created. The guard proves the
  folder the shared store resolves, not an observed write landing there.
- iOS: macOS hosted tests only; no iOS test host or device run.
- The negative demo ran only the new class, not the full suite.
