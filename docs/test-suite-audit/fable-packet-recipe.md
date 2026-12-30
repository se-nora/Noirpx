# How the Fable verdict packets are built

This is the recipe for judging the value of tests with Fable subagents, as the first round of the test suite audit did
it. The packets and the scripts that generated them are scratch and are not committed. `fable-batches.tsv` lists every
batch with its classes and whether it was judged; `verdicts/` holds what came back.

## Batching

- Every unit and hosted test class of 5 s or more is in exactly one packet: 47 packets, 1,997 tests. One more packet
  holds the 14 script self-tests.
- Batches follow the area: worldgen, streamed, saves, replay, scenarios, presentation, hosted-run, hosted-io, gate.
- A packet is at most 80,000 bytes, so that one reviewer reads it whole.
- A batch whose classes are all in files held by other work is not sent until the files are free.
- Times in a packet come from one gate run and are marked with how loaded it was.

## Packet contents

In this order:

1. `# Evidence packet <batch>: N tests`.
2. `## Rules (quoted from the goal and its brief)`. Quoted, not paraphrased:
   - the six verdicts: keep; cheaper ("same guarantee for less work (fewer seeds or ticks, smaller world, shared
     fixture, split so it runs in parallel, a unit test in place of a hosted one)"); duplicate ("another named test
     asserts the same thing"); covered ("a broader named test fails whenever this one would"); outdated ("tests
     behaviour, API or a decision that no longer exists"); low value ("cannot realistically fail, restates the
     implementation, or is a one-off measurement or evidence picture that asserts nothing useful");
   - `duplicate` and `covered` are proved by breaking the behaviour on purpose; line coverage is not proof;
   - search the open goals before calling something outdated;
   - determinism, replay, save and resume, and thread safety each keep a test that fails when they break;
   - no subset selection and no tier the gate skips; game behaviour, save format and weakening an assertion or a time
     limit are out of scope;
   - "Look hard at": large seed sweeps, "two fresh runs end equal" tests repeated per scenario,
     resume-equals-uninterrupted tests repeated per feature, benchmarks and picture outputs that run in the gate, and
     the self-tests of the check scripts;
   - the daily-seed rule of `AGENTS.md`;
   - files on a no-edit list still get a verdict on the current test, recorded and carried out later.
3. `## How to read this packet`: paths are relative to the worktree, which is read only; which run the times come from
   and how it ran (unit tests 8 at a time, hosted tests one at a time); time causes not sampled; "origin" is the first
   commit on main that added a test of that name to a file of that name; "same symbols" lists tests whose text, with
   same-file helpers, names the most similar set of production symbols (a text match, not coverage); "planned use" is a
   name search of the open goal files on main, as path and line; quoted assertion lists are cut for cheap tests.
4. `Classes here:` and then, per class `## <Target>.<Class>  total Xs, N tests`: the file line, the history commits,
   the class doc comment, the production types it names (rarest first) with the other test classes that name them, and
   the helpers with their assertion and loop lines quoted.
5. Per test `### name  Xs`: origin, the code of expensive tests quoted, `helpers in file:`, `same symbols:`,
   `planned use`.
6. `## Answer format`.

The evidence carries no opinion of the person or pass that prepared it.

The script packet has one entry per self-test: the script it covers, its step time, its cases and what each asserts.

## Reviewer

A subagent of the architect reviewer role with `model: fable`, one per report, one to three batches each. Instruction:

> You are a reviewer deciding the value of each test. Read `<worktree>/.goal/fable/<batch>.md` whole (use
> offset/limit in two reads if one read is not enough), then read the listed tests and the code they exercise in
> `<worktree>` (read only; do not edit, build or run anything). Give exactly one verdict (keep, cheaper, duplicate,
> covered, outdated, low value) per test listed, following the rules and the answer format in the packet. Write only
> `<worktree>/.goal/fable/verdicts/<batch>.tsv`.

The reviewer role has no edit tools, so the answers came back as markdown tables in the report, not as TSV files. A
next round either asks for the table in the report or uses a role that can write the file.

## Answer format

One row per test, with the columns `test`, `verdict`, `covering_test`, `what_is_lost`, `change`, `reason`:

- `test` is `Target.Class/testName`.
- `covering_test` is required for `duplicate` and `covered`.
- `what_is_lost` is required for `cheaper` and `low value`.
- `change` is the concrete change for `cheaper`.
- Unused fields are `-`. `reason` is one sentence.
- Script self-tests: for scripts whose step is 5 s or more, one row per case (`<script>:<case name>`), else one row per
  script.

A verdict that turns out to be factually wrong goes back to Fable with the facts, and the new answer is recorded beside
the first (see `verdicts/h2-rejudgement.md`).

## After the answers

1. Put each report under `verdicts/`, with every test of the batch named (grouped rows name their classes; an appendix
   lists the tests).
2. For each `duplicate` or `covered` deletion, run the covering test under a deliberate break, never committed, and
   record the failing assertion line. Without that proof the test stays.
3. Carry out each verdict in its own revertible commit, or record it as deferred with the reason.
