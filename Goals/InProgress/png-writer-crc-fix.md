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

`PNGWriter` now writes a standard CRC-32 over chunk type plus data. It had fed
the finished CRC of the type back in as the seed, so IHDR, IDAT and the empty
IEND were all wrong. `PNGChunkCRCTests` checks every chunk against its own
table-free CRC and fails on the previous writer.

Changed capture bytes: only the three 4-byte CRC fields of each PNG (12 bytes
per file), so pixels and layout are unchanged. No committed byte or hash
expectation changed: a search of `Sources`, `Tests` and `scripts` for
`PNGWriter` and for PNG hashes found only same-run comparisons and decode
checks. Over the 29 `HUDRender --catalog` PNGs, Python `zlib.crc32` found 87 bad
chunk CRCs before and 0 after.

No showcase scenario: only file checksums change, with nothing visible or
behavioral to show.

Unverified: no strict third-party PNG decoder (for example `libpng`'s checker)
was run on the files; CRCs were checked with Python `zlib.crc32` and a bitwise
reference. No iOS app run.
