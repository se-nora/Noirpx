---
id: run-unit-tests-kill-fallback-survivor
title: Aborting the unit test runner leaves no test process alive when ps fails
status: todo
priority: 40
epic: tooling
depends: [kill-trees-fallback-survivor]
blocked-by: []
areas: [tooling, tests-infra]
runner: claude
complexity: 3
---

## Why

`scripts/run-unit-tests.py` has its own `kill_trees` with the same silent
fallback: when `ps` fails or passes the deadline, a descendant in its own
process group that no read saw survives. Its docstring says `swift test` puts
test processes in their own groups, so an aborted run can leave them running on
a host that is already loaded.

## Scope

- `scripts/run-unit-tests.py`: when `ps` cannot be read, use the in-process
  reader added by `kill-trees-fallback-survivor`, loaded from
  `scripts/hosted-test-watchdog.py` as `scripts/memory-headroom-gate.py` loads
  `run_bounded`; no second copy of the ctypes code. `ps` stays the first reader
  and the source of CPU times. Print one line if no reader works.
- Docstrings in both scripts that describe the fallback or say neither imports
  the other.
- `scripts/test-run-unit-tests.sh`.
- Non-goals: limits, stall rules, CPU sampling.

## Acceptance

- [ ] In `scripts/test-run-unit-tests.sh`, cases `kill-trees-stuck-ps`,
      `kill-trees-missing-ps`, `kill-trees-failing-ps` and
      `kill-trees-garbage-ps` require the grandchild to die. Each fails on
      `main`.
- [ ] The script passes, with no case removed or bound raised.
- [ ] If any self-test stubs or copies `run-unit-tests.py` without the watchdog
      beside it, it still passes.

## Result
