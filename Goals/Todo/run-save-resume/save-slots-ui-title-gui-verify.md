---
id: save-slots-ui-title-gui-verify
title: Run slot-picker host tests and Release visual check in a GUI session
status: todo
priority: 8
complexity: 3
track: noita
depends: [save-slots-ui-title]
blocked-by: []
areas: [app-host]
group: run-save-resume
---

## Why

`save-slots-ui-title` shipped with its AppleHost `GameModel` slot-picker tests never executed (the XCTest host hung before connecting) and its Release visual check unverified (screen capture failed with SCStreamErrorDomain -3811). Both came from an unattended night pass without a usable GUI session. `save-slots-ui-pause` builds on the same picker wiring, so it should be proven first.

## Scope

In an attended or daytime session with a working GUI login, run the existing slot-picker AppleHost tests and the Release visual check. Fix only defects those runs expose in the slot-picker wiring or its tests; no new features.

Out of scope: new picker features, save mode, corrupted-slot deletion.

## Acceptance

- [ ] `xcodebuild test -project Noirpx.xcodeproj -scheme Noirpx -destination 'platform=macOS' -only-testing:AppleHostTests/GameModelTitleScreenTests -only-testing:AppleHostTests/RunLoadTransitionTests` executes and reports 0 failures, with the executed test count stated
- [ ] Release build PNGs with screenctl: (a) picker showing one occupied, one corrupted, one empty card; (b) plain title after Close; (c) run resumed after selecting the occupied card; optional (d) Continue greyed with an empty save folder
- [ ] Save folder isolated via a `CFFIXED_USER_HOME` fake home inside the worktree, or `~/Documents/noirpx/saves` backed up before and restored after, stated in `## Result`
- [ ] Launched app PID confirmed exited
- [ ] If either run still cannot execute, `## Result` records the exact error and what was tried, and the goal is blocked on a GUI session instead of looping

## Result
