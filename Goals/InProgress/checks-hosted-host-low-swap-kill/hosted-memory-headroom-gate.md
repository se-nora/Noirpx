---
id: hosted-memory-headroom-gate
title: The hosted step waits, then refuses, when the machine is short of memory
status: inprogress
priority: 6
complexity: 4
track: tooling
depends: [hosted-host-memory-profile]
blocked-by: []
areas: [tests-infra]
runner: claude
group: checks-hosted-host-low-swap-kill
---

## Why

On a 16 GB machine with two heavy slots, a hosted run that starts while another
build has taken most of the memory is the setting for a low-swap jetsam. Today
nothing looks at free memory before the hosted step starts. A bounded wait and
then a clear refusal costs less than a killed host and a lost gate run.

## Scope

- New `scripts/memory-headroom-gate.py`: probes total memory (`sysctl hw.memsize`),
  free percentage (`kern.memorystatus_level`) and swap use (`vm.swapusage`);
  verify those names exist on this macOS first. Polls about every 10 s up to a
  fixed bound (start at 600 s), passes as soon as free memory is above the
  threshold, otherwise exits with a distinct code and
  `error: not enough free memory to start the hosted tests: free X MB, need Y MB`.
  A probe that fails or returns garbage is an explicit error (fail-closed), never
  a silent pass. `--probe CMD` swaps the probe for the self-test.
- Threshold: derived from the measured healthy peak in
  `hosted-host-memory-profile`'s `## Result` (the measured peak plus a stated
  margin), with the figure and its source in a comment. Read that `## Result`
  first (`Goals/Merged/`); if no measurement exists, say so in this goal's
  `## Result` and use the 6144 MB ceiling as the stand-in.
- `scripts/checks.sh`: one `run_step` before the hosted step in `--full`, and the
  gate's wait is real time (do not touch `NOIRPX_SLOT_WAIT_MARK`). Keep the
  bound short: the heavy slot is held meanwhile.
- `scripts/test-memory-headroom-gate.sh` (a `--quick` and `--full` step, added to
  `checks.sh`): fake probe low then high (passes after the wait), low throughout
  (refuses after the bound with the distinct code and message), failing probe and
  garbage output (explicit error).
- README: document the gate, its bound and its limit: free memory at start does
  not predict the middle of the run, so the gate lowers the odds of a kill and
  guarantees nothing.
- Runtime check by the delivery pass: one real run on this machine showing the
  probe values and the gate passing, quoted in `## Result`.
- Non-goals: a classifier rule for the new exit code in
  `classify-checks-failure.py` (skill repository; name the needed rule in
  `## Result` for the integrator), lowering the host's footprint.

## Acceptance

1. `sh scripts/test-memory-headroom-gate.sh` passes all four cases above.
2. `grep -n memory-headroom-gate scripts/checks.sh` shows it ahead of the hosted
   `test-without-building` step in `--full`, and its self-test in `--quick`.
3. A real probe run prints total, free and swap figures and exits 0 on this
   machine (quoted in `## Result`; if memory was too low to pass, the refusal
   message is the evidence).
4. `scripts/checks.sh <worktree> --quick` passes with the warning gate clean.

## Result

`checks.sh --full` now runs `scripts/memory-headroom-gate.py` between the hosted
build and the hosted tests. It waits up to 600 s, holding the heavy slot, for
3072 MB free (the 1934 MB highest sampled peak of one 1030-test run in
`0.424.1.hosted-host-memory-profile.md` plus 1138 MB). It exits 75 when memory
stays short and 70 when the probe fails. It lowers the odds of a low-swap kill
and guarantees nothing. `checks.sh --quick` passed (4589 tests, 52 skipped);
its warning gate covered the package build only.

Real probe run on this machine, exit 0:

    memory headroom: total 16384 MB, free 11141 MB (68%), swap used 0 MB of 0 MB, needed 3072 MB

This confirms the three `sysctl` names and the output format. A direct `sysctl`
call was denied to the pass, so the figures come from the gate itself.

Needed from the integrator: until `classify-checks-failure.py` (skill
repository) has a rule for the refusal, it is classed `unknown unknown final`
and `merge-goal.sh` does not rerun it. Add to `RULES` after `test-host-crash`,
with a fixture in `test-classify-checks-failure.sh`:

    ("low-memory", MACHINERY, RERUN,
     r"^error: not enough free memory to start the hosted tests: "),

Exit 70 needs no rule.

No showcase scenario: tooling only. QA skipped: tests-infra only, no app or
presentation paths, and review plus test cover every acceptance criterion.

Not verified when this was written: `checks.sh --full` with the gate in place
(the merge runs it); a real wait or refusal on a loaded machine (fake probes
only); that waiting prevents kills; how much the 1934 MB peak varies between
runs; what the kernel's free percentage counts; a non-zero swap figure from the
real probe; other macOS versions. No test covers a probe that cannot start or
the default durations (600, 10 and 30 s).
