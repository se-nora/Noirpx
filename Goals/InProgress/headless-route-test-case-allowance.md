---
id: headless-route-test-case-allowance
title: The all-routes hosted test fits its allowance on a busy machine
status: inprogress
priority: 40
complexity: 3
track: tooling
depends: []
blocked-by: []
areas: [tests-infra, app-host]
runner: claude
---

## Why

`HeadlessStateRouteTests.testEveryRouteReachesItsScreen` runs every headless
route (29 today) inside one XCTest case, and `scripts/checks.sh` passes
`-default-test-execution-time-allowance 1800` with no maximum, so 1800 s is the
allowance of that case. The only other clock, the 600 s `until` hang limit
(`HeadlessCommand.defaultUntilTimeoutMilliseconds`), applies per wait. Logged
gate runs (Dec 19 to 20,
`.build/checks-logs/hosted-tests-macOS-Release-all-AppleHostTests-.log` in the
worktrees `integration-main`, `headless-host-surface-wait-hang-limit` and
`save-creature-id-allocator-overflow`) show the case taking 115.2, 119.5 and
131.6 s, with no priority or load recorded. At the 20x to 100x slowdown seen
for hosted tests under delivery load it would take 2,300 to 13,000 s, so the
case allowance would fail first. Two routes that each hang for the 600 s wait
limit already exceed 1800 s at any load, and take every later route with them.
The 2026-12-13 host kill described in `checks-hosted-host-low-swap-kill` may
have been this case hitting its allowance; nobody checked.

## Scope

- Split the loop of `testEveryRouteReachesItsScreen` into fixed groups of
  routes, one XCTest case each, in `AppleHostTests/HeadlessStateRouteTests.swift`:
  move the per-route body into a `runRoute(_:)` helper; move the save-store
  setup and teardown into `setUp`/`tearDown` (or a shared helper) so each case
  isolates its own save directory; add 10 one-line cases
  `testRouteGroup0 ... testRouteGroup9` that each run the routes whose index in
  the sorted route list satisfies `index % 10 == k`. A new route file is then
  tested without editing the test. Group membership may shift when routes are
  added, which is harmless since every failure message carries `route.name`.
- A failure inside a route (the `return XCTFail` in the sanctuary perk check)
  must end only that route, not every later route in its group.
- Add `testRouteGroupsStayBounded`: fails with a message saying to add route
  groups when `routes().count` exceeds `10 * 4`. A count, not a timing check.
- Keep `testEveryAppScreenHasARoute` and `testRoutesLeaveUntilOnTheSharedLimit`
  as they are. `scripts/checks.sh` and `scripts/hosted-test-watchdog.py` stay
  unchanged. Do not add a per-case `executionTimeAllowance` override: it would
  weaken the hang guard and still lose every later route when one hangs.
- Measurement, taken by the delivery pass (it is not a precondition of the
  split, which holds whatever the figures are): run the hosted route cases
  alone at background priority and under load, the way `scripts/checks.sh`
  runs hosted tests. Run `build-for-testing` as `checks.sh` does, then the same
  `hosted-test-watchdog.py ... xcodebuild test-without-building` command with
  `-only-testing:AppleHostTests/HeadlessStateRouteTests` under `taskpolicy -b`,
  output in `.goal/`. The test host is launched by testmanagerd, not xcodebuild,
  so `taskpolicy -b xcodebuild` may leave it at default priority: sample
  `ps -o pid,pri,nice,etime` of the host every 10 s, and if it is not
  backgrounded, apply `taskpolicy -b -p <hostpid>` once it starts (check
  `man taskpolicy` first). Record `sysctl -n vm.loadavg` before, every 10 s
  during and after. For load, run a second `scripts/run-unit-tests.py` or
  `scripts/checks.sh` in another worktree beside it if a heavy slot is free,
  plus `yes > /dev/null` per logical core. The per-case `passed (N seconds)`
  lines give each group's time. If the runner denies `taskpolicy`, `sysctl` or
  `yes`, or no load can be applied, say so in `## Result` and mark the loaded
  run unverified; do not retry the same denied call.
- Update `docs/game-states.md` (about line 43) if it names the single case.
  Reword mentions of `testEveryRouteReachesItsScreen` in
  `Goals/Todo/checks-hosted-host-low-swap-kill/` and
  `Goals/Todo/headless-host-surface-wait-hang-limit.md` only where they would
  be stale (wording, not scope), or list them in `## Result`.
- Non-goals: other `AppleHostTests` cases, the 1800 s allowance itself, the
  watchdog limits, the per-route wait limits, the route scripts.

## Acceptance

- `grep -n "func testRouteGroup" AppleHostTests/HeadlessStateRouteTests.swift`
  lists 10 cases, no case loops over every route, and
  `testEveryAppScreenHasARoute` still passes. A route script added locally (not
  committed) is run by exactly one group.
- The hosted route class passes under
  `xcodebuild ... -only-testing:AppleHostTests/HeadlessStateRouteTests` at
  default priority; the 10 per-case times are in `## Result`, and the slowest
  group is well under the 115 to 132 s of the single case before.
- `## Result` quotes the three logged figures above and states the measured
  background-priority wall time of the slowest group and of the whole class,
  the load average range, the test host's `pri`/`nice` during the run, and the
  margin `1800 / T`, where T is the slowest group's time. Margin rule: T x 4
  must not exceed 1800 s (T <= 450 s), which also keeps 600 s + T under 1800 s
  so a hung wait reports its own message first. If the loaded run could not be
  taken, `## Result` says so and marks the margin unverified.

## Result

The single all-routes hosted case is now ten cases, `testRouteGroup0` to
`testRouteGroup9` (route index modulo 10). A failing route ends only itself,
`testRouteGroupsStayBounded` caps the list at 40 routes, and each case has its
own save directory. Margin unverified: the test host was never backgrounded.

- Before the split, the single case took 115.2, 119.5 and 131.6 s.
- Default priority, after the split and before two message-only edits (30
  routes, host priority not sampled): groups 0 to 9 took 9.594, 17.535,
  25.367, 17.658, 15.820, 26.339, 14.217, 8.304, 10.696 and 5.245 s; class
  150.882 s.
- `grep -nE "func testRouteGroup[0-9]"` lists the ten cases. The plain pattern
  under Acceptance also matches `testRouteGroupsStayBounded` (11 lines).
- Probe (an uncommitted route that never leaves the title screen):
  `testRouteGroup0` alone ran it and failed with `XCTAssertEqual failed:
  ("title") is not equal to ("settings") - zz-probe: no run loaded, route types
  no seed`. The other 14 tests passed.
- Loaded run on the final file, without `taskpolicy` (so also its
  default-priority pass): all 15 passed. Groups 0 to 9 took 10.742, 18.218,
  25.594, 17.925, 16.486, 26.791, 14.284, 8.600, 11.115 and 5.506 s.
- T = 26.791 s (`testRouteGroup5`), class 155.406 s, 1800 / T = 67.2.
- One-minute load from `os.getloadavg` (`sysctl` not permitted): 14.50 while
  queued and 6.43 when the load started, 6.43 to 29.04 during the run, 25.92
  after.
- Test host `pri` 46 at launch and 54 during the tests, `nice` 0. Eight `yes`
  processes ran at `pri` 17 to 46. That is below the host, so the load competed
  only weakly.
- `taskpolicy -b xcodebuild -version` was denied by the runner.
  `taskpolicy -b -p <hostpid>` was not attempted after that denial.
- At the 20x to 100x delivery slowdown cited under Why, 26.791 s becomes 536
  to 2,679 s: the low end already misses the 450 s margin rule and the high
  end exceeds 1800 s. The split lowers the risk; it does not show it is gone.

Unverified: the margin at background priority (`host_pri` was 54, not 4 or
less), and behaviour under delivery load. The probe route sorts last, so no run
showed a later route continuing after a failed one.

`testEveryRouteReachesItsScreen` is still named in
`Goals/Planning/hosted-suite-footprint-growth.md:41` and
`scripts/hosted-test-watchdog.py:105`; both are left alone. No showcase scenario
applies: tests only, nothing visible.
