# Design

## The brief

A status that is **always visible but discreet** when the notch is collapsed, a **live camera** when hovered, and progress that can be read **at a glance without any text covering it**. Calm (no constant animation), legible on dark, light and colourful wallpapers, never colour-only, and buildable with SwiftUI and Core Animation.

## The contest

Six agents each took the philosophy of a famous designer and produced a complete design, drawn with the same harness (`design-contest/Shared`) on the real notch size (179 x 32 pt), on three wallpapers, in eight states, with a real camera frame. The brief is in [`design-contest/BRIEF.md`](../design-contest/BRIEF.md); each entry has a `RATIONALE.md` (philosophy, history, one new idea, motion, weaknesses) and a `sheet.png`.

| Entry | Idea | Main weakness found |
|---|---|---|
| **Rams** | the notch outline as a dial scale, a small tab hangs below | extra bezel and tab footprint |
| **Ive** | a hairline of light, black wings extend the notch | wings cover about 72 pt of menu bar |
| **Vignelli** | signage panel, route line, per-state glyph shapes | wings collide with menu icons, thin rail |
| **Kare** | a pixel printer with a face, a Mac-style progress drawer | tiny sprite, retro against modern macOS |
| **Bass** | a bold cut-paper line around the notch, giant numerals | tabs cover about 90 pt of menu bar |
| **Tufte** | the notch outline as the axis of a chart, layer timeline and sparklines | very fine trace, a dense expanded view |

On the scorecard used while judging (glanceability, discretion, delight, craft, accessibility, buildability), the Rams entry came out ahead on the collapsed state and the Tufte entry on the expanded one. The project owner chose **Tufte** as the winner, and that is what the app implements.

## The winning design

- **Collapsed:** a black bezel with a white inlay hairline follows the notch outline (down the left side, under, up the right). It fills in a per-state colour with small gaps at 25, 50 and 75 %, and a head marks the exact position. Idle is dotted, offline dashed, paused has a hollow head, error is red, complete is a full line. One soft light laps the filled part while printing.
- **The pill:** the percent and time left sit in a small pill *below* the ring, so the progress line is never covered and menu-bar icons stay free. Idle shows just a dot.
- **Expanded:** state and percent on the left, time left on the right, the camera as the hero, a 90-bar layer timeline, nozzle and bed sparklines with a target line and the current value, and the file name.

## Ideas from the other entries that shaped it

Rams: keep the footprint tiny, status in a tab below. Ive: concentric radii and a calm light. Vignelli: a different shape for every state. Kare: warmth. Bass: bold numerals. A "layer barcode" that scrubs through archived frames (Tufte's own proposed future idea) is not built.

## Rendering the contest entries

```sh
cd design-contest/tufte
swift run -c release Tufte      # writes out/*.png and out/sheet.png
```
