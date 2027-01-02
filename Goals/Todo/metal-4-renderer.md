---
id: metal-4-renderer
title: Move the renderer to the Metal 4 command API
status: todo
priority: 80
epic: graphics
depends: [raise-os-minimums-26]
blocked-by: ["iOS Simulator SDK supports the Metal 4 API (missing in 27.3)"]
areas: [app-host, renderer, rendering]
runner: claude
complexity: 6
---

## Why

The project owner accepts dropping older systems for Metal 4, and decided on 2026-12-28 to wait until the iOS Simulator
supports it. The iOS Simulator SDK 27.3 ships the `MTL4` headers, but Swift code using the API does not compile for it:
`MTLGPUFamily.metal4`, `makeMTL4CommandQueue`, `makeCommandAllocator`, `MTL4ArgumentTableDescriptor` and `makeCompiler`
are missing there. The same code compiles for iOS devices and macOS. Moving earlier would cost the Simulator build that
`scripts/checks.sh --full` runs on `main`.

Check each new Xcode with this command. While it prints an error, the goal stays blocked:

```bash
echo 'import Metal; func f(_ d: any MTLDevice) { _ = d.supportsFamily(.metal4); _ = d.makeMTL4CommandQueue() }' | xcrun -sdk iphonesimulator swiftc -target arm64-apple-ios26.0-simulator -typecheck -
```

When it compiles, also confirm that a Simulator device creates the queue at run time before clearing `blocked-by`.

Expect little speedup: a world frame is one compute pass and one three-vertex draw. This has not been measured.

## Scope

- Measure CPU encode time and GPU time per frame on the current renderer first, as the baseline.
- Move `AppleHost/MetalRenderer.swift`, `LightingFrameRing.swift` and the headless capture path to the Metal 4 queue,
  command allocators, argument tables and explicit barriers. Keep one renderer path: remove the old
  command API in the same change.
- Preserve snapshot ownership and the frame ring's rule that a buffer is reused only after the GPU has finished with it.
- State the device requirement in README.md and PLAN.md: A14 or M1 and newer. iPhone 11, iPhone SE (2nd generation) and
  Intel Macs are not supported even where the system runs on them. On such a device the app shows a clear message
  instead of a blank window.

Out of scope: changes to the picture, MetalFX, ray tracing and machine-learning passes.

## Acceptance

- Headless captures of the same frames are identical before and after, and scenario fingerprints are unchanged.
- `scripts/checks.sh <worktree> --full` and `scripts/checks.sh <worktree> --ios` (the iOS Simulator build; the merge
  checks do not build it) exit 0, with no new warning and no weakened, skipped or removed test.
- The macOS app, launched muted, and the iOS app in the Simulator each draw a lit cave with no renderer error and no
  Metal validation error.
- `## Result` gives CPU encode and GPU time before and after. Neither is worse beyond run-to-run noise.

No showcase scenario: nothing on screen changes.
