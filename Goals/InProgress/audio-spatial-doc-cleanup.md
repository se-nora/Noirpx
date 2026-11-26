---
id: audio-spatial-doc-cleanup
title: Correct audio-spatial doc version label and hypotf claim
status: inprogress
priority: 3
track: noita
depends: [audio-spatial]
blocked-by: []
areas: [audio, docs]
group: audio
---

## Why

Review found two documentation issues in `docs/interfaces/host-and-input.md`:
1. Line 116 labels the increment "this increment, v0.91.0" but MARKETING_VERSION in the codebase was 0.92.3 pre-merge (project.pbxproj four configs). Per AGENTS.md, version is only bumped at integration (merge-goal.sh set minor to 0.93.0). The doc should not cite a stale version.
2. Line 123 claims "Bit-identical across macOS/iOS" for `hypotf` — cross-platform bit-identity is unverified (hypotf is not an IEEE-correctly-rounded function).

## Scope

- Drop the version label from the heading, or replace with a generic reference (e.g., "this increment").
- Soften the hypotf claim to "deterministic for identical inputs on a given platform" or add evidence/cross-platform test.

## Acceptance

- docs/interfaces/host-and-input.md no longer cites a stale MARKETING_VERSION.
- hypotf claim is accurate or evidence-linked.

## Non-Goals

- Add cross-platform CI or test infrastructure.
- Change SpatialAudio.swift implementation.

## Result

Merged via c83b154 (fix) and c77909c (merge). Changes:
- Removed stale version label "v0.91.0" from "Listener-relative spatial audio" heading (now reads "this increment").
- Softened hypotf determinism claim from "Bit-identical across macOS/iOS" to "Deterministic for identical inputs on a given platform; repeated calls produce identical results."
- Version bump to 0.93.0 applied by merge-goal.sh during c77909c.

No unverified dimensions — both documentation fixes are source-only and locally verifiable.

