# Architecture

## Modules

- **NotchCore** (library, no UI)
  - `MJPEGClient`: keeps the camera stream connected. A permanent low-rate "warm" connection (`?fps=2`) holds the newest JPEG; an on-demand full-rate "boost" connection takes over while the island is open and is dropped a few seconds after it closes (`setBoost`, `boostGrace`). A watchdog reconnects on stalls, with exponential backoff (0.2 s up to 5 s), and an `NWPathMonitor` plus wake notifications force immediate reconnects.
  - `MJPEGParser`: incremental multipart/x-mixed-replace parser, used as a fallback and fuzz-tested. In normal operation `URLSession` already splits multipart streams into one response per part, and the client accumulates each part by its `Content-Length`.
  - `PrinterMonitor`: polls Moonraker (`/printer/objects/query`, `/server/webcams/list`, `/server/files/metadata`), tolerates timeouts, HTTP errors and bad JSON, and reports the printer as offline after two consecutive failures.
  - `Models`: `PrinterState`, `JobPhase`, `Webcam`, address normalisation.
- **NotchPrint** (the app)
  - `Geometry`: finds the notch (safe-area insets plus auxiliary areas), remembers its size, computes the hover zones.
  - `Panel`: one borderless transparent non-activating `NSPanel` above the menu bar, on all spaces and over full-screen apps. Event-driven hover (global and local mouse-moved monitors plus a 4 Hz safety timer) with a 50 ms intent delay and a 250 ms collapse grace. The panel ignores mouse events while collapsed.
  - `CameraRenderer`: decodes only while the island is open (ImageIO thumbnail decode, coalesced, never a backlog) into a `CALayer`. Frames never go through SwiftUI state, so there are no 30 fps invalidations.
  - `IslandModel`: observable state, the completion banner logic, rolling nozzle and bed history for the sparklines.
  - `Views`: the collapsed ring, the pill and the expanded island.

## Decisions worth knowing

- **Polling instead of WebSocket.** One request per second while printing is cheap, simple to make robust, and easy to mock.
- **Camera cost.** Holding a 30 fps 1080p stream open cost about 6-7 % of a core even when nothing is visible. The warm 2 fps stream plus an on-demand boost brings idle to roughly 2-3 %, at the price of a first frame that may be up to about half a second old.
- **Window level.** `NSPanel.isFloatingPanel = true` resets the level to 3. The level must be set after it, otherwise the overlay sits under full-screen apps.
- **Notch geometry cache.** In full-screen spaces macOS can report zero safe-area insets; falling back to a generic pill made the island change shape, so the real notch size is saved and reused.
- **Energy.** No `TimelineView`, no repeating SwiftUI animation. The ring's light and the head halo are `CAAnimation`s and are off under *Reduce Motion*.
