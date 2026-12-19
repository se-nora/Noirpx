---
id: showcase-frame-export
title: CaptureComparison writes chosen showcase frames as PNG files
status: inprogress
priority: 40
complexity: 3
track: tooling
depends: []
blocked-by: []
areas: [tooling, capture-tools]
runner: claude
---

## Why

A loop agent cannot look at a rendered showcase MP4: `ffmpeg` frame extraction
is denied to implementers and testers, so what a scenario video shows cannot be
checked by eye, and QA on visual goals (PLAN.md pillar 6, readable atmospheric
presentation) has no picture to open. PNG files of chosen frames, written beside
the MP4 from the same render, make the video's content readable with the
`Read` tool. `CaptureComparison --scenario` accepts no frame option today
(`Sources/CaptureComparison/ScenarioCommand.swift`, `ScenarioCommandError.unknownArgument`).

## Scope

- `ScenarioCommand.parse` accepts `--frames <list>` with `--scenario`, where
  `<list>` is comma-separated zero-based video frame indices and inclusive
  ranges (`0,15,30-32`). The option is valid only in the render mode; with
  `--list-scenarios`, `--record-fingerprints` or `--ref` it is a parse error,
  as the other render-only options are. Repeating it, an empty list, a
  non-numeric entry, a descending range and a duplicate index are parse
  errors. The `unknownArgument` message lists the new option.
- `ScenarioCommand.execute` wraps the sink given to `ScenarioRender.render`
  (`Sources/CaptureComparison/ScenarioRender.swift`): when the running frame
  index is in the list, the same pixels the FFmpeg stream receives (after
  upscaling and caption) go to `PNGWriter.write(_:width:height:to:)`
  (`Sources/GamePresentation/PNGWriter.swift`) as
  `<out-stem>.frame-<index>.png` in `--out`'s directory. The index is
  zero-padded to the width of the largest frame count so the files sort.
- An index beyond the last frame of the scenario is an explicit error after the
  render, naming the index and the frame count; the PNG
  files written for the valid indices are deleted, and the MP4 is still
  produced (the render already ran).
- One documented command in the AGENTS.md "Showcase scenarios" section and in
  the tool's usage text (`scripts/showcase-videos.sh` unchanged).
- Non-goals: changing what the pipeline renders or the MP4 bytes; `--ref`
  mode; other output formats; a frame-count flag.
- `capture-comparison-ref-mode` also edits `ScenarioCommand.swift`; the shared
  `capture-tools` area serializes the two goals.

## Acceptance

- Parse tests in `Tests/SandboxScenariosTests/ScenarioCaptureTests.swift`:
  `0,15,30-32` parses to the five indices; each of the error shapes above
  fails with its own `ScenarioCommandError`; `--frames` with `--list-scenarios`
  fails.
- Render test: a short scenario (for example `explosion-flash`, 21 ticks) at a
  small `--width` and `--height` with `--frames 0,3,5` writes exactly three PNG
  files whose decoded size equals the video's width and height, and a frame
  index past the end fails explicitly and leaves no PNG behind.
- Without `--frames` the command's MP4 bytes and its file set are identical to
  before (a test renders once without the option and once with it into
  separate directories and compares the MP4 bytes).
- Evidence for QA, run by the implementer:
  `.build/release/CaptureComparison --scenario explosion-flash --out .goal/showcase/explosion-flash.mp4 --frames 0,10,20`
  produces the MP4 and three PNGs that open in `Read`; the paths are named in
  the result.
- `scripts/checks.sh --full` passes.

## Result

`CaptureComparison --scenario <id> --out <dir>/<stem>.mp4 --frames 0,15,30-32`
now writes the chosen zero-based video frames as `<stem>.frame-<NN>.png` beside
the MP4 (index zero-padded to the digit width of the frame count). Each PNG is
the pixel array the FFmpeg stream received (after upscale and caption), written
with `PNGWriter` right after the stream write. Parse errors (repeated option,
empty list, non-numeric entry, descending range, duplicate index) have their own
`ScenarioCommandError` cases, `unknownArgument` lists `--frames`, and the option
is rejected with `--list-scenarios`, `--record-fingerprints` and `--ref`. An
index past the last frame is an error after the render naming the smallest such
index; the PNGs written by the run are unlinked and the MP4 stays. The command
is documented in AGENTS.md "Showcase scenarios", README, PLAN.md and the usage
text; `scripts/showcase-videos.sh` is unchanged. New code:
`Sources/CaptureComparison/FrameExport.swift`.

Evidence: `ScenarioCaptureTests` 34 passed (parse, render beside the MP4 with
pixel equality to the stream bytes, out-of-range, ffmpeg failure, PNG write
failure, MP4 invariance, frame count); `scripts/checks.sh --quick` passed with 0
warnings; delivery runs `--checks full`. Release run on explosion-flash with
`--frames 0,5,10` wrote
`/Users/nora/Noirpx-worktrees/showcase-frame-export/.goal/showcase/explosion-flash.mp4`
and `explosion-flash.frame-00.png`, `-05.png`, `-10.png` in the same directory
(800x450; caption band, blast absent at 0, red dome at 5, embers at 10); the MP4
was `cmp`-identical to a run without `--frames`; `--frames 0,11` exited 1 after
the summary line and left only the MP4.

Goal text correction: the acceptance evidence used `--frames 0,10,20`, but
explosion-flash is 21 ticks = 11 frames (indices 0-10), so `0,5,10` was used.

No showcase scenario: tooling goal, exempt. QA ran (PASS); no visual check
record needed (`goalq visual-required`: not required).

Unverified: PNG pixels compared with frames decoded from the real MP4 (the tests
compare against the bytes sent to a stub encoder); the real-ffmpeg `cmp` comes
from the implementer's run. Known tradeoffs, documented in `FrameExport.swift`:
a SIGINT leaves the final-named PNGs of frames already rendered, and a failed
run deletes a same-name PNG it had overwritten.
