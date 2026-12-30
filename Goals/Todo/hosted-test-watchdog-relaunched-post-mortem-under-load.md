---
id: hosted-test-watchdog-relaunched-post-mortem-under-load
title: A withheld post-mortem says which live test host withheld it
status: todo
priority: 35
epic: tooling
depends: [hosted-test-watchdog-unwatched-under-load]
blocked-by: []
areas: [tests-infra, tooling]
runner: claude
complexity: 2
refinement-costs: 1.92
refinement-costs-architect: 0.55
refinement-costs-manager: 1.37
---

## Why

Case `post-mortem-relaunched` of `scripts/test-hosted-test-watchdog.sh` failed a
delivery once (2026-12-26, load 25 to 30): exit code 137 and the memory summary
were printed, the `hosted post-mortem:` block was not. `write_post_mortem`
returns silently there, so the reason could not be read from the log. The
likeliest one, not proven, is that a foreign `/bin/sleep` counted as a live
host; `hosted-test-watchdog-unwatched-under-load` removes that match. A real
relaunched host that is still alive at exit withholds the block the same way,
and a reader takes the missing block to mean "no kill".

## Scope

- `write_post_mortem` in `scripts/hosted-test-watchdog.py`: when the command
  failed, a started test has no finish line and a listed host still runs, print
  one stderr line naming the live pid or pids. Its prefix differs from
  `hosted post-mortem:`, so existing greps for the block keep their meaning.
- The same file's header docstring and the README post-mortem paragraph.
- `scripts/test-hosted-test-watchdog.sh`: the case below.
- Non-goals: when the block itself prints; a line for ordinary failures with no
  unfinished test; host matching.

## Acceptance

- [ ] A self-test case leaves a fake host alive after the command fails with an
      unfinished test: stderr has one line saying the post-mortem was not printed
      because a test host still runs, with that host's pid; there is no
      `hosted post-mortem:` block; the exit code is unchanged. Fails on `main`.
- [ ] A passing run and a failing run with no unfinished test print no such line.
- [ ] `sh scripts/test-hosted-test-watchdog.sh` passes.
- [ ] `## Result` says the cause of the 2026-12-26 failure is not proven.

## Result
