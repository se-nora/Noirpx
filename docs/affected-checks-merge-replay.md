# What the affected selection leaves out of the last 30 merges

`scripts/affected-checks.py` applied to each of the 30 newest first-parent merges
of `main` up to version 0.498.3, with `main` set to the first parent and the second
parent checked out. The copy of the script runs from outside the clone, and
each row is checked by hand against the diff.

The gate says `affected` for 15 of the 30 and `full` for the other 15. No row
leaves out a check that the change can reach.

Abbreviations: Pst, Prs, Hud, Inp, Sbx and Core are the `GamePersistence`,
`GamePresentation`, `HUDRender`, `InputAdapters`, `SandboxScenarios` and
`SimulationCore` test targets; churn is the snapshot churn guard, hosted the
`AppleHostTests` with the memory headroom gate, smoke the headless smoke test.
"Changed" counts files per area without goal files; `T/` is a test folder. The
"left out" column lists unit targets; long steps; self-tests. A `full` merge
runs `--merge`, which leaves none of them out.

| Merge | Goal | Changed | Left out | Gate | Hand check |
|---|---|---|---|---|---|
| b37ec01ce | music-stinger-host-flow-tests | AppleHostTests 1 | Pst Prs Hud Inp Sbx Core; churn smoke; self-tests except diagnose-goal-queue | affected | One hosted test file: hosted runs; no package test reads AppleHostTests/, the smoke run does not use it. |
| c4d00ffc0 | ios-build-in-main-check | AGENTS.md 1, PLAN.md 1, README.md 1, docs 2, scripts 2 | - | full (scripts/checks.sh) | Nothing left out. |
| 43936fe44 | docs-jump-buffer-consistency | T/SandboxScenariosTests 1, docs 2 | Pst Prs Hud Inp Core; churn hosted smoke; self-tests except diagnose-goal-queue | affected | Deletes one scenario test file (its target runs) and edits two interface docs no test reads. |
| e3d53191f | ragdoll-world-response | SandboxScenarios 2, SimulationCore 5, T/SandboxScenariosTests 2, T/ScenarioFingerprints 1, T/SimulationCoreTests 5, docs 6 | - | full (all reached) | Nothing left out. |
| eb64384f4 | pause-on-focus-loss | AppleHost 8, AppleHostTests 3, PLAN.md 1, docs 1, project | - | full (Noirpx.xcodeproj/project.pbxproj) | Nothing left out. |
| 34d8e36e6 | checks-lanes-group-signal-survivor | docs 1, scripts 3 | - | full (scripts/checks.sh) | Nothing left out. |
| c7650ad99 | capture-comparison-option-errors | README.md 1, CaptureComparison 1, T/SandboxScenariosTests 1 | Pst Prs Hud Core; churn hosted smoke; self-tests except showcase-videos, diagnose-goal-queue | affected | CaptureComparison and its test: Sandbox runs (depends on it), Input runs (reads Sources/), showcase-videos self-test runs. |
| f19fb2a89 | refine-202701011648 | AGENTS.md 1 | Pst Prs Hud Inp Sbx Core; churn hosted smoke; self-tests except diagnose-goal-queue | affected | AGENTS.md only: no test reads it; edit-convention still runs. |
| 3dcd095aa | streamed-load-spawn-clearance | AppleHostTests 2, PLAN.md 1, README.md 1, GamePersistence 1, GamePresentation 1, SimulationCore 8, T/GamePresentationTests 1, T/SimulationCoreTests 14, docs 3 | - | full (all reached) | Nothing left out. |
| 87ef6dec4 | test-suite-fable-verdicts | AppleHostTests 3, README.md 1, HUDRender 1, SandboxScenarios 1, T/SandboxScenariosTests 1, T/SimulationCoreTests 7, docs 8 | Pst Prs; churn; self-tests except showcase-videos, diagnose-goal-queue | affected | Hosted tests, HUDRender, a scenario, core tests: those run. Prs and Pst reach none of them. |
| 1fc4b1959 | cave-exit-reachability | SimulationCore 1, T/SimulationCoreTests 4 | - | full (all reached) | Nothing left out. |
| 9e83bb6f1 | beacon-run-removal | AppleHost 1, AppleHostTests 1, INTERFACES.md 1, PLAN.md 1, README.md 1, CaptureComparison 1, GamePresentation 2, HUDRender 1, SimulationCore 10, Tests 1, T/GamePersistenceTests 1, T/GamePresentationTests 5, T/SandboxScenariosTests 2, T/SimulationCoreTests 25, docs 10 | - | full (all reached) | Nothing left out. |
| bc82687cb | creature-chase-cave-measurement | T/SimulationCoreTests 1 | Pst Prs Hud Inp Sbx; churn hosted smoke; self-tests except diagnose-goal-queue | affected | One new core test file: only its target. |
| 5271cef03 | witch-noita-size | docs 3 | Pst Prs Hud Inp Sbx Core; churn hosted smoke; self-tests except diagnose-goal-queue | affected | Three interface docs no test reads. |
| 22cbe27d4 | larger-witch-body | AppleHost 1, AppleHostTests 7, PLAN.md 1, Package.swift 1, GamePresentation 5, SandboxScenarios 47, SimulationCore 35, Tests 1, T/GamePresentationTests 12, T/SandboxScenariosTests 21, T/ScenarioFingerprints 49, T/SimulationCoreTests 101, docs 12, scripts 1 | - | full (Package.swift) | Nothing left out. |
| 8e8db5dae | daily-world-january-1-and-2-failures | T/GamePresentationTests 1, T/SimulationCoreTests 7 | Pst Hud Inp Sbx; churn hosted smoke; self-tests except diagnose-goal-queue | affected | One presentation test and core tests: both targets run. |
| e91159985 | store-round-trip-walkable-band | T/SimulationCoreTests 4 | Pst Prs Hud Inp Sbx; churn hosted smoke; self-tests except diagnose-goal-queue | affected | Core tests only. |
| 488a611cd | refine-202612312059 | goal files, version | Pst Prs Hud Inp Sbx Core; churn hosted smoke; self-tests except diagnose-goal-queue | affected | Goal files and version only. |
| 460d5884b | refine-202612312048 | goal files, version | Pst Prs Hud Inp Sbx Core; churn hosted smoke; self-tests except diagnose-goal-queue | affected | Goal files and version only. |
| 192e64fe0 | daily-world-january-3-failures | AppleHostTests 8, PLAN.md 1, README.md 1, SandboxScenarios 2, SimulationCore 5, WorldTestSupport 1, T/SandboxScenariosTests 1, T/ScenarioFingerprints 1, T/SimulationCoreTests 12, docs 4, scripts 1, project | - | full (Noirpx.xcodeproj/project.pbxproj) | Nothing left out. |
| da0d28e28 | run-unit-tests-signal-no-reader-flake | scripts 1 | Pst Prs Hud Inp Sbx Core; churn hosted smoke; no self-test | affected | test-run-unit-tests.sh is run by its self-test alone: all self-tests run. |
| 47c36892b | merge-gate-without-tsan-replay | PLAN.md 1, README.md 1, docs 2, scripts 5 | - | full (scripts/checks.sh) | Nothing left out. |
| 11274f6f3 | material-thermal-model | PLAN.md 1, README.md 1, GamePersistence 1, SandboxScenarios 11, SimBenchmark 7, SimulationCore 58, T/GamePresentationTests 5, T/SandboxScenariosTests 7, T/ScenarioFingerprints 65, T/SimulationCoreTests 93, docs 8, scripts 2 | - | full (scripts/regenerate-golden-digests.sh) | Nothing left out. |
| 6b89b359c | refine-202612311600 | goal files, version | Pst Prs Hud Inp Sbx Core; churn hosted smoke; self-tests except diagnose-goal-queue | affected | Goal files and version only. |
| e9c57626c | run-unit-tests-busy-scratch-path | scripts 2 | - | full (scripts/run-unit-tests.py) | Nothing left out. |
| fc165761e | ios-check-debug-tests | T/SimulationCoreTests 3, scripts 1 | - | full (scripts/checks.sh) | Nothing left out. |
| 556752cfa | refine-202612311253 | PLAN.md 1, docs 1 | Pst Prs Hud Inp Sbx; churn hosted smoke; all self-tests | affected | creatures.md is read by CreatureDocumentationTests: SimulationCoreTests runs. |
| a83ceca7c | creature-figures | AppleHost 3, AppleHostTests 7, PLAN.md 1, CaptureComparison 2, GamePresentation 18, SandboxScenarios 2, SimBenchmark 3, SimulationCore 9, Tests 1, T/GamePresentationTests 27, T/SandboxScenariosTests 4, T/ScenarioFingerprints 1, T/SimulationCoreTests 5, docs 4, project | - | full (Noirpx.xcodeproj/project.pbxproj) | Nothing left out. |
| 3793cddff | cave-room-for-larger-witch | AppleHostTests 2, PLAN.md 1, SandboxScenarios 5, SimulationCore 13, WorldTestSupport 1, T/GamePresentationTests 3, T/HUDRenderTests 1, T/SandboxScenariosTests 4, T/ScenarioFingerprints 6, T/SimulationCoreTests 34, docs 5, scripts 2 | - | full (scripts/regenerate-golden-digests.sh) | Nothing left out. |
| bd4bbdebd | refine-202612311044 | goal files, version | Pst Prs Hud Inp Sbx Core; churn hosted smoke; self-tests except diagnose-goal-queue | affected | Goal files and version only. |
