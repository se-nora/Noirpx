---
id: capture-comparison-ref-mode
title: Fix or retire CaptureComparison's --ref render mode
status: planning
priority: 60
track: infra
depends: [showcase-legacy-scenario-merge]
blocked-by: []
areas: [tooling]
runner: claude
complexity: 4
---

## Why

`CaptureComparison --ref <ref>` looks like it renders that ref, but it renders
the running binary's code: the `git checkout` only changes the version label
drawn on the HUD, and it runs in the current directory unless `--worktree` is
given. Found by reading `Sources/CaptureComparison/main.swift`, not observed.

## Scope

- Decide: make the mode render the ref, or remove it in favor of catalog
  scenarios (`--scenario`, `scripts/showcase-videos.sh`).
- If it stays: `runProcess` waits for ffmpeg to exit before reading its output
  pipe and ffmpeg is not run quietly, so a long encode can deadlock; and the
  Beacon auto-play jumps on fixed ticks, so it should fall into the first gap.

## Acceptance

- To be written by the refinement pass after the decision.
