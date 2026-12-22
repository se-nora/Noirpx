---
id: checks-build-gate-selftest-case-i-starvation
title: Case I of the build gate self-test no longer fails when the host starves its fake
status: inprogress
priority: 6
complexity: 7
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
group: checks-build-gate-selftest-saturated-pass
---

## Why

In the one saturated run (`taskpolicy -b`, 8 `yes` on 8 CPUs, peak load 141,
factor 29) case I failed: "the queued build did not pass", "a timeout was
reported", and no wait mark for `xcodebuild ios` and `swift list-debug`. The
last two follow from the first (checks.sh runs under `set -e`, so after
mac-debug fails nothing else runs). Reading `scripts/build-limit.py`: the
15 s limit counts time since the last observed change of the wait mark's mtime
(`since` reset on a change, limit at `now - since >= 15`). Case I's fake
(`FAKE_MAC=queued`, `scripts/test-checks-build-gate.sh` ~139-195) starts
several processes (`basename`, `cut`, `touch`, `sleep`) before and between
touches, so under saturation one gap between touches can reach 15 s, and
build-limit.py then correctly reports a timeout. The failure is the harness
measuring host scheduling, not a defect of the limit. Unproven: this is
reasoning from the code; no run has shown which gap reached 15 s.

## Scope

All in `scripts/test-checks-build-gate.sh` (plus scratch scripts under
`.goal/`, not committed). The limits under test (15 s, the 20 s queue) and the
other 20 cases stay as they are; every change to the fake applies only when
`FAKE_MAC=queued`.

1. **Cheap reproductions, before any fix.** Reproduce case I's four failing
   lines at default priority in about 45 s, with PATH shims that delay one
   command: H1, a `cut` shim that sleeps 16 s on `-c1-10` (a gap before the
   first touch); H2, a `touch` shim that sleeps 16 s on its 3rd call (a gap
   between touches). Both must fail case I on main's script. No saturated run
   is needed for this step.
2. **Diagnose with a case-I-only saturated run.** In a scratch copy that runs
   only case I, add a sampler that logs every mtime change of the wait mark
   (and of the fake's calls file) every 0.1 s. Run it under
   `taskpolicy -b` with 8 `yes` on 8 CPUs (minutes, not 70). Report the
   start-up gap and the largest touch gap, and which one reached 15 s. Record
   the 1-minute load and, via `ps -o pri`, the priority of the self-test and of
   the `yes` processes. Run it at most three times. If no gap reaches 15 s in
   three runs, the cause is not reproduced: deliver the instrumentation and the
   two shim regressions and say "cause not reproduced" (an honest partial).
3. **Side check (read-only, seconds).** The real slot shim marks waits with
   `: > "$NOIRPX_SLOT_WAIT_MARK"` (`~/.config/opencode/skills/noirpx-loop-v2/scripts/with-slot.sh`
   ~157), the fake with `touch`. Show with `stat` after two `: > f` whether a
   truncation of an empty file changes mtime on this filesystem. If it does not,
   the real queue-exclusion is broken and the fake hides it: write that finding
   in `## Result` and file a follow-up Planning goal; do not fix
   `build-limit.py` or `with-slot.sh` here.
4. **Fix**, in bounds only. Candidates, to be chosen by the delivery
   architect from the measured gap: (F1) the fake's first statement touches the
   mark, before any command substitution; (F2) after that the fake hands off to
   one long-lived `python3 -S` loop that updates the mark every 0.2 s for 20 s
   and starts no processes; (F3) the toucher records its own largest gap, and
   when case I ends in a timeout while that gap was at least 15 s, the host
   starved the fake: retry case I up to 3 attempts, then fail with "host
   starved the fake N s (> 15 s limit) in 3 attempts". A timeout with every
   recorded gap under 15 s still fails. Out of bounds: raising or scaling the
   15 s limit or the 20 s queue, passing silently on a starved run.

Non-goals: calibrating `pace_unit_ms` / `pace_cap` and the three saturated
passes (`checks-build-gate-selftest-saturated-calibration`).

## Acceptance

1. Both shims (H1, H2) fail case I on main's `scripts/test-checks-build-gate.sh`
   and pass it on the branch; the commands and shim sources are in `## Result`.
2. `## Result` names the gap that reached 15 s in the case-I-only saturated
   run (start-up or between touches, with milliseconds, load and priorities),
   or states "cause not reproduced" after at most three runs.
3. A mutant `build-limit.py` that ignores the wait mark still fails case I, and
   only case I, with the fix in place (the retry of F3 does not hide it).
4. The side check's `stat` output and verdict are in `## Result`.
5. At default priority the wall time stays at or under 25 s; the 21 case names
   and the failing set against `git show 8d87a2d6^:scripts/checks.sh` are
   unchanged; `scripts/checks.sh <worktree> --quick` passes.
