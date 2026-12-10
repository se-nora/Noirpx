---
id: audio-voice-steal-interrupt
title: A stolen voice plays its new sound at once
status: planning
priority: 40
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [audio, host]
group: audio
runner: claude
---

## Why

PLAN.md pillar 6 (presentation and feel). When a bus or the whole voice pool is
full, the voice allocator steals a voice, but `AudioEngine.schedule`
(AppleHost/AudioEngine.swift, `scheduleBuffer(buffer, at: nil, options: [])`)
neither stops the node nor interrupts it, so the new sound queues behind the
one still playing and starts up to its length late (about 2 s for long material takes). The stolen buffer's
completion handler then also calls `voiceAllocator.release(voiceIndex)` while
the new sound holds that voice, freeing a voice that is in use. The merged
`audio-voice-pool-stealing` goal accepts a hard stop on steal in `.real`.

## Scope

- In `.real`, when `allocation.stolen`, the new buffer starts at once (stop the
  node or schedule with `.interrupts`; pick one and say why).
- A completion handler releases its voice only if that voice still plays the
  buffer it was scheduled for (a per-voice generation number checked on
  audioQueue), so a stolen voice is never released by its old buffer.
- Tests in AppleHostTests on the allocator and generation logic; `.skipped` and
  `.deterministic` paths unchanged.

Non-goals: allocator policy, bus caps, fades, retrigger windows.

## Acceptance

- A test shows that a completion of a stolen buffer leaves the voice allocated.
- A test or trace shows a stolen voice's new buffer is scheduled to start
  immediately, not after the old one.
- `scripts/checks.sh <worktree> --full` passes; the macOS app launches.

## Result
