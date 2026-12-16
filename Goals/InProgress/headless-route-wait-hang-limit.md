---
id: headless-route-wait-hang-limit
title: Headless route waits hold on a busy machine
status: inprogress
priority: 6
complexity: 3
track: tooling
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

`hosted-test-wall-clock-guards` gave every hang-guard wait in `AppleHostTests/`
one generous shared limit, because delivery gates run at background priority
and load averages near 70, where hosted tests run 20 to over 100 times slower.
The headless route scripts still carry their own short limits:
`scripts/headless-states/*.script` has 21 `until ... timeout=` lines in 19
scripts (`until loaded timeout=120000`, `until hurt timeout=30000`,
`until screen=died timeout=60000`). `HeadlessStateRouteTests` runs them as
hosted tests, so under the same load they fail on the clock and cost a whole
checks run, as the 30 s waits did.

## Scope

- One shared generous limit for the route waits: a script-level default or a
  route-runner cap derived from one constant, chosen where it is smallest to
  change (`AppleHost/Headless/HeadlessCommand.swift` accepts `timeout=` values
  in `HeadlessCommand.millisecondsRange`, `0...3_600_000`; the limit stays inside
  that range). The scripts then stop repeating per-script numbers for waits that
  only guard against a hang.
- A route whose event never fires still fails with its own message, and a
  passing route is no slower: a wait returns as soon as its condition holds.
- `docs/game-states.md` describes the script wait syntax; update it if the
  syntax or default changes.
- Non-goals: `AppleHostTests/` waits other than `HeadlessStateRouteTests`
  (`hosted-test-wall-clock-guards`), the dig-to-exit route
  (`headless-dig-to-exit-timing-independent`), `scripts/hosted-test-watchdog.py`
  limits.

## Acceptance

- `grep -rn "timeout=" scripts/headless-states` shows no wait whose number is
  below the shared limit, or no `timeout=` at all when the default applies; the
  Result lists each former hit and its disposition.
- With the shared limit lowered to a few seconds (local, not committed), a route
  whose event never fires fails with its own message in about that time; the
  failure text is quoted in `## Result`.
- `HeadlessStateRouteTests` passes at default priority and the wall time of each
  route is within 10% of before; the figures are in `## Result`.

## Result

Route `until` waits have one hang limit of 600 s
(`HeadlessCommand.defaultUntilTimeoutMilliseconds`), and the scripts no longer
carry their own. `dig-to-exit` keeps 60 s under its own constant.
`scripts/footprint-run.py` allows 900 s per route (was 600 s, equal to the new
wait limit), so a hung wait reports its own message first; this assumes app
start plus the rest of a route take under 300 s. Code review APPROVE, tests
PASS, QA accept with limits, PO ACCEPT.

**Former hits.** 21 suffixes in 17 files (not 19 as `## Why` says), all removed
so each wait takes the 600 s default:

- `until loaded timeout=120000` (17): cave-run, daily-run, debug-panel, died,
  explosion-brush, inventory, map, material-picker, paused, sanctuary,
  streamed-corridor, streamed-creature, streamed-died, streamed-gallery,
  streamed-hurt, streamed-map, streamed-run.
- `until hurt timeout=30000` (2): streamed-corridor, streamed-hurt.
- `until screen=died timeout=60000` (2): died, streamed-died.

**Forced failure** (default lowered to 20 s, `until screen=died` appended to
`paused.script`, not committed). Hosted:

    paused: until screen=died: {"error":"timed out after 20000 ms (screen paused)","ok":false}

`scripts/noirpx-headless goto` exited 1 after about 26 s, leaving no instance:

    noirpx-headless: paused: `until screen=died` failed: timed out after 20000 ms (screen paused)

The goto exit code and stderr line were observed but not saved to a file.

**Tests.** `HeadlessCommandTests` and `HeadlessStateRouteTests`: 11 tests, 0
failures, host at default priority (pri 54, nice 0; one sample in that run).
`scripts/checks.sh --quick` exit 0 (3182 passed, 45 skipped).

**Wall time per route**, seconds, three interleaved samples per side. All 22
are within 10% by median. The evidence for "no slower" is weak for cave-run
(1.094) and daily-run (1.088), which are close to the limit, and the load was
uneven: 1-minute load at each sample start, in run order (before1, after1, ...)
was 40.2, 19.2, 15.3, 15.8, 20.7, 13.2. A wait returns as soon as its condition
holds, so the limit is not on the passing path. Every sampled host row was pri
54, nice 0 (before1 has only two samples).

| route | before 1/2/3 | after 1/2/3 | before median | after median | ratio |
|---|---|---|---|---|---|
| cave-run | 4.280 / 3.817 / 3.801 | 4.202 / 3.934 / 4.175 | 3.817 | 4.175 | 1.094 |
| daily-run | 3.967 / 3.603 / 3.681 | 4.315 / 3.560 / 4.005 | 3.681 | 4.005 | 1.088 |
| debug-panel | 4.164 / 3.738 / 4.240 | 4.424 / 3.861 / 4.051 | 4.164 | 4.051 | 0.973 |
| died | 7.671 / 7.149 / 7.432 | 7.888 / 7.593 / 7.339 | 7.432 | 7.593 | 1.022 |
| explosion-brush | 4.792 / 4.584 / 4.855 | 4.960 / 4.898 / 4.907 | 4.792 | 4.907 | 1.024 |
| inventory | 4.659 / 3.957 / 4.364 | 4.428 / 4.356 / 4.344 | 4.364 | 4.356 | 0.998 |
| map | 4.751 / 4.318 / 4.235 | 4.338 / 4.503 / 4.423 | 4.318 | 4.423 | 1.024 |
| material-picker | 4.746 / 4.635 / 4.623 | 4.528 / 4.534 / 4.442 | 4.635 | 4.528 | 0.977 |
| paused | 4.786 / 4.592 / 4.659 | 4.642 / 4.608 / 4.562 | 4.659 | 4.608 | 0.989 |
| sanctuary | 8.821 / 8.662 / 8.820 | 8.538 / 8.734 / 8.579 | 8.820 | 8.579 | 0.973 |
| sandbox-list | 0.641 / 0.639 / 0.647 | 0.648 / 0.646 / 0.646 | 0.641 | 0.646 | 1.007 |
| sandbox-scene | 2.180 / 2.200 / 2.196 | 2.213 / 2.215 / 2.212 | 2.196 | 2.213 | 1.008 |
| seed-entry | 0.632 / 0.622 / 0.633 | 0.630 / 0.639 / 0.633 | 0.632 | 0.633 | 1.002 |
| settings | 0.627 / 0.630 / 0.637 | 0.633 / 0.646 / 0.634 | 0.630 | 0.634 | 1.006 |
| streamed-corridor | 2.164 / 2.156 / 2.166 | 2.146 / 2.183 / 2.176 | 2.164 | 2.176 | 1.006 |
| streamed-creature | 2.394 / 2.382 / 2.396 | 2.397 / 2.419 / 2.399 | 2.394 | 2.399 | 1.002 |
| streamed-died | 7.748 / 7.786 / 7.777 | 7.776 / 7.788 / 7.756 | 7.777 | 7.776 | 1.000 |
| streamed-gallery | 2.310 / 2.335 / 2.335 | 2.324 / 2.328 / 2.327 | 2.335 | 2.327 | 0.997 |
| streamed-hurt | 2.165 / 2.166 / 2.185 | 2.166 / 2.188 / 2.168 | 2.166 | 2.168 | 1.001 |
| streamed-map | 9.049 / 9.000 / 9.028 | 9.086 / 9.101 / 8.966 | 9.028 | 9.086 | 1.006 |
| streamed-run | 2.333 / 2.312 / 2.337 | 2.309 / 2.324 / 2.307 | 2.333 | 2.309 | 0.990 |
| title | 0.586 / 0.589 / 0.585 | 0.586 / 0.593 / 0.594 | 0.586 | 0.593 | 1.012 |

**Visual check.** PASS: the paused and streamed-died captures are identical
before and after.

**Showcase scenario.** Exempt: test and headless tooling only.

**Unverified.** Routes at background priority under delivery load, the
condition this goal is for; a wait running the full 600 s; `footprint-run` at
900 s against a hung route; whether `testRoutesLeaveUntilOnTheSharedLimit`
fails on `main`. The iOS build and app-build warning gate were not run before
delivery; delivery runs them.

**Follow-ups.** `headless-smoke-wait-hang-limit` (short waits left in the smoke
script and the 60 s `dig-to-exit` limit the sanctuary route depends on);
`headless-route-test-case-allowance` (all routes share one 1800 s test case).
The `died` route's drag durations are also wall-clock.
