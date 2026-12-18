# NotchPrint

**Your 3D printer's progress, living in the MacBook notch.**
A tiny Dynamic-Island-style overlay that traces print progress around the camera notch, and when you hover it, opens the printer's **live camera instantly**, with no connecting spinner.

Built for the **Snapmaker U1** (Klipper + Moonraker). Written in Swift, no dependencies.

<p align="center">
  <img src="docs/images/story-2_45.png" width="46%" alt="Collapsed: ring around the notch filled to 45 percent">
  <img src="docs/images/expanded-printing.png" width="46%" alt="Expanded on hover: live camera, layer timeline, temperature sparklines">
</p>

> The images above are renders of the design with a real camera frame from the printer. They are produced by the same code that draws the app.

## What you get

| | |
|---|---|
| **Always-visible status, but discreet** | A hairline ring hugs the notch and fills as the print progresses. A small pill under it gives the percent and time left. Nothing covers the progress, and nothing covers your menu bar. |
| **Instant live camera** | Hover the notch and the camera is already there: the stream is kept warm in the background, so the first frame shows within one display refresh (about 30 ms at worst in testing). |
| **Information, not decoration** | The expanded island shows the camera plus a 90-bar layer timeline, nozzle and bed temperature sparklines with their targets, the file name, time left and elapsed. |
| **Every state, never only colour** | Printing, paused, complete, error, cancelled, idle and offline each have their own line style, glyph and word. |
| **Quiet** | No constant animation. Idle is still; while printing one soft light laps the ring every few seconds (Core Animation, almost no CPU). It honours *Reduce Motion*. About 2-3 % of one core when collapsed. |
| **Self-healing** | Reconnects automatically after Wi-Fi drops, sleep/wake, a printer reboot or a camera change. |
| **Works over full-screen apps** | The overlay sits above full-screen spaces and the menu bar reveal. |

<p align="center">
  <img src="docs/images/story-0_3.png" width="30%"> <img src="docs/images/story-1_20.png" width="30%"> <img src="docs/images/story-3_70.png" width="30%">
  <br>
  <img src="docs/images/story-4_92.png" width="30%"> <img src="docs/images/story-5_100.png" width="30%"> <img src="docs/images/collapsed-paused.png" width="30%">
  <br><sub>A print from 3 % to done, and a paused print (amber, hollow head).</sub>
</p>

## Macs and displays without a notch

The layout is chosen per display. If a notched screen is connected, the ring layout is used there. Otherwise (a MacBook Air without a notch, an external display, a closed-lid setup) the app shows a **status bar** instead: a small black bar hung from the top edge of the menu-bar screen, as tall as that screen's menu bar. It shows the state glyph and `42% · 13m` with a thin progress line along its bottom edge, and hover expands the same camera island below it. It re-checks whenever displays are plugged in or removed.

<p align="center">
  <img src="docs/images/nonotch-printing.png" width="30%"> <img src="docs/images/nonotch-paused.png" width="30%"> <img src="docs/images/nonotch-idle.png" width="30%">
</p>

Preview it on any Mac with `--no-notch`.

## Requirements

- macOS 13 or later. Designed for a notched MacBook; other displays get the status-bar layout described above.
- A Snapmaker U1, or any Klipper printer running Moonraker with the Snapmaker-style `camera-streamer` webcams, reachable on your network. (Tested only on a Snapmaker U1.)
- Xcode command-line tools (Swift 5.9+) to build it.

## Install

```sh
git clone <this repo>
cd NotchPrint
Tools/build_app.sh                    # builds dist/NotchPrint.app (+ zip and checksum)
open dist/NotchPrint.app
```

1. On first launch it asks for the **printer address** (an IP or hostname, e.g. `192.168.1.50` or `u1.local`). You can change it later from the menu bar icon.
2. macOS will ask for **Local Network** access. Allow it, otherwise the printer can't be reached.
3. The app is **ad-hoc signed, not notarized** (that needs an Apple Developer ID). If macOS blocks it, right-click the app and choose *Open*, or run `xattr -dr com.apple.quarantine NotchPrint.app`. To notarize your own build, set `SIGN_IDENTITY` and `NOTARY_PROFILE` for `Tools/build_app.sh`.

## Using it

- **Hover the notch** to expand. Move away to collapse.
- **Case / USB** (top right of the camera) switches cameras. The choice is remembered.
- **Menu bar icon**: printer address, camera, launch at login, quit.
- Preview flags (handy for judging the design without printing):
  `--demo-run 20` replays a whole print, `--demo-progress 0.4` freezes a progress, `--demo-phase paused|error|complete|idle|offline|cancelled` shows a state, `--host <ip>` overrides the address, `--no-notch` previews the layout for displays without a notch.

## How it works

```
 Snapmaker U1 (Moonraker + camera-streamer)
      │  GET /printer/objects/query   every 1 s while printing, 2 s idle
      │  GET /webcam/stream.mjpg      MJPEG, kept connected
      ▼
 NotchCore (library)           MJPEGClient · PrinterMonitor · parsing
      ▼
 NotchPrint (app)              IslandModel · hover controller · panel · CameraRenderer · SwiftUI views
```

- **Why the camera is instant.** The camera connection is never closed. While the notch is collapsed a slow (2 fps) stream stays open and the newest JPEG sits in memory; hover shows it at once while a full-rate stream connects in the background and takes over (and is dropped again a few seconds after you move away). Decoding only runs while the island is open.
- **State** comes from Moonraker's `print_stats` and `virtual_sdcard`; progress is computed from the G-code byte position using the file's metadata, like Mainsail does.
- **The notch geometry** comes from `NSScreen` (safe-area insets and the auxiliary areas) and is remembered, because macOS reports it differently in full-screen spaces.
- **Motion** is Core Animation only, so it costs the app almost no CPU.

More detail: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Testing

There is a stress harness with a mock printer that can misbehave on purpose (drops, stalls, garbage, truncated frames, bad JSON, outages).

```sh
swift run -c release StressTest --mock-script Tools/mock_printer.py                      # ~10 s smoke test
swift run -c release StressTest --mock-script Tools/mock_printer.py --real http://<ip>   # plus read-only checks on your printer
swift run -c release StressTest --mock-script Tools/mock_printer.py --full               # long suites
```

Against a real Snapmaker U1 the smoke test measured about 30 fps, a first frame in about 60 ms from a cold connect, no parse errors and no reconnects. Details and what the harness found: [docs/TESTING.md](docs/TESTING.md). The real-printer checks only send read-only `GET` requests.

## How the design was chosen

The look was decided in a design "battle": six designs, each from the philosophy of a famous designer (Dieter Rams, Jony Ive, Massimo Vignelli, Susan Kare, Saul Bass, Edward Tufte), rendered by the same harness on the real notch size, on dark, light and colourful wallpapers. The winner is the **Tufte** design, in which the notch's own outline is the axis of a progress chart. See [docs/DESIGN.md](docs/DESIGN.md) and [design-contest/](design-contest/) for all six entries.

## Known limitations

- Tested only on a Snapmaker U1 and a notched MacBook; other printers and Macs are untested.
- Not notarized (see Install).
- The layer timeline is scaled from print progress, not read from the printer's real layer count.
- The picture shown at the very first instant of a hover can be up to about half a second old, until the full-rate stream takes over.
- Hover and full-screen behaviour were verified on one machine and macOS version.

## Project layout

```
Sources/NotchCore     networking and parsing (no UI)
Sources/NotchPrint    the app
Sources/StressTest    stress and smoke harness
Tools/                build_app.sh, make_icon.swift, mock_printer.py
Resources/            Info.plist, app icon
design-contest/       the six design entries and the shared rendering harness
docs/                 architecture, design story, testing notes, images
```

## License

MIT, see [LICENSE](LICENSE).
