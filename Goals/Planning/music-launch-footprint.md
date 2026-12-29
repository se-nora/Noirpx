---
id: music-launch-footprint
title: Measure the launched macOS app's memory with and without the shipped music
status: planning
priority: 45
complexity: 4
track: noita
depends: []
blocked-by: [nora-decision-footprint-permission]
areas: [audio, host]
group: audio
runner: claude
---

## Why

The music's memory use has only been measured inside the Debug XCTest host
(audio engine about 22 MB after `music-bgm-integrate`, about 81 MB before it).
`music-launch-evidence` could not measure the launched app: the runner refused
`footprint <pid>`. The headless probe (`footprintBytes`) cannot answer this,
because headless runs never open a music file.

## Scope

Open question for the owner (`nora-decision-footprint-permission`): may
unattended passes run `footprint <pid>`, by adding `Bash(footprint *)` to the
runner's allowed commands? Refinement does not answer it.

- Allow it (recommended): it is a measuring tool and needs no app change.
- Do not allow it: rescope so a windowed launch reports the existing
  `MemoryFootprint` reading. That is an app change, and the old builds would
  need the same patch in scratch worktrees.
- Drop it: accept the test-host figure as sufficient.

With the command allowed:

- Measure three Release builds: current `main`, 0.264.0 (the first with this
  music) and 0.263.1 (`5095cd7ef`, the last build before it). The old pair is
  needed because a difference between current `main` and 0.263.1 spans about
  200 versions and cannot be attributed to music.
- No app code changes.
- The launch procedure and its limits are in `## Result` of
  `music-launch-evidence`: 0.263.1 has no `--muted` flag (use
  `-noirpx.audio.muted YES`) and cannot read the current run save format.

## Acceptance

- The commit and app version of each build are recorded, and 0.263.1 is
  confirmed to predate the `music-bgm-integrate` merge.
- Each build is launched muted with its own save directory. `footprint <pid>`
  output is recorded at title, loading, two biomes, sanctuary and death summary,
  with a capture, the window size and a fixed settle time.
- Each screen has at least two readings per build from separate launches, and
  the spread is reported.
- Saves are not shared between builds. A screen an old build cannot reach is
  reported unverified with the reason.
- `## Result` gives the per-screen difference of 0.264.0 against 0.263.1, and
  lists current `main` separately without attributing its difference to music.
- If 0.264.0 uses more memory than 0.263.1 on any screen by more than the
  measured spread, the Result says so and proposes a performance goal.
- Every launched PID is stopped and confirmed gone. If `footprint` is refused
  again, the goal is reported blocked.

## Result
