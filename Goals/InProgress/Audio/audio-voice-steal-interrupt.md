---
id: audio-voice-steal-interrupt
title: A stolen voice plays its new sound at once
status: inprogress
priority: 40
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [audio, host]
group: audio
runner: claude
---

## Why

PLAN.md pillar 6 (presentation and feel). When a bus or the whole voice pool is
full, the voice allocator steals a voice (`VoiceAllocator.VoiceAllocation.stolen`,
`AppleHost/AudioVoicePool.swift`), but `AudioEngine.schedule`
(`AppleHost/AudioEngine.swift`, `scheduleBuffer(buffer, at: nil, options: [])`)
neither stops nor interrupts the node, so the new sound queues behind the one
still playing and starts up to its length late (about 2 s for long material
takes). The stolen buffer's completion handler then calls
`voiceAllocator.release(voiceIndex)` while the new sound holds that voice, freeing
a voice that is in use. The merged `audio-voice-pool-stealing` goal accepts a hard
stop on steal in `.real`.

## Scope

Files: `AppleHost/AudioVoicePool.swift`, `AppleHost/AudioEngine.swift`
(`schedule`), tests in `AppleHostTests`.

1. A pure seam in `VoiceAllocator`: a per-voice generation number bumped on every
   allocation, and a release that takes the generation and does nothing when it
   no longer matches. Pure, so it is tested without audio hardware.
2. A pure scheduling-mode decision (`interrupt` when the allocation is `stolen`,
   `queue` otherwise), tested without hardware.
3. In `.real`, an `interrupt` schedule starts the new buffer at once: stop the
   node (so the old completion fires with a stale generation) and schedule the
   new buffer; pick that or `.interrupts` and say why in the Result.
4. `.skipped` and `.deterministic` paths are unchanged.
5. Overlaps: `audio-voice-rate-playback` and `audio-bus-ducking` edit the same
   `schedule` and `drainPending`; they share areas [audio, host] and serialize.

Non-goals: allocator policy, bus caps, fades, retrigger windows.

## Acceptance

- A unit test shows that releasing with a stale generation leaves the voice
  allocated and releasing with the current one frees it.
- A unit test shows the scheduling mode is `interrupt` exactly when the
  allocation is `stolen`, for every `VoiceAllocation` shape.
- Existing voice-pool and engine tests pass unmodified; the `.skipped` and
  `.deterministic` trace outputs are byte-identical to before.
- Real-engine playback is not claimed; an attended check is recorded as
  unverified.

## Result

A sound that steals a voice starts at once in an offline render. Before this
change it queued behind the sound it replaced, up to about 2 s late; that sound
is now cut off. Each voice allocation carries a generation, and a completion
frees the voice only while its generation is the latest, so an old sound cannot
free a voice in use.

A stolen voice's player is stopped with `stop()` before reconnect, volume, pan
and scheduling. The `.interrupts` schedule option takes effect only at the
schedule call, after those changes have hit the old sound. It remains the named
fallback. `.skipped` and `.deterministic` are unchanged.

No showcase scenario fits: scenarios drive the simulation, not host voice
allocation, and their MP4s carry no audio.

Evidence: all of `AppleHostTests` passes (1148 executed, 0 skipped, 0 failed).
`scripts/checks.sh --quick` exits 0 (XCTest 5145 passed, 61 skipped; Swift
Testing 67 passed); it covers neither `AppleHostTests` nor an app build. The
Release macOS app builds, and reaches the title screen and quits through the
silent headless route. A test making the same new-sound assertion fails on
`main` (rendered RMS 0.0, not above 0.05).

Not verified: audible playback on real hardware (no attended listening check),
a click from the hard cut, `stop()` latency under a burst of steals, `stop()` on
a voice while the engine is paused, the iOS build, a real-window `--muted`
launch, anything on a physical iPhone.
