import AppKit

enum Layout {
    static let panelW: CGFloat = 520
    static let panelH: CGFloat = 420
    static let islandW: CGFloat = 440
    static let islandH: CGFloat = 372
    static let camPad: CGFloat = 12
    static let camW: CGFloat = islandW - camPad * 2
    static let camH: CGFloat = (camW * 9 / 16).rounded()
    static let ringInset: CGFloat = 2
}

/// Notch (or synthetic pill) in global screen coordinates (bottom-left origin).
struct NotchGeometry: Equatable {
    var screenFrame: CGRect
    var notchRect: CGRect
    var hasNotch: Bool
    var notchW: CGFloat { notchRect.width }
    var notchH: CGFloat { notchRect.height }

    var panelFrame: CGRect {
        CGRect(x: notchRect.midX - Layout.panelW / 2, y: screenFrame.maxY - Layout.panelH,
               width: Layout.panelW, height: Layout.panelH)
    }
    var islandRect: CGRect {
        CGRect(x: notchRect.midX - Layout.islandW / 2, y: screenFrame.maxY - Layout.islandH,
               width: Layout.islandW, height: Layout.islandH)
    }
    func enterZone() -> CGRect {
        CGRect(x: notchRect.minX - 8, y: notchRect.minY, width: notchRect.width + 16, height: notchRect.height + 40)
    }
    func expandedZone() -> CGRect {
        CGRect(x: islandRect.minX - 12, y: islandRect.minY - 12, width: islandRect.width + 24, height: islandRect.height + 60)
    }

    /// Notch size is remembered: in full-screen spaces macOS can report zero safe-area insets / no
    /// auxiliary areas, which used to flip the island to a synthetic pill (visible "flapping").
    private static let cacheKey = "notchSizeCache"

    private static func isBuiltin(_ s: NSScreen) -> Bool {
        guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return false }
        return CGDisplayIsBuiltin(id) != 0
    }

    /// Preview/testing: pretend the display has no notch (`--no-notch`).
    static var forceNoNotch = false
    /// Width of the status bar shown on displays without a notch.
    static let barW: CGFloat = 164

    /// A display without a notch: a bar of our own, as tall as that screen's menu bar, centred at the top.
    private static func barGeometry(on s: NSScreen) -> NotchGeometry {
        let f = s.frame
        let menuH = f.maxY - s.visibleFrame.maxY
        let h = max(26, min(38, menuH > 0 ? menuH : 28))
        return NotchGeometry(screenFrame: f, notchRect: CGRect(x: f.midX - barW / 2, y: f.maxY - h, width: barW, height: h), hasNotch: false)
    }

    /// Chooses the screen per display: a notched one if any (the notch layout), otherwise the screen that
    /// holds the menu bar (the bar layout). Re-run on every screen change, so plugging in or removing a
    /// display switches the layout.
    static func detect() -> NotchGeometry? {
        let screens = NSScreen.screens
        let d = UserDefaults.standard
        if forceNoNotch, let s = screens.first { return barGeometry(on: s) }
        if let s = screens.first(where: { $0.safeAreaInsets.top > 0 }) {
            let f = s.frame
            let l = s.auxiliaryTopLeftArea?.width ?? 0
            let r = s.auxiliaryTopRightArea?.width ?? 0
            var w = f.width - l - r
            var x = f.minX + l
            let cached = d.array(forKey: cacheKey) as? [Double]
            if (l == 0 && r == 0) || w < 40 || w > 400 { w = CGFloat(cached?.first ?? 190); x = f.midX - w / 2 }
            let h = s.safeAreaInsets.top
            if cached == nil || abs((cached?[0] ?? 0) - Double(w)) > 0.5 || abs((cached?[1] ?? 0) - Double(h)) > 0.5 {
                d.set([Double(w), Double(h)], forKey: cacheKey)
            }
            return NotchGeometry(screenFrame: f, notchRect: CGRect(x: x, y: f.maxY - h, width: w, height: h), hasNotch: true)
        }
        // No inset reported (full-screen space, or a Mac without a notch).
        let builtin = screens.first(where: isBuiltin)
        if let s = builtin, let c = d.array(forKey: cacheKey) as? [Double], c.count == 2 {
            let f = s.frame, w = CGFloat(c[0]), h = CGFloat(c[1])
            return NotchGeometry(screenFrame: f, notchRect: CGRect(x: f.midX - w / 2, y: f.maxY - h, width: w, height: h), hasNotch: true)
        }
        guard let s = screens.first ?? NSScreen.main else { return nil }   // screens.first is the menu-bar screen
        return barGeometry(on: s)
    }
}

func fmtDuration(_ s: TimeInterval) -> String {
    let t = Int(max(0, s).rounded())
    if t < 60 { return "\(t)s" }
    if t < 3600 { return "\(t / 60)m" }
    return "\(t / 3600)h \(String(format: "%02d", (t % 3600) / 60))m"
}
