---
id: acid-self-dissolve-bugfix
title: Fix acid self-dissolution — acid should not dissolve acid
status: inprogress
priority: 1
track: sim-engine
depends: []
blocked-by: []
areas: [sim-engine, sim-rules]
---

## Why

`AcidBehavior.resolve()` line 18 filters dissolve candidates with:
```swift
.filter { canVisit($0) && (material($0) == .solid || material($0) == .sand || material($0) == .acid) }
```

This includes `.acid` — meaning acid cells dissolve adjacent acid cells. This is incorrect: acid should not eat itself.

**Expected:** Acid dissolves solids (sand, gold, rock, etc.) but NOT acid, water, oil, or other liquids.

## Scope

**File to modify:**
- `Sources/SimulationCore/Materials/AcidBehavior.swift` — remove `.acid` from dissolve filter

**Fix:**
Change line 18 from:
```swift
.filter { canVisit($0) && (material($0) == .solid || material($0) == .sand || material($0) == .acid) }
```
to:
```swift
.filter { canVisit($0) && (material($0) == .solid || material($0) == .sand) }
```

Acid should only dissolve solid materials (sand, gold, stone, etc.), not itself or other liquids.

## Acceptance

- Acid pool does not shrink due to self-dissolution
- Acid still dissolves sand/solid when adjacent (test: acid + sand column → sand disappears)
- Acid does not dissolve water, oil, blood, slime, magicLiquid
- No regression: existing `MaterialReactionTests` pass (acid + solid reactions still work)

## Verification

Manual:
1. Spawn acid pool → run 100 ticks → pool size stable (no self-dissolution)
2. Spawn acid adjacent to sand → sand dissolves
3. Spawn acid adjacent to water/oil → no reaction

Automated:
- Add test: `testAcidDoesNotDissolveAcid` — two acid cells adjacent, after N ticks both remain
- Keep existing `MaterialReactionTests` passing (acid + solid reactions)