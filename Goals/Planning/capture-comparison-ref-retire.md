---
id: capture-comparison-ref-retire
title: Record the merge report's comparison video on the streamed run
status: planning
priority: 25
complexity: 5
epic: tooling
depends: [capture-comparison-ref-mode, continuous-world-default-run]
blocked-by: []
areas: [capture-tools]
runner: claude
refinement-costs: 3.20
refinement-costs-manager: 3.20
---

## Why

The before/after comparison video in the loop's merge report is how the project
owner sees what a merge changed in the game, and it stays. It records a scripted
Cave Run (`CaveCapture`, the `--ref` path of `CaptureComparison`). Once
`continuous-world-default-run` makes New Run start the streamed run, the video
records the streamed run instead, so that it shows the game as it is played.

If that goal's answer is that New Run stays a Cave Run, there is no switch: drop
this goal.

## Scope

- `Sources/CaptureComparison`: the comparison video records a scripted
  playthrough of the streamed run in place of the Cave Run script: walking,
  jumping, levitating, changing materials and casting, as far as the streamed
  run supports them, and heading down. Same seed and script on both halves. The
  HUD and version label stay, and the picture is drawn the way the other captures
  draw it at that time.
- The Cave Run script of the comparison video is removed. Cave Run scenario
  videos are not part of it.
- The merge report (`noirpx-notify`: its script and `SKILL.md`, and the stub in
  `noirpx-loop-v2/scripts/test-telegram-status.sh`; these live outside this
  repository) records the streamed run. Where the previous commit cannot record
  it, the report sends the new version only and says so.
- If the owner has Cave Run removed altogether, the video moves before that
  removal, so the report never goes without it.

Non-goals: removing `CaptureComparison` or the before/after video, changing
scenario videos or their fingerprints, and the switch of New Run itself.

## Acceptance

- [ ] The merge report's video step, run between two commits that both record
      the streamed run and differ in what it shows, produces one side-by-side
      video with the streamed run on both halves, the HUD on, and each half's
      version label. It is checked without sending a message.
- [ ] Opened frames show the witch moving, going down and casting in the streamed
      run's world.
- [ ] Two recordings made by the same build are identical, so a merge that does
      not change the picture still sends no comparison.
- [ ] With a previous commit that cannot record the streamed run, the video step
      produces the new version alone, with a caption saying so.
- [ ] No Cave Run script is left for the comparison video
      (`grep -rn CaveCapture Sources` returns nothing).
- [ ] No new showcase scenario: this changes capture tooling only.
