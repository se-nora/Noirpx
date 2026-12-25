---
id: particle-layer-blend-dedupe
title: One shared overlay composite for the dynamic layers (particle source-over included)
status: inprogress
priority: 40
complexity: 4
track: noita
depends: [overlay-color-channel-order, metal-flash-pixel-parity]
blocked-by: []
areas: [rendering, renderer]
runner: claude
---

## Why

The step that puts the dynamic layers over the material base (projectiles
opaque, particles source-over, creatures opaque) exists three times:

- `RenderGraph.composite` with its private `blendParticleLayerOver`
  (`Sources/GamePresentation/RenderGraph.swift`);
- an inline copy of the whole layer loop in `MetalRenderer.draw`
  (`AppleHost/MetalRenderer.swift`);
- a second private `MetalRenderer.blendParticleLayerOver` that has no caller.

All three use the same integer formula today
(`(src * srcA + dst * (255 - srcA)) / 255`, opaque fast path at alpha 255,
skip at alpha 0). Copies of per-channel arithmetic drift apart; that class of
bug is what `overlay-color-channel-order` removed for the blast flash. The CPU
capture path and the app must show the same pixels by construction.

## Scope

- One public function in `GamePresentation` that composites layers 2..<5 of a
  `RenderGraph` layer list onto an RGBA buffer: opaque overwrite for
  projectiles and creatures, source-over for the particle layer. It lives next
  to `RenderGraph.composite`, which calls it.
- `MetalRenderer.draw` calls the same function in place of its inline loop.
- Delete the caller-less `MetalRenderer.blendParticleLayerOver` and the
  private `RenderGraph` copy if the shared function replaces it.
- The blend formula, layer order and layer indices stay as they are.

Non-goals: the blast-flash step (`blast-flash-ring-single-blend` owns it), the
material base and atlas (`renderer-atlas-effective-incremental`), lighting,
performance tuning of the loop.

## Acceptance

- `grep -rn "srcA + d" Sources AppleHost` (the source-over arithmetic) finds
  one implementation; `grep -rn "blendParticleLayerOver" Sources AppleHost`
  finds at most that one definition and its callers, none in `AppleHost`.
- A unit test in `Tests/GamePresentationTests` pins the shared function on a
  hand-built layer list: alpha 0 leaves the destination, alpha 255 overwrites,
  alpha 128 over a known colour gives the exact rounded bytes, and a creature
  pixel covers a particle pixel at the same position.
- Output is byte-identical: `swift test` passes with existing render tests
  unmodified, and the `metal-flash-pixel-parity` cases in
  `AppleHostTests/MetalRendererTests` pass unmodified.
- `scripts/checks.sh --full` passes; the macOS app builds and launches.
- Pure refactor: no showcase scenario.

## Result

Projectiles, particles and creatures are drawn over the world by one shared
function, `RenderGraph.compositeDynamicLayers`. Both the CPU capture path
(`RenderGraph.composite`) and the app (`MetalRenderer.draw`) call it. The inline
copy in `MetalRenderer.draw` and both private `blendParticleLayerOver` functions
are gone. The formula, layer order and layer indices are unchanged, so no visible
change is intended.

`DynamicLayerCompositeTests` (10 tests) pins the result to literal bytes:
particle alpha 0, 1, 128, 254 and 255, the layer order, and that projectiles and
creatures draw only at full alpha. The blend truncates rather than rounds (99,
not 100), as before; "exact rounded bytes" above means those truncated bytes.
The Metal/CPU parity tests cannot catch an arithmetic mistake in code both sides
share, so this literal test is what guards it.

Checks before merge: `scripts/checks.sh --quick` passed (4623 passed, 52
skipped), with existing tests unmodified. All 24 hosted `MetalRendererTests`
passed, including the translucent-particle and blast-flash parity cases. The
macOS Debug and Release builds succeeded with no new warnings. The Release app
ran headless, and the captures the PO opened show a normal world. The merge is
gated on `scripts/checks.sh --full`, which also passed on each of three gate runs
that could not deliver because `main` moved (latest: 4753 unit and 1051 hosted
tests, iOS simulator build and headless smoke included).

Unverified: a windowed `--muted` launch (denied by the permission mode), a
before/after capture comparison, a clearly identified creature in the captures
(visual check recorded UNVERIFIED), draw performance, and physical devices.

No showcase scenario: pure refactor.
