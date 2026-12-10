---
id: png-writer-crc-fix
title: Write correct PNG chunk checksums
status: inprogress
priority: 40
complexity: 2
track: infra
depends: []
blocked-by: []
areas: [game-presentation]
group: ""
---

## Why

`Sources/GamePresentation/PNGWriter.swift` passes the finished CRC of the chunk
type back in as the seed for the chunk data, so every chunk with data carries a
wrong CRC and strict decoders reject the captures.

## Scope

Fix the chunk CRC computation. Pixel data and chunk layout stay the same.

## Acceptance

- A test computes each chunk's CRC independently of `PNGWriter` and it matches
  the stored value.
- Existing capture byte expectations that change are listed with the reason.

## Result
