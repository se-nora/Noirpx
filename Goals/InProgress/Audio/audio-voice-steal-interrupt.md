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
