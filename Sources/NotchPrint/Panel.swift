import AppKit
import SwiftUI

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class IslandHostingView<Content: View>: NSHostingView<Content> {
    var isExpanded: () -> Bool = { false }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isExpanded() else { return nil }
        let p = convert(point, from: superview)
        let h = Layout.islandH
        let y = isFlipped ? 0 : bounds.height - h
        let r = NSRect(x: (bounds.width - Layout.islandW) / 2, y: y, width: Layout.islandW, height: h)
        return r.contains(p) ? super.hitTest(point) : nil
    }
}

/// Owns the panel, hover detection and expand/collapse.
final class PanelController {
    let model: IslandModel
    let renderer: CameraRenderer
    let panel: IslandPanel
    private let hosting: IslandHostingView<RootView>
    private var monitors: [Any] = []
    private var timer: Timer?
    private var expandWork: DispatchWorkItem?
    private var collapseWork: DispatchWorkItem?
    var hoverDelay: TimeInterval = 0.05
    var hoverEnabled = true
    var geometry: NotchGeometry?

    init(model: IslandModel, renderer: CameraRenderer) {
        self.model = model; self.renderer = renderer
        panel = IslandPanel(contentRect: NSRect(x: 0, y: 0, width: Layout.panelW, height: Layout.panelH),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        hosting = IslandHostingView(rootView: RootView(model: model, renderer: renderer))
        hosting.sizingOptions = []
        hosting.isExpanded = { [weak model] in model?.expanded ?? false }
        panel.contentView = hosting
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isFloatingPanel = true   // NOTE: this resets level to 3, so level must be set AFTER
        panel.level = .popUpMenu       // above the menu bar and the full-screen menu bar reveal
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
    }

    var hostingView: NSView { hosting }

    func updateGeometry() {
        guard let g = NotchGeometry.detect() else { return }   // never hide: keep the last good geometry
        if g != geometry {
            geometry = g
            model.geometry = g
            panel.setFrame(g.panelFrame, display: true)
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// Re-assert the panel on every Space / full-screen change without moving or hiding it.
    func reassert() {
        updateGeometry()
        if !panel.isVisible { panel.orderFrontRegardless() }
        evaluate()
    }

    func startHover() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in self?.evaluate() }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in self?.evaluate(); return e }) { monitors.append(m) }
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.evaluate() }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func evaluate() {
        guard hoverEnabled, let g = geometry else { return }
        let m = NSEvent.mouseLocation
        if !model.expanded {
            collapseWork?.cancel(); collapseWork = nil
            if g.enterZone().contains(m) && NSEvent.pressedMouseButtons == 0 {
                if expandWork == nil {
                    let w = DispatchWorkItem { [weak self] in
                        guard let self else { return }
                        self.expandWork = nil
                        if let g = self.geometry, g.enterZone().contains(NSEvent.mouseLocation) { self.setExpanded(true) }
                    }
                    expandWork = w
                    if hoverDelay <= 0 { w.perform() } else { DispatchQueue.main.asyncAfter(deadline: .now() + hoverDelay, execute: w) }
                }
            } else { expandWork?.cancel(); expandWork = nil }
        } else {
            expandWork?.cancel(); expandWork = nil
            if g.expandedZone().contains(m) { collapseWork?.cancel(); collapseWork = nil }
            else if collapseWork == nil {
                let w = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.collapseWork = nil
                    if let g = self.geometry, !g.expandedZone().contains(NSEvent.mouseLocation) { self.setExpanded(false) }
                }
                collapseWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
            }
        }
    }

    /// Single code path for hover and diagnostics.
    func setExpanded(_ on: Bool) {
        guard model.expanded != on else { return }
        panel.ignoresMouseEvents = !on
        renderer.setEnabled(on)
        withAnimation(RootView.spring) { model.expanded = on }
    }
}
