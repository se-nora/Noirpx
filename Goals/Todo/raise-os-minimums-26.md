---
id: raise-os-minimums-26
title: Raise the minimum systems to macOS 26 and iOS 26
status: todo
priority: 38
track: platform
depends: []
blocked-by: []
areas: [app-host, renderer, rendering, tooling]
runner: claude
complexity: 4
---

## Why

The project owner has decided to drop macOS 15 and iOS 18. The Metal 4 API and shader language 4.0 need macOS 26 and
iOS 26, so this step comes before any Metal 4 work. It also lets the code use newer system API without availability
checks.

Two related weak points sit in the same code:

- `AppleHost/MetalRenderer.swift:190` and `:206` compile shader text with `options: nil`, so the system picks the shader
  language version. On macOS 27.3 it picks 4.0, the newest that macOS 26 has, but nothing keeps a later system or SDK
  from picking a newer one. A shader could then pass every check here and leave a player on the minimum system with no
  picture.
- The renderer compiles the lighting text twice. `MetalRenderer.shader` already contains all of
  `LightingShaderSource.metal`, and line 206 compiles it again. At a load average near 120, the first compile took 1.4 to
  1.7 s and the second 0.7 to 0.9 s; later launches took under 1 ms because the system caches the result. The cost falls
  on the first launch after the shader text changes.

## Scope

- `Package.swift`: `.macOS(.v26)`, `.iOS(.v26)`. `Noirpx.xcodeproj/project.pbxproj`: every `MACOSX_DEPLOYMENT_TARGET` is
  26.0 and every `IPHONEOS_DEPLOYMENT_TARGET` is 26.0.
- Fix each deprecation that the new minimums reveal by moving to the replacement API. Warnings are errors, so the builds
  list them. Add nothing to `Tests/WarningBaseline.txt`.
- One shared definition of the shader compile options in `Sources/GamePresentation/LightingShaderSource.swift` with
  `languageVersion = .version4_0`, used by `MetalRenderer` and by every test that compiles shader text. Set nothing else:
  math mode and optimization keep their defaults.
- `MetalRenderer` takes `lightingCompute` from the library it has already compiled and drops the second compile. A
  missing function or a failed compute pipeline still falls back to CPU lighting with the same message.
- README.md "Toolchain and targets" and PLAN.md "Toolchain": the new minimums, the shader language version, and the
  installed Xcode and Swift versions (27.3 and 6.4.4 on 2026-12-28; read them again). Dated measurement headings keep
  the versions they were measured with.

Out of scope: the Metal 4 command API (`MTL4CommandQueue` and related types), `.metal` files, changes to shader text, and
the Swift 5 language mode (`app-swift-6-language-mode`).

## Acceptance

- `git grep -nE 'DEPLOYMENT_TARGET = (15|18)|\.v15|\.v18' -- Package.swift Noirpx.xcodeproj` finds nothing, and the built
  macOS app's `LSMinimumSystemVersion` is 26.0.
- `git grep -n 'makeLibrary(source' -- AppleHost AppleHostTests Sources Tests` shows no call with `options: nil`, and
  `MetalRenderer.swift` has one such call.
- `scripts/checks.sh <worktree> --full` exits 0 with no new warning and no weakened, skipped or removed test.
- Scenario fingerprints are unchanged, and a headless capture of the same in-run frame is identical before and after.
- The macOS app, launched muted, draws a lit cave with no renderer error. The iOS app does so in an iOS 26 Simulator.
  This also settles whether the Simulator accepts shader language 4.0, which is not yet known; if it does not, report it
  and use the newest version it accepts there.

No showcase scenario: nothing on screen changes.
