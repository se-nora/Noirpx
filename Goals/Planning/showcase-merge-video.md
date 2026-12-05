---
id: showcase-merge-video
title: Send showcase scenario videos to Telegram on merge and add the loop's showcase rule
status: planning
priority: 5
track: feature
runner: claude
complexity: 4
depends: [sandbox-showcase-mode]
blocked-by: [config-repo-write-access]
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
