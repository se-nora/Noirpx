---
id: showcase-merge-video
title: Send showcase scenario videos to Telegram on merge and add the loop's showcase rule
status: inprogress
priority: 5
track: feature
runner: claude
complexity: 4
depends: [sandbox-showcase-mode]
areas: [tooling]
---

## Why

Nora wants each visible change to come with a purpose-built demo. The demo only
reaches her if the merge notification sends it.

This work edits `~/.config/opencode`, which an unattended goal pass may not
write. Nora (or a process pass she authorises) has to do it or grant that
access.

## Scope

- `noirpx-notify/scripts/notify-merged-goal.sh` calls the repository's
  `scripts/showcase-videos.sh <worktree> <base-ref> <out-dir>` at the merge
  commit and sends each video with `telegram-bot/scripts/tg.sh send-video`,
  captioned with the goal id and scenario title. Cap of 3 videos per merge. A
  render failure sends a short text saying why. With no changed scenario the
  current before/after behaviour is unchanged.
- Update the `noirpx-notify` SKILL.md.
- Add the showcase-scenario rule to the `noirpx-loop-v2` pass protocol next to
  the visual check, including video paths in QA and PO evidence. The rule text
  and its exemptions are in the repository `AGENTS.md`.
- Send the videos of the first catalog scenarios once.

## Acceptance

- `--no-send` on a range that adds a scenario produces that scenario's video.
- On a range that adds none, output matches the current behaviour.
- An induced render failure produces the explanatory text.
- Both skill files describe the behaviour and the changes are committed in
  `~/.config/opencode`.
- At least one showcase video is delivered to Nora, confirmed by the send
  result.

## Result

Delivered in `~/.config/opencode` commit `2b95fa5`, attended with Nora. This
branch carries only this result.

- `notify-merged-goal.sh` renders every scenario a step added or changed with
  the merge commit's own `scripts/showcase-videos.sh` in the capture worktree
  and sends one video each (cap `NOIRPX_SHOWCASE_CAP`, default 3), captioned
  `<goal id> · showcase: <title> (<id>) · <sha>`. A failed render sends one
  text with the script's error line and the log path; the report continues.
- `noirpx-loop-v2` has stage 4c "Showcase scenario" next to the visual check,
  with the MP4 paths in the QA and PO evidence. The claude runner's manager
  notes, its allow list (`.build/release/CaptureComparison`), the tooling agent,
  and `roles.md` carry the same rule. `noirpx-notify` SKILL.md describes the
  step and names the loop-v2 caller paths.

Evidence:

- Scenario range `c4534350^1..c4534350`, `--no-send`: three videos,
  `lava-meets-water` (10 s), `firebolt-oil-pool` (4 s), and
  `creatures-lava-trench` (1.8 s), all valid MP4s.
- No-scenario range `91562fc9^1..91562fc9`, `--no-send`: stdout byte-identical
  to the previous script's.
- Induced failure: a scratch clone commit adding an uncatalogued scenario file
  sent "no showcase video — …UncataloguedProbe.swift declares no catalog
  scenario (add it to SandboxCatalog.all). Log: …".
- The three first catalog videos were sent to Nora with `tg.sh send-video`,
  exit 0 each (curl `-f`, so a Telegram error would fail).

Unverified: a live merge that the supervisor reports end to end with a new
scenario (the next visible goal's merge exercises it). The
`creatures-lava-trench` video is only 1.8 s long, which may be too short to
read; its time box belongs to the scenario, not to this goal.
