---
id: docs-jump-buffer-consistency
title: Fix stale rules version and jump text in interface docs
status: inprogress
priority: 70
complexity: 1
epic: tooling
depends: [character-input-buffer]
blocked-by: []
areas: [docs-interfaces]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

Interface docs are present-tense blueprints (project rule on docs). One states a rules version that is no longer true,
one section reads as release notes, and an empty scratch test file is still tracked.

## Scope

Docs and one file deletion, no behavior change.

- `docs/interfaces/materials-reactions.md`: two sentences say "`SaveCodec.rulesVersion` 26" (near lines 222 and 293);
  the value in `SaveCodec.swift` is 36. Reword them so they state no number. Leave sentences that record which version
  introduced a rule.
- `docs/interfaces/host-and-input.md`, "Held-jump input for levitation": rewrite in the present tense. Remove
  "this increment, v0.39.0" and the old-replay and backward-compatibility remarks. State what
  `GameplayInput.consumeTick()` returns: `jump` is the press edge and `heldJump` is the held state of
  `GameplayControls.jump` (keyboard or touch). If `remove-legacy-gameplay-input` has merged, describe its replacement
  instead.
- Delete `Tests/SandboxScenariosTests/TmpMeasure.swift` (tracked, empty).

## Acceptance

- [ ] `grep -rn "rulesVersion\` 26" docs` finds nothing.
- [ ] The held-jump section matches `GameplayInput.swift` (or its replacement) and names no release.
- [ ] `git ls-files Tests/SandboxScenariosTests/TmpMeasure.swift` prints nothing.
- [ ] `scripts/checks.sh <worktree> --quick` exits 0.

## Result

Interface docs now match the code. The two sentences in `docs/interfaces/materials-reactions.md` name
`SaveCodec.rulesVersion` without a number. The "Held-jump input for levitation" section of
`docs/interfaces/host-and-input.md` is in the present tense, names no release, and describes the `jump` press edge and
the `heldJump` held state. The empty `Tests/SandboxScenariosTests/TmpMeasure.swift` is deleted. No behavior change.

QA skipped: docs and test cleanup only, with no visual or host areas or paths; code review (APPROVE), test (PASS,
`checks.sh --quick` exit 0) and product owner (ACCEPT) cover every criterion. No showcase scenario: docs and test
cleanup only.

Unverified: macOS and iOS app builds and launch (no app source changed), the 63 tests the quick run skipped, and the
described input behavior on a real keyboard, touch device or VoiceOver (checked against the source only).
