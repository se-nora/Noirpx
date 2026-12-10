---
id: loop-launch-muted
title: Start dev-loop game launches muted
status: todo
priority: 1
track: tooling
depends: []
blocked-by: []
areas: [app-host, tooling]
complexity: 3
---

## Why

Every game the dev loop opens for a check plays music and effects on the
project owner's speakers. Loop launches should be silent; sound is wanted only
when audio itself is under test.

## Scope

- A launch option that mutes the app for this process only: the `--muted`
  argument or `NOIRPX_MUTED=1`. `--sound` (or `NOIRPX_MUTED=0`) turns sound on
  for audio testing. An argument beats the environment; an unreadable
  environment value mutes and says so on stderr.
- The option never writes the player's saved mute setting. The in-game Mute
  button still toggles sound.
- The loop sets `NOIRPX_MUTED=1` for every pass and its documented launch
  commands pass `--muted` (skill repository, outside this game repository).

## Acceptance

- Launched with `--muted` or `NOIRPX_MUTED=1`, the app's audio router is muted
  and the saved `noirpx.audio.muted` value is unchanged.
- Launched with `--sound`, the app is unmuted even when the saved value or
  the environment says muted.
- Launched with neither, behavior is unchanged: the saved setting applies.
- README and AGENTS.md state that agents launch the app muted and use
  `--sound` only for audio testing.
- Showcase scenario: exempt (tooling).

## Result
