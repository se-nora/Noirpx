# Technical Spec: AudioEngine Dual-Layer Player Infrastructure

## Goal
`audio-assets-music-layers-engine-dual` — Replace single `ambientBed` player with two independent looping layers (base + layer1) per biome on `musicMixer`.

---

## 1. Contracts

### 1.1 Public API (Unchanged)
- `AudioEngine.play(_ event: AudioEvent)` — called from fixed simulation tick, any thread
- `AudioEngine.listenerPosition` — thread-safe accessor
- `AudioRouter.soundID(for:)` — pure mapping, unchanged
- `AudioRouter.effectiveVolume(for:)` — unchanged, returns `master * channel`
- `AudioRouter.sink` callback — `(SoundID, Float, Float)` per scheduled item (in `.skipped` mode)

### 1.2 Internal Contracts (New/Changed)
- **Buffer cache**: `musicBuffers: [String: [Int: AVAudioPCMBuffer]]` — biome → layer (0=base, 1=layer1) → buffer, protected by `cacheLock`
- **Player cache**: `ambientPlayers: [String: [Int: AVAudioPlayerNode]]` — biome → layer → player node, accessed ONLY on `audioQueue` (no locks)
- **Layer gains**: Base=1.0, Layer1=0.0 (initial; future crossfade goal will animate these)
- **Per-player volume**: `effectiveMusicVolume * layerGain`
- **Live volume propagation**: `updateAmbientPlayersVolume(_ musicVolume: Float)` updates all active layers on `audioQueue`

### 1.3 Manifest Fallbacks (Per Layer)
| Layer | Lookup Chain |
|-------|--------------|
| 0 (base) | `manifestDefaults["music<Biome>Base"]` → `manifest["music<Biome>Base"]` → `manifestDefaults["musicBase"]` → `manifest["musicBase"]` → `"music-surface-base"` |
| 1 (layer1) | `manifestDefaults["music<Biome>Layer1"]` → `manifest["music<Biome>Layer1"]` → `manifestDefaults["musicLayer1"]` → `manifest["musicLayer1"]` → `"music-surface-layer1"` |

Biome name conversion: PascalCase event biome (`"Mossy Surface"`) → kebab-case manifest key (`"mossy-surface"`).

---

## 2. Data Flow

### 2.1 `play(.ambientBed(biome, tick))` Path (Tick Thread)
1. `router.soundID(for:)` → `.ambientBed`
2. `router.effectiveVolume(for: .ambientBed)` → `master * musicVolume`
3. `buffer(for: event, soundID:)` → loads both layers into `musicBuffers[biome][0/1]` under `cacheLock`
4. Compute spatial params (none for ambientBed → pan=0, gain=1)
5. `effectiveVolume = baseVolume * gain`
6. Enqueue `PendingItem(soundID: .ambientBed, volume: effectiveVolume, pan: 0, buffer: nil)` — buffer is `nil` because dual-layer scheduling happens in `drainPending`
7. Dispatch `audioQueue.async(drainPending)`

### 2.2 `drainPending()` Path (AudioQueue)
1. Drain pending items under `pendingLock`
2. In `.skipped` mode: forward each item to `router.sink(soundID, volume, pan)` — **one call per `play()`**, dual-layer is internal
3. In `.real` mode:
   - `configureGraphIfNeeded()` / `startIfNeeded()`
   - For each `.ambientBed` item: `scheduleDualLayerAmbient(biome, effectiveMusicVolume)`
   - For other soundIDs: existing `schedule()` logic

### 2.3 `scheduleDualLayerAmbient(biome, effectiveMusicVolume)` (AudioQueue)
1. Get or create two player nodes from `ambientPlayers[biome][0/1]` (attach to `musicMixer` if new)
2. **Stop previous biome's players** (if biome changed): iterate `ambientPlayers`, stop players for other biomes, remove from cache
3. For each layer:
   - `player.volume = effectiveMusicVolume * layerGain` (base=1.0, layer1=0.0)
   - `player.pan = 0`
   - `player.scheduleBuffer(buffer, at: nil, options: .loops)`
   - `if !player.isPlaying { player.play() }`

---

## 3. File Impact

### 3.1 `AppleHost/AudioEngine.swift` (Primary)
**Remove:**
- `ambientBuffers: [String: AVAudioPCMBuffer]`

**Add:**
- `musicBuffers: [String: [Int: AVAudioPCMBuffer]] = [:]`
- `ambientPlayers: [String: [Int: AVAudioPlayerNode]] = [:]`
- `private var currentAmbientBiome: String?` — tracks active biome for stop-on-switch

**Modify:**
- `buffer(for:event:soundID:)` — ambientBed case loads both layers into `musicBuffers`
- `drainPending()` — route `.ambientBed` to new `scheduleDualLayerAmbient`
- `schedule()` — unchanged for non-ambientBed; ambientBed handled by new method
- Add `private func scheduleDualLayerAmbient(_ biome: String, _ effectiveMusicVolume: Float)`

### 3.2 `AppleHostTests/AudioEngineTests.swift` (Test Addition)
- Add `testDualLayerAmbientBed()` verifying:
  - Two sink calls (or player inspection) for one ambientBed play
  - Base layer volume = `effectiveMusicVolume`, layer1 volume = 0
  - Biome switch stops old, starts new

---

## 4. Risks & Mitigations

| Risk | Mitigation |
|------|------------|
| Player cache leak on biome switch | Stop and remove old biome's players in `scheduleDualLayerAmbient` |
| Race on `musicBuffers` init | `cacheLock` protects all buffer/player caches; load both layers atomically |
| `musicMixer.outputVolume` vs per-player volume | Use per-player `volume = effectiveMusicVolume * layerGain`; keep `musicMixer.outputVolume = 1.0` |
| Test mode (.skipped) expects single sink call | Sink receives one call per `play()`; dual-layer is internal implementation detail |
| Missing biome assets | Fallback chain to `musicBase`/`musicLayer1` defaults (surface) |

---

## 5. Verification

### 5.1 Unit Tests
```bash
cd /Users/nora/Noirpx-worktrees/audio-assets-music-layers-engine-dual && xcodebuild test -scheme Noirpx -destination 'platform=macOS' -only-testing:AppleHostTests/AudioEngineTests
```
All existing tests pass + new dual-layer tests (`.skipped` + `.real` mode).

### 5.2 Manual Verification
1. Build & launch macOS app
2. Verify music plays (base audible, layer1 silent at start)
3. Adjust music volume slider → both layers scale live (no re-play needed)
4. Trigger biome change (if gameplay allows) → no crash, new biome plays

### 5.3 Determinism
- Seeded simulation replay unchanged (audio is not in snapshot)
- Buffer loading order deterministic (manifest keys sorted)

---

## 6. Implementation Steps

1. **Add new cache fields** (`musicBuffers`, `ambientPlayers`, `currentAmbientBiome`)
2. **Update `buffer(for:event:soundID:)` ambientBed case** — load both layers with fallback chain
3. **Add `scheduleDualLayerAmbient` method** — player creation, biome switching, dual-layer scheduling
4. **Update `drainPending`** — route `.ambientBed` to new method
5. **Add test** `testDualLayerAmbientBed` in `AudioEngineTests.swift`
6. **Run tests** — verify all pass
7. **Manual verification** — build, launch, listen

---

## 7. Non-Goals (Explicit)
- Crossfade logic (separate goal)
- Per-layer ducking controls
- Adaptive music / dynamic layer gains
- Spatialization for music layers