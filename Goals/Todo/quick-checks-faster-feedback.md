---
id: quick-checks-faster-feedback
title: Quick checks report cheap failures first and catch the hosted scenario list
status: todo
priority: 60
complexity: 3
track: tooling
depends: []
blocked-by: []
areas: [tooling, tests]
runner: claude
---

## Why

Goal passes wait on checks. Static checks that take seconds run late in
`--quick`, two script self-tests (about 219 s and 46 s) run although no script
changed, and a stale hosted scenario list only shows up in the `--full` merge
gate, which then costs a whole second gate.

## Scope

`scripts/checks.sh`, tests under `Tests/` and `AppleHostTests/`, and the docs
that describe the modes. No game behavior change.

- `--quick` runs simcore-layout, edit-convention, legacy-input and the test
  inventory first.
- `--quick` runs the hosted-test-watchdog and footprint-run self-tests only when
  `scripts/` differs from `main`. `--full` always runs them.
- Move the roster sample, level three placement and resume match tests to the
  slow tier (`NOIRPX_SLOW_TESTS`), and sample fewer ticks in the
  savable-every-tick test.
- Add `scripts/checks.sh <worktree> --rerun`, the short gate `merge-goal.sh`
  runs when `main` moved after a green `--full` gate: every build `--full` does
  (hosted test bundle included, not run), the warning gate, the test inventory,
  all unit tests with the slow tier, and the static checks. It runs no hosted
  tests, ThreadSanitizer replay or script self-tests.
- Assert the ordered Cave Run scenario list against
  `SandboxCatalog.appPlayable` in a package unit test; the hosted test checks
  that the app's default matches the catalog instead of repeating the list.

## Acceptance

- Every test still runs in `--full`; moved tests show real durations there.
- `--rerun` runs the steps listed in Scope and no others; the usage line and
  the header comment describe it.
- Removing or reordering a playable scenario fails a `--quick` test.
- `--quick` on a branch that leaves `scripts/` alone skips the two self-tests
  and says so; on a branch that changes `scripts/` it runs them.

## Result

`--quick` runs the static checks and test inventory first and skips two
script self-tests when `scripts/` is unchanged; `checks.sh --rerun` is the new
short gate; three slow tests moved to the slow tier and the savable-every-tick
test samples ticks by default; the ordered Cave Run list is pinned in a package
test. Real `--quick` (5126 passed) and `--rerun` (5180 passed) runs passed.
No showcase scenario: tooling and tests only, no game behavior change.

Not verified: the time saved over many passes. `--ios` now skips the moved
tests. `docs/agent-editing-conventions.md` does not yet name `--rerun`.
