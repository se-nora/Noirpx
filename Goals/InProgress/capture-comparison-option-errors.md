---
id: capture-comparison-option-errors
title: Reject bad CaptureComparison --ref option values
status: inprogress
priority: 60
complexity: 2
epic: tooling
depends: [capture-comparison-ref-mode, beacon-run-removal]
blocked-by: []
areas: [capture-tools]
runner: claude
---

## Why

On the `--ref` path of `CaptureComparison`, which makes the merge report's world
video, a bad `--seed`, `--ticks`, `--width`, `--height` or `--world-type` value
silently becomes a default (`parseArgs` in
`Sources/CaptureComparison/main.swift`). The video can then show another world
than asked for. After this change the tool says which value is bad and stops.
This serves the merge report's before/after evidence.

## Scope

- `LegacyArgumentError` gains one case that names the option and the value. It
  takes the existing path: error and usage on stderr, exit 1.
- Accepted: `--seed` any `UInt64`; `--ticks`, `--width`, `--height` integers
  above 0; `--world-type` a `WorldType` raw value.
- `--fps` stays accepted and ignored.
- Defaults for omitted options do not change.

Out of scope: the `--scenario` path, new options, upper limits.

## Acceptance

- [ ] Cases in `CaptureComparisonRefModeTests`, using `assertRejected`: for
      each of the five options a non-numeric or unknown value, and 0 for
      `--ticks`, `--width` and `--height`, exit 1 with the option and value in
      stderr, usage printed, empty stdout.
- [ ] Existing tests in that file pass unchanged, including the valid
      `--ref` run.
- [ ] Zero new warnings.

## Result

A bad `--seed`, `--ticks`, `--width` or `--height` value on the `--ref` path now
prints `invalid value for <option>: <value>` and the usage on stderr and exits 1.
It reuses the existing `LegacyArgumentError.invalidValue`; `--world-type` already
rejected unknown values before this change. The README says what is accepted.

Short chain: complexity 2, no hard area. Reviewer approved with no findings; the
new test fails on main and passes here; `scripts/checks.sh --quick` passed.
QA skipped: tool-only change, and the review and checks cover every criterion.
No showcase scenario: tooling goal.

Unverified: negative values and a `--seed` above `UInt64` have no test of their
own; the app builds and full checks are left to the delivery merge.
