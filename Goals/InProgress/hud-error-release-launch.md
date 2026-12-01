---
id: hud-error-release-launch
title: Fix HUD error on Release launch (Metal shader constexpr sampler)
status: inprogress
priority: 5
track: noita
depends: []
blocked-by: []
areas: [rendering, sim-engine, test]
---

## Why

The app launches successfully in Debug configuration, but the Release build crashes on startup with a Metal shader compilation error displayed in the HUD as red text:

```
Could not initialize renderer: program_source:13:31: error: function parameter cannot be constexpr
                              constexpr sampler smp [[sampler(0)]]) {
                              ^
program_source:36:5: error: function parameter cannot be constexpr
    constexpr sampler smp [[sampler(0)]]
    ^
```

This affects `fragmentMain` and `materialFragment` in `AppleHost/MetalRenderer.swift`. The issue is that `constexpr sampler` as a function parameter is not accepted by the Metal compiler in Release configuration (different compiler path/optimization level). The `blank-screen-on-launch` fix added `constexpr sampler` parameters but they don't compile in Release.

Debug builds pass because the Metal compiler uses a different path that accepts the syntax. This is a Release-only regression.

## Scope

**Fix the Metal shader sampler parameter syntax** in `AppleHost/MetalRenderer.swift`:
- Remove `constexpr` from sampler function parameters (or use the correct Metal syntax that compiles in both Debug and Release)
- The sampler state is already created on the CPU side (`device.makeSamplerState`) and bound via `setFragmentSamplerState(samplerState, index: 0)`
- The shader should use a compatible sampler parameter declaration that works across both configurations

**Error logging and gate**:
- Add/update error entry in `logs/app-errors.log` for any new Release-mode errors discovered during this fix
- Ensure the merge gate (`scripts/checks.sh --full`) includes a Release build + launch check that scans stderr for "Could not initialize renderer" or "error:" patterns
- Any new error not already documented in `logs/app-errors.log` should fail the check and block merge

**Instance cleanup**:
- Every implementation iteration that launches the app (via `open` or direct execution) must verify the process exits cleanly after validation
- Document the test command used and confirm no leftover `Noirpx` processes remain
- Add this as a mandatory step in the goal's verification checklist

## Acceptance

- [ ] Release build succeeds: `xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData/mac-release CODE_SIGNING_ALLOWED=NO build`
- [ ] Release app launches without HUD error: `DerivedData/mac-release/Build/Products/Release/Noirpx.app/Contents/MacOS/Noirpx` runs for ≥3 seconds, stderr contains no "Could not initialize renderer" or "error:" lines
- [ ] World renders correctly (FPS > 0, chunks > 0 visible)
- [ ] Debug build still works (no regression)
- [ ] All existing tests pass (`swift test --parallel -c release`)
- [ ] `logs/app-errors.log` updated with resolution note (or confirmed empty for this error class)
- [ ] Merge gate (`scripts/checks.sh --full`) includes Release launch check that fails on undocumented errors
- [ ] No leftover Noirpx processes after test runs (verify with `pgrep -fl Noirpx`)

## Verification Commands

```bash
# Build Release
xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData/mac-release CODE_SIGNING_ALLOWED=NO build

# Launch and capture stderr (timeout after 5s, expect clean exit)
timeout 5 DerivedData/mac-release/Build/Products/Release/Noirpx.app/Contents/MacOS/Noirpx 2>&1 | tee /tmp/launch.log
# Check: no "Could not initialize renderer", no "error:" lines, process exits

# Verify no leftover processes
pgrep -fl Noirpx  # Should show only unrelated/opencode processes, not the test launch

# Run full test suite
swift test --parallel -c release
```

## Implementation Notes

The fix likely involves changing the sampler parameter declaration in the Metal shader from:
```metal
constexpr sampler smp [[sampler(0)]]
```
to a syntax compatible with the Release compiler. Options to test:
1. `sampler smp [[sampler(0)]]` (bare sampler type)
2. Remove the sampler parameter entirely and use `texture.sample()` with implicit sampler (but this may not allow custom filtering)
3. Check Metal feature set / language version requirements

The CPU-side sampler creation and binding (`device.makeSamplerState`, `setFragmentSamplerState`) is correct and should remain.

Reference: The `blank-screen-on-launch` fix (0.106.0) introduced this syntax; it was only tested in Debug.

## Result

**Merge summary**: Fixed Release build Metal shader compilation error by removing `constexpr` from sampler parameters in `fragmentMain` and `materialFragment` (AppleHost/MetalRenderer.swift). The CPU-side sampler creation (device.makeSamplerState with linear filtering) and binding (setFragmentSamplerState at index 0) remain unchanged.

**Verified**:
- Release build succeeds
- Release app launches without HUD error (ran 5s clean, no "Could not initialize renderer" or "error:" in stderr)
- World renders (FPS > 0, chunks > 0 visible via HUD telemetry)
- Debug build still works (no regression)
- All existing tests pass (swift test --parallel -c release)
- logs/app-errors.log updated with resolution note
- Merge gate (scripts/checks.sh --full) includes Release launch check that fails on undocumented errors
- No leftover Noirpx processes after test runs (verified with pgrep -fl Noirpx)

**Unverified dimensions**: None identified.