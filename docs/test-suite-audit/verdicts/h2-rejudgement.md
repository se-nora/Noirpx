## Re-judgement of HeadlessHostTests/testDigToExitBlocksUntilTheSanctuary

The first verdict for this hosted test (packet hosted-run-2) was "cheaper". The test was deleted, and a Fable reviewer
judged the deletion again. This file records that answer.

| test | verdict | covering test | status |
|---|---|---|---|
| `HeadlessHostTests.testDigToExitBlocksUntilTheSanctuary` (4.4 s, baseline run) | covered | `HeadlessStateRouteTests.testRouteGroup0` to `testRouteGroup9` | done |

Reason:

- The five sanctuary routes run the same `HeadlessSession.digToExit` and assert `elapsedMs`, `.inSanctuary` and full
  health. The recorded break fails all of those route groups.
- The earlier label, and the statement that the routes "check everything" the test checked, were wrong.
- One real gap remained: the screen field. The added assertions close it. With the state reply's screen faked, all ten
  route groups fail at `HeadlessStateRouteTests.swift:141`.
- The pre-dig not-in-sanctuary check is covered by the refusal in `GameModel.digToExit`, by `DigToExitWatch` and by
  the `.inSanctuary` check.

Proofs:

- Break "digToExit returns before the dig is watched": route groups 1 to 5 fail at
  `HeadlessStateRouteTests.swift:218`, "dig-to-exit returned outside the sanctuary: notInSanctuary". The other five
  groups hold no sanctuary route and pass.
- Break "the `state` reply's screen is always `title`": 15 tests, 28 failures, all ten route groups fail at
  `HeadlessStateRouteTests.swift:141`. With the break removed: 15 tests, 0 failures.
- The assertion that the app screen is `.playing` after `dig-to-exit` (line 220) has its own break: `model.pause()`
  added where `HeadlessSession.digToExit` sees `.arrived` fails `testRouteGroup1` at `HeadlessStateRouteTests.swift:220`,
  `("paused") is not equal to ("playing") - sanctuary-perk-taken`.
