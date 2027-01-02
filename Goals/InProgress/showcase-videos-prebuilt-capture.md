---
id: showcase-videos-prebuilt-capture
title: Let showcase-videos.sh render with a CaptureComparison that is already built
status: inprogress
priority: 5
epic: tooling
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
complexity: 1
---

## Why

Nora asked why the demo video of a merged goal takes so long when the merge checks have just built the same code. The
merge report now keeps the release `CaptureComparison` of the merge checks and names it in
`SHOWCASE_CAPTURE_COMPARISON` when it calls `scripts/showcase-videos.sh`. The script does not know the variable yet and
builds the product again in the capture worktree, which takes minutes on a busy machine.

## Scope

- `scripts/showcase-videos.sh`: with `SHOWCASE_CAPTURE_COMPARISON` set and not empty, use that file as
  `CaptureComparison` and run no `swift` command. Without it, build as today.
- A value that is not an absolute path to an executable file is a bad argument: one `error:` line, exit 2, before
  anything is written, like the script's other argument checks. Never fall back to a build silently.
- The caller answers for the binary matching the checkout; the script cannot check it. Say so in the header comment.
- Update the header comment and the section on the script in `README.md`.
- `scripts/test-showcase-videos.sh`: a render with the variable set, in which a `swift` stub that fails proves that
  nothing is built, and the rejected values (missing file, file without execute permission, relative path).

Not in scope: what is selected and how it is rendered, the video cap, and the caller (the noirpx-notify skill, done).

## Acceptance

- `scripts/test-showcase-videos.sh` passes with the new cases, and its existing cases pass unchanged.
- With a real release `CaptureComparison` of the checkout in the variable, a range that changes a scenario gives the
  same listing and byte-identical MP4s as without it, and the output has no `swift build` lines.

## Result

`scripts/showcase-videos.sh` now renders with the file named in `SHOWCASE_CAPTURE_COMPARISON` and runs no `swift`
command. Without the variable, or with it empty, it builds as before. A value that is not an absolute path to an
executable file prints one `error:` line and exits 2 before anything is written. The script's header and `README.md`
say that the caller answers for the binary matching the checkout.

Evidence: `sh scripts/test-showcase-videos.sh` passes all 19 cases, and the new ones fail against the old script.
With a real release `CaptureComparison`, the same range listed the same two scenarios and gave byte-identical MP4s
with and without the variable, with no build lines. That comparison ran before a final amend of spacing and comments
only. `scripts/checks.sh --quick` exited 0.

Not verified: the merge report's own call with its kept binary. The script cannot detect a stale binary.

Short chain: complexity 1, no hard area.
QA skipped: tooling only (`tests-infra`), no app, Xcode project, presentation or Metal path; review and checks cover
both acceptance criteria.
No showcase scenario: tooling passes are exempt.
