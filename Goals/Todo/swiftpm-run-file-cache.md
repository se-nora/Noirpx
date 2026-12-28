---
id: swiftpm-run-file-cache
title: Share generated starting runs between SwiftPM test processes through files
status: todo
priority: 5
track: tooling
depends: [starting-run-cache]
blocked-by: []
areas: [sim-engine, tests-infra]
runner: claude
complexity: 7
---

## Why

The project owner intends the world cache for the non-hosted (SwiftPM) tests,
including writing worlds to files. `starting-run-cache` builds the in-memory
cache and only opts hosted tests in. SwiftPM tests run in many short processes
(`scripts/run-unit-tests.py`), so memory alone barely helps them: only files
let one process reuse another's work.

What is known, from the exploration behind `starting-run-cache` (estimates and
one loaded machine, not proof):
- SwiftPM saving: about 25 s with memory only, at most about 80 s of wall time
  with sharing across processes, of a step of about 17 minutes.
- The existing save format does not help: `CaveRun.restore` generates the
  terrain again, and loading cost 63% of the CPU of generating (1863 against
  2940 ms for a 1024x512 world).

## Scope

1. **Measure first.** Write and read a fresh run (or the generated `CaveWorld`
   it is built from) in a format that does not generate again. Compare CPU and
   wall time and file size with generating, after the generator hoist of
   `starting-run-cache`. If loading does not cost well under half of
   generating, stop: report the figures and ship no file cache.
2. **File layer behind `StartingRunCache`**, keyed by every field of its key,
   off unless a test run asks for it. The game never uses it.
3. **Stale files must be impossible:** the directory name includes a
   fingerprint of the built test executable, so any code change starts empty.
   Old directories are removed.
4. **Parallel processes:** write to a temporary file, then rename. Two first
   misses may both generate. An unreadable or short file is an error that names
   the file, not a silent regeneration.
5. **Opt SwiftPM tests in per test**, following the rule and the verdicts in
   `starting-run-cache` (Scope 4): a test that builds the same inputs twice to
   compare them skips the cache. Skipping reads and writes no file.

## Acceptance

- [ ] Load against generate figures in `## Result`, with machine load.
- [ ] A loaded run equals a fresh one: digest and save state over 300 ticks on
      varied configurations (hardcore: digest only), plus every field the
      format carries.
- [ ] Tests: skip reads and writes nothing; a different fingerprint misses; a
      corrupt file fails loudly; concurrent writers leave one complete file.
- [ ] SwiftPM step timed with the file cache off and on, same build, with the
      number of runs stated. No measurable saving means it is not adopted.
- [ ] All checks pass; no new warning; iOS and macOS builds succeed.

No showcase scenario: nothing visible or behavioural changes.

## Result

Written at delivery.
