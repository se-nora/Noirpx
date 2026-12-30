---
id: burning-glow-from-presentation
title: Derive burning glow and shimmer from material presentation data
status: todo
priority: 55
complexity: 2
epic: graphics
depends: []
blocked-by: []
areas: [rendering]
group: terrain-tier-followups
runner: claude
---

## Why
PLAN.md pillar 1 (living material world). Which materials glow while burning is written out by hand in several places, so a new burnable material can burn without light.

## Scope
- A material glows while burning when its `MaterialPresentation` row has `burningEmissiveLight` or `burningPalette`. It shimmers when it has `burningPalette`. One derived property in `Sources/GamePresentation/MaterialPresentation.swift` states each.
- Replace the hard-coded material lists in `Sources/GamePresentation/RenderFrameBuilder.swift`, both places in `Sources/GamePresentation/LightingPass.swift`, and the burning shimmer test in `AppleHost/MetalRenderer.swift`.
- Rename `testOnlyPitchAndOilHaveABurningLook` in `Tests/GamePresentationTests/MaterialPresentationTests.swift` to name what it asserts: pitch and oil have a burning palette; pitch, oil, coal and wood glow.
- No colour, light value or behaviour changes. Coal and wood get no burning palette.
- No simulation change. Showcase: exempt (pure refactor).

## Acceptance
- [ ] A test walks every material and checks that glow and shimmer follow the presentation row, including a row with light and no palette (coal, wood).
- [ ] `grep` finds no list of burning materials in the three renderer files.
- [ ] Existing presentation and lighting tests pass with unchanged expected pixels.
- [ ] The renamed test passes and the old name is gone.

## Result

Written at delivery.
