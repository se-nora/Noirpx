---
id: hosted-test-watchdog-unwatched-under-load
title: The watchdog counts only the test host as the test host, not every process of the same binary
status: todo
priority: 20
epic: tooling
depends: []
blocked-by: []
areas: [tests-infra, tooling]
runner: claude
complexity: 3
refinement-costs: 1.92
refinement-costs-architect: 0.55
refinement-costs-manager: 1.37
---

## Why

`host_table` in `scripts/hosted-test-watchdog.py` matches command lines that
start with the host path or with its real path. The self-test's fake host is a
symlink to `/bin/sleep`, so during the self-test every `/bin/sleep ...` process
of this user counts as the test host (found by reading, not reproduced):

- it is measured, so case `unwatched` can report a footprint instead of
  `peak_footprint_bytes=none` (it once reported 999664);
- it counts as a live host, which silently withholds the post-mortem block, as
  seen once in case `post-mortem-relaunched`;
- `stop_run` SIGKILLs it in every case that stops a run, including a
  `/bin/sleep` stub of unit tests running in another worktree.

That a foreign sleep caused the two recorded failures is a hypothesis; the
matching itself is in the code.

## Scope

- `host_table` and its docstring: resolve symlinks in the directory of the host
  path only, not in the executable's own name. A host path given through a
  symlinked directory (`/var`, a symlinked worktree) still matches.
- `scripts/test-hosted-test-watchdog.sh`: the new cases below.
- Non-goals: limits and probe timeouts; post-mortem conditions
  (`hosted-test-watchdog-relaunched-post-mortem-under-load`); kills of recorded
  pids (`selftest-kills-own-processes-only`); `ScenarioCaptureTests`.

Showing the failure on `main` must not signal foreign processes: a case that
stops a run SIGKILLs every `/bin/sleep` of the user there. Run it with a `ps`
shim that lists only the script's own processes.

## Acceptance

- [ ] A self-test case starts its own `/bin/sleep` child as a bystander and runs
      the `unwatched`, `post-mortem-relaunched` and `never` shapes: `unwatched`
      prints exactly one warning and `peak_footprint_bytes=none`, the
      `hosted post-mortem:` block prints, and the bystander is alive after all
      three, then ended by its own pid. The case fails on `main`.
- [ ] A check shows a host given through a symlinked directory is still found.
- [ ] No existing case or assertion is removed or loosened, and
      `sh scripts/test-hosted-test-watchdog.sh` passes.
- [ ] `## Result` quotes the failing output from `main`, and states that this
      match is a candidate sender of the kill tracked in
      `scenario-capture-watchdog-outside-sigkill`, unproven for that run.

## Result
