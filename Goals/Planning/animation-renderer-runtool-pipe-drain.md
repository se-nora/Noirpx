---
id: animation-renderer-runtool-pipe-drain
title: Drain TestAnimationRenderer subprocess pipes before waiting for exit
status: planning
priority: 60
track: infra
depends: []
blocked-by: []
areas: [test]
group: ""
runner: claude
complexity: 2
---

## Why

`TestAnimationRendererTests.runTool` calls `process.waitUntilExit()` before it
reads stdout and stderr with `readDataToEndOfFile()`. If the tool ever writes
more than a pipe buffer (about 64 KB) to either stream, the tool blocks on its
write while the test blocks on the exit, and the unit-test step hangs until its
timeout instead of failing. The tool's output is small today, so this has not
happened, but these 7 tests now run on every `scripts/checks.sh` pass.

## Scope

- Only `Tests/SimulationCoreTests/TestAnimationRendererTests.swift`: read both
  pipes before or concurrently with `waitUntilExit()`, so a large output cannot
  deadlock.
- No change to the tool's sources, the assertions, or the test count.

## Acceptance

- `runTool` drains stdout and stderr in a way that cannot block on a full pipe
  (the diff shows the reads happen before or concurrently with
  `waitUntilExit()`).
- A focused test that makes the tool write more than 64 KB to one stream
  finishes without hanging; if no existing flag can produce that much output,
  the diff says so and a unit-level check of the helper is used instead.
- All 7 `TestAnimationRendererTests` still pass under `-c release` and
  `-c debug`; `scripts/checks.sh <wt> --quick` exits 0 with the skipped count
  unchanged at 32.

## Result
