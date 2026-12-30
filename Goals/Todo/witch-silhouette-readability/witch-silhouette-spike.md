---
id: witch-silhouette-spike
title: Choose how the witch stands out from a dark cave
status: todo
priority: 25
complexity: 5
epic: graphics
depends: [ragdoll-witch-cutover, ragdoll-wand-light, ragdoll-body-shadow, witch-noita-size]
blocked-by: []
areas: [rendering]
group: witch-silhouette-readability
runner: claude
---

## Why

The witch is hard to find in a dark cave, and how she should look is the project owner's call: the cutover goal ruled
out brightening her body without asking. Code reading (not measured) suggests colour is the limit, not light: the
player light and ambient already give her and the wall beside her about the same 0.75 of full colour, and her outline
(12,9,17), hat and robe mid tones sit close to cave wall colours (contrast about 1.1 to 1.2).

## Scope

- Compare the shipping witch with: A1, a light rim one sub-pixel wide in place of the dark outline; A2, the same two
  sub-pixels wide; B, cloth, hat, hair and leather one or two tones lighter; A plus B (say which rim width).
  Add a variant with its own light floor or a smoothing filter only if a rim visibly fails in shadow or below 4 output
  pixels per cell.
- Not compared, with the reason stated on the page: more light on her body (she already gets most of it), a halo
  (lights the wall too, or changes the player light), her size and the view width
  (`witch-noita-size` settles both first).
- Keep the shipping wand light, player light, ambient and hazard marks. No shipping value changes.
- Build each option from a throwaway patch or a temporary scenario kept out of the delivery; no look switch ships.
  Scenes are rendered with `CaptureComparison` (`--width`, `--height`, `--frames`) at the default view width and
  game ambient; a `scripts/noirpx-headless goto cave-run` and `streamed-run` capture confirms the shipping look in the app.

## Acceptance

- `docs/comparisons/witch-silhouette-spike/index.html` shows the shipping look and every option on the same seed, tick
  and camera.
- Scenes are a dark cave, a streamed run, a side-lit wall and one bright background (sand or lava, where a light rim
  could get lost), at ambient 0.15 and the default zoom.
- Synced video shows her walking both ways with each option.
- Each option states her measured edge and body contrast against the nearby background, with the method stated.
- A still below 4 output pixels per cell shows whether each rim breaks up.
- Labelled `overview*.png` files sit beside the page.
- `scripts/render-page.sh` (the loop skill's script) reports `PAGE OK`, and its `page.png` was looked at.
- No shipping pixel, golden or fingerprint changes.
- `## Result` names the page, states what was not verified, recommends an option, and ends with one plain-words
  question: which look should she have, including "keep as is", saying that the lighter colours make her body brighter.

## Result
