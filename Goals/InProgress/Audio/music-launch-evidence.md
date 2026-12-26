---
id: music-launch-evidence
title: Observe the music in the launched macOS app
status: inprogress
priority: 35
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [audio, host]
group: audio
runner: claude
---

## Why

PLAN.md pillar 6. The shipped music (`music-bgm-integrate`, 0.264.0) and its
memory use have been verified only by unit tests and the `musicChangeLog`
test hook. The headless host constructs `AudioEngine(..., engineStartMode: .disabled)`
(`AppleHost/Headless/HeadlessHost.swift:72`), so headless runs never open a
music file, and `Logger.audio` prints only in Debug builds
(`AppleHost/AudioEngine.swift`), so the `[AudioEngine] music -> <key>` line
exists only there. A launched app builds its engine with `.real`
(`AppleHost/HostView.swift:43`) and `--muted` only sets the router's mute, so a
muted launch still opens and logs the music. Launching is permitted to every
pass: `AGENTS.md` ("Implementation and verification") requires building and
launching the macOS app muted after each iteration, and
`skills/noirpx-loop-v2/references/project-contract.md` ("Launch and quit the
macOS app", "See and drive the launched app") gives the commands the unattended
runners allow. The denial the `music-bgm-integrate` Result reports was that
pass's runner permission, not a project rule.

## Scope

- Launch the macOS app muted (`--muted`, the binary directly, PID recorded, as in
  `skills/noirpx-loop-v2/references/project-contract.md`) and drive it with
  `screenctl` to the title screen, a run in two biomes, the sanctuary and the
  death summary.
- Record the `[AudioEngine] music -> <key>` line for each (Debug build), and the
  `footprint <pid>` of the process at each step on a Release build, against a
  build from before 0.264.0, with the method.
- Stop only the launched PID at the end.

Non-goals: audible quality (loop seams, crossfades, combat over explore_a), which
is a manual check for Nora and is not claimed by a pass; any change to app code.

## Acceptance

- Each scope item is recorded with its command and output, or reported unverified
  with the reason; a launch or `screenctl` call the runner refuses is recorded
  with the refused command and its message, and the goal is then reported
  blocked, not done.
- The recorded music keys match `MusicDirector`'s rules for each screen
  (title: `title/*`, loading: `loading/descent_hum`, biome: `biome/<slug>/explore_*`,
  sanctuary: `sanctuary/hearth`, death: `run_summary/*`).

## Result
