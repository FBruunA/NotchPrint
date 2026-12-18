import SwiftUI
import AppKit
import NotchCore

struct IslandShape: Shape {
    var t: CGFloat
    var notchW: CGFloat
    var notchH: CGFloat
    var animatableData: CGFloat { get { t } set { t = newValue } }
    func path(in rect: CGRect) -> Path {
        let w = notchW + (Layout.islandW - notchW) * t
        let h = notchH + (Layout.islandH - notchH) * t
        let r = 9 + (28 - 9) * t
        let x = rect.midX - w / 2
        var p = Path()
        p.move(to: CGPoint(x: x, y: rect.minY))
        p.addLine(to: CGPoint(x: x + w, y: rect.minY))
        p.addLine(to: CGPoint(x: x + w, y: rect.minY + h - r))
        p.addArc(tangent1End: CGPoint(x: x + w, y: rect.minY + h), tangent2End: CGPoint(x: x + w - r, y: rect.minY + h), radius: r)
        p.addLine(to: CGPoint(x: x + r, y: rect.minY + h))
        p.addArc(tangent1End: CGPoint(x: x, y: rect.minY + h), tangent2End: CGPoint(x: x, y: rect.minY + h - r), radius: r)
        p.closeSubpath()
        return p
    }
}

struct NotchRingPath: Shape {
    var notchW: CGFloat
    var notchH: CGFloat
    func path(in rect: CGRect) -> Path {
        let o = Layout.ringInset
        let x0 = rect.midX - notchW / 2 - o, x1 = rect.midX + notchW / 2 + o
        let yb = rect.minY + notchH + o
        let r = 9 + o
        var p = Path()
        p.move(to: CGPoint(x: x0, y: rect.minY - 3))
        p.addLine(to: CGPoint(x: x0, y: yb - r))
        p.addArc(tangent1End: CGPoint(x: x0, y: yb), tangent2End: CGPoint(x: x0 + r, y: yb), radius: r)
        p.addLine(to: CGPoint(x: x1 - r, y: yb))
        p.addArc(tangent1End: CGPoint(x: x1, y: yb), tangent2End: CGPoint(x: x1, y: yb - r), radius: r)
        p.addLine(to: CGPoint(x: x1, y: rect.minY - 3))
        return p
    }
}

// MARK: palette: one ink per state; glyph + word always accompany colour
func ink(_ p: JobPhase) -> Color {
    switch p {
    case .printing: return Color(red: 0.42, green: 0.92, blue: 0.72)
    case .complete: return Color(red: 0.62, green: 0.95, blue: 0.80)
    case .paused: return Color(red: 1.0, green: 0.74, blue: 0.30)
    case .error: return Color(red: 1.0, green: 0.38, blue: 0.34)
    default: return Color.white.opacity(0.55)
    }
}
func inkNS(_ p: JobPhase) -> NSColor {
    switch p {
    case .printing: return NSColor(red: 0.42, green: 0.92, blue: 0.72, alpha: 1)
    case .complete: return NSColor(red: 0.62, green: 0.95, blue: 0.80, alpha: 1)
    case .paused: return NSColor(red: 1.0, green: 0.74, blue: 0.30, alpha: 1)
    case .error: return NSColor(red: 1.0, green: 0.38, blue: 0.34, alpha: 1)
    default: return NSColor.white.withAlphaComponent(0.55)
    }
}
func glyphName(_ p: JobPhase) -> String {
    switch p {
    case .printing: return "arrow.up.right"
    case .paused: return "pause.fill"
    case .complete: return "checkmark"
    case .cancelled: return "xmark"
    case .error: return "exclamationmark.triangle.fill"
    case .idle: return "circle.dotted"
    case .offline: return "wifi.slash"
    }
}

/// The notch outline is the progress axis: black bezel, white inlay, coloured fill, quartile gaps, head.
struct RingView: View {
    @ObservedObject var model: IslandModel
    var body: some View {
        let g = model.geometry
        let shape = NotchRingPath(notchW: g.notchW, notchH: g.notchH)
        let kind = model.ringKind
        let phase = kind ?? model.state.phase
        let prog = CGFloat(model.ringProgress)
        let c = ink(phase)
        let frame = CGRect(x: 0, y: 0, width: g.notchW + 24, height: g.notchH + 8)
        let head = shape.path(in: frame).trimmedPath(from: 0, to: max(0.001, prog)).currentPoint ?? .zero
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let hot = kind == .printing || kind == .paused || kind == .error
        let animate = (kind == .printing || kind == .error) && !model.expanded && prog > 0.01 && !reduce
        ZStack {
            shape.stroke(Color.black.opacity(0.9), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            if kind == nil {
                if model.state.phase == .offline {
                    shape.stroke(Color.white.opacity(0.4), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                } else {
                    shape.stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [0.5, 3.5]))
                }
            } else {
                shape.stroke(Color.white.opacity(0.26), style: StrokeStyle(lineWidth: 1.3))
                shape.trim(from: 0, to: prog).stroke(c, style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
                if hot {
                    ForEach([0.25, 0.5, 0.75], id: \.self) { f in
                        let q = shape.path(in: frame).trimmedPath(from: 0, to: f).currentPoint ?? .zero
                        Circle().fill(Color.black).frame(width: 2.4, height: 2.4).position(q)
                    }
                }
                RingSweep(notchW: g.notchW, notchH: g.notchH, progress: prog, head: head, color: inkNS(phase), active: animate)
                if hot {
                    if kind == .paused {
                        Circle().stroke(c, lineWidth: 1.5).background(Circle().fill(Color.black)).frame(width: 6, height: 6).position(head)
                    } else {
                        Circle().fill(c).frame(width: kind == .error ? 5.5 : 4.5, height: kind == .error ? 5.5 : 4.5).position(head)
                    }
                }
            }
        }
        .frame(width: frame.width, height: frame.height, alignment: .top)
        .animation(.easeOut(duration: 0.45), value: prog)
        .animation(.easeOut(duration: 0.2), value: kind == nil)
    }
}

/// Core Animation only: a glint laps the filled part (6 s) and the head halo breathes (4 s).
struct RingSweep: NSViewRepresentable {
    var notchW: CGFloat, notchH: CGFloat, progress: CGFloat, head: CGPoint, color: NSColor, active: Bool
    func makeNSView(context: Context) -> SweepNSView { SweepNSView() }
    func updateNSView(_ v: SweepNSView, context: Context) { v.update(notchW: notchW, notchH: notchH, progress: progress, head: head, color: color, active: active) }
}

final class SweepNSView: NSView {
    private let shape = CAShapeLayer()
    private let halo = CAShapeLayer()
    private var key = ""
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        shape.fillColor = nil
        shape.strokeColor = NSColor.white.withAlphaComponent(0.85).cgColor
        shape.lineWidth = 1.9
        shape.lineCap = .round
        shape.strokeStart = 0; shape.strokeEnd = 0
        shape.actions = ["strokeStart": NSNull(), "strokeEnd": NSNull(), "path": NSNull(), "bounds": NSNull(), "position": NSNull()]
        halo.path = CGPath(ellipseIn: CGRect(x: -5, y: -5, width: 10, height: 10), transform: nil)
        halo.actions = ["position": NSNull(), "opacity": NSNull(), "fillColor": NSNull()]
        layer?.addSublayer(shape)
        layer?.addSublayer(halo)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(notchW: CGFloat, notchH: CGFloat, progress: CGFloat, head: CGPoint, color: NSColor, active: Bool) {
        let size = bounds.size
        let k = "\(Int(progress * 100))|\(active)|\(Int(notchW))|\(Int(notchH))|\(Int(size.width))|\(Int(head.x))|\(color.hashValue)"
        guard k != key, size.width > 1 else { return }
        key = k
        shape.frame = bounds
        let o = Layout.ringInset, r = 9 + o
        let x0 = size.width / 2 - notchW / 2 - o, x1 = size.width / 2 + notchW / 2 + o
        let yb = size.height - (notchH + o)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: x0, y: size.height + 3))
        p.addLine(to: CGPoint(x: x0, y: yb + r))
        p.addArc(tangent1End: CGPoint(x: x0, y: yb), tangent2End: CGPoint(x: x0 + r, y: yb), radius: r)
        p.addLine(to: CGPoint(x: x1 - r, y: yb))
        p.addArc(tangent1End: CGPoint(x: x1, y: yb), tangent2End: CGPoint(x: x1, y: yb + r), radius: r)
        p.addLine(to: CGPoint(x: x1, y: size.height + 3))
        shape.path = p
        shape.removeAllAnimations()
        halo.removeAllAnimations()
        shape.isHidden = !active
        halo.isHidden = !active
        guard active, progress > 0.01 else { return }
        halo.fillColor = color.withAlphaComponent(0.9).cgColor
        halo.position = CGPoint(x: head.x, y: size.height - head.y)
        let br = CABasicAnimation(keyPath: "opacity")
        br.fromValue = 0.12; br.toValue = 0.45; br.duration = 2; br.autoreverses = true; br.repeatCount = .infinity
        br.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        halo.add(br, forKey: "breathe")
        let len: CGFloat = 0.07, total = progress + len
        let end = CAKeyframeAnimation(keyPath: "strokeEnd")
        end.values = [0, progress, progress]; end.keyTimes = [0, NSNumber(value: Double(progress / total)), 1]
        let start = CAKeyframeAnimation(keyPath: "strokeStart")
        start.values = [0, 0, progress]; start.keyTimes = [0, NSNumber(value: Double(len / total)), 1]
        let g = CAAnimationGroup()
        g.animations = [end, start]; g.duration = 6; g.repeatCount = .infinity
        g.timingFunction = CAMediaTimingFunction(name: .linear)
        shape.add(g, forKey: "sweep")
    }
}

struct CameraLayerView: NSViewRepresentable {
    let renderer: CameraRenderer
    func makeNSView(context: Context) -> NSView { renderer.hostView }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct Chip: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium, design: .rounded)).monospacedDigit()
            .foregroundColor(.white.opacity(0.85))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(Color.white.opacity(0.1)))
    }
}

struct PeekShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r = min(8, rect.height)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX - r, y: rect.maxY), radius: r)
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY - r), radius: r)
        p.closeSubpath()
        return p
    }
}

/// Always-visible, discreet status that hangs from the notch like a tiny island extension.
struct StatusPeek: View {
    @ObservedObject var model: IslandModel
    var color: Color
    var text: String
    var phase: JobPhase = .printing
    var body: some View {
        if phase == .idle {            // calm: just a green dot, no text
            Circle().fill(Color.white.opacity(0.6)).frame(width: 4, height: 4).overlay(Circle().stroke(Color.black.opacity(0.7), lineWidth: 1.5))
        } else if phase == .offline {  // hollow grey dot
            Circle().stroke(Color.gray, lineWidth: 1.2).frame(width: 5, height: 5).opacity(0.8)
        } else { capsule }
    }
    var capsule: some View {
        HStack(spacing: 5) {
            Image(systemName: glyphName(phase)).font(.system(size: 8, weight: .bold)).foregroundColor(color)
            Text(text).font(.system(size: 10.5, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundColor(.white.opacity(0.85)).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 10).frame(height: 17)
        .background(Capsule().fill(Color.black.opacity(0.9)))
        .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 0.5))
        .animation(.easeOut(duration: 0.25), value: text)
    }
}

/// Bar for displays without a notch: hangs from the top edge and flares out into it with smooth concave
/// curves (like the shoulders of a real notch), so it reads as part of the screen, not a box on top of it.
struct BarShape: Shape {
    var flare: CGFloat = 12
    var radius: CGFloat = 11
    func path(in rect: CGRect) -> Path {
        let h = rect.height, f = flare, r = min(radius, h / 2)
        let w = rect.width - 2 * f
        let xl = rect.minX + f, xr = rect.minX + f + w
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: xr, y: rect.minY + f), control: CGPoint(x: xr, y: rect.minY))
        p.addLine(to: CGPoint(x: xr, y: rect.minY + h - r))
        p.addArc(tangent1End: CGPoint(x: xr, y: rect.minY + h), tangent2End: CGPoint(x: xr - r, y: rect.minY + h), radius: r)
        p.addLine(to: CGPoint(x: xl + r, y: rect.minY + h))
        p.addArc(tangent1End: CGPoint(x: xl, y: rect.minY + h), tangent2End: CGPoint(x: xl, y: rect.minY + h - r), radius: r)
        p.addLine(to: CGPoint(x: xl, y: rect.minY + f))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY), control: CGPoint(x: xl, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

/// The no-notch island: the same flared bar, growing into the full island. `t` 0 = bar, 1 = expanded; the
/// flared shoulders stay, so the curve follows the whole way open and back.
struct MorphBarShape: Shape {
    var t: CGFloat
    var barW: CGFloat
    var barH: CGFloat
    var animatableData: CGFloat { get { t } set { t = newValue } }
    func path(in rect: CGRect) -> Path {
        let f: CGFloat = 12
        let bodyW = barW + (Layout.islandW - barW) * t
        let h = barH + (Layout.islandH - barH) * t
        let r = 11 + (28 - 11) * t
        let total = bodyW + 2 * f
        let sub = CGRect(x: rect.midX - total / 2, y: rect.minY, width: total, height: h)
        return BarShape(flare: f, radius: r).path(in: sub)
    }
}

/// Collapsed status on displays WITHOUT a notch: a small black bar hung from the top edge, as tall as the
/// menu bar. Glyph and text on top, a progress line along its bottom edge, so the state is readable at a glance.
struct StatusBar: View {
    @ObservedObject var model: IslandModel
    let text: String
    var body: some View {
        let g = model.geometry
        let kind = model.ringKind
        let phase = kind ?? model.state.phase
        let c = ink(phase)
        let prog = CGFloat(model.ringProgress)
        let quiet = phase == .idle || phase == .offline
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        ZStack(alignment: .bottom) {
            HStack(spacing: 5) {
                Image(systemName: glyphName(model.state.phase)).font(.system(size: 9, weight: .bold)).foregroundColor(quiet ? .white.opacity(0.45) : c)
                Text(text).font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundColor(.white.opacity(quiet ? 0.5 : 0.9)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(width: g.notchW - 18, height: g.notchH - 4, alignment: .center)
            .frame(maxHeight: .infinity, alignment: .top)
            if !quiet {
                GeometryReader { geo in
                    let w = geo.size.width
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18))
                        Capsule().fill(c).frame(width: max(2, w * prog))
                        if phase == .paused { Capsule().fill(Color.black).frame(width: 2).offset(x: max(0, w * prog - 1)) }
                    }
                }
                .frame(width: g.notchW - 28, height: 2.5)
                .padding(.bottom, 3)
                .opacity(phase == .complete || phase == .error ? 1 : 0.95)
                .animation(reduce ? nil : .easeOut(duration: 0.45), value: prog)
            }
        }
        .frame(width: g.notchW, height: g.notchH)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct Spark: View {
    var values: [Double], target: Double, color: Color
    var body: some View {
        let vals = values.count > 1 ? values : (values.first.map { [$0, $0] } ?? [0, 0])
        let lo = min(vals.min() ?? 0, target > 0 ? target : .infinity), hi = max(vals.max() ?? 1, target)
        let span = max(hi - lo, 6)
        func y(_ v: Double, _ h: CGFloat) -> CGFloat { h - 3 - (h - 6) * CGFloat((v - lo) / span) }
        func pt(_ i: Int, _ v: Double, _ w: CGFloat, _ h: CGFloat) -> CGPoint {
            CGPoint(x: w * CGFloat(i) / CGFloat(max(1, vals.count - 1)), y: y(v, h))
        }
        return GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                if target > 0 {
                    Path { q in q.move(to: CGPoint(x: 0, y: y(target, h))); q.addLine(to: CGPoint(x: w, y: y(target, h))) }
                        .stroke(Color.white.opacity(0.3), style: StrokeStyle(lineWidth: 0.6, dash: [2, 2]))
                }
                Path { q in
                    for (i, v) in vals.enumerated() { i == 0 ? q.move(to: pt(i, v, w, h)) : q.addLine(to: pt(i, v, w, h)) }
                }.stroke(color, style: StrokeStyle(lineWidth: 1.1, lineJoin: .round))
                Circle().fill(color).frame(width: 4, height: 4).position(pt(vals.count - 1, vals.last ?? 0, w, h))
            }
        }
    }
}

struct RootView: View {
    @ObservedObject var model: IslandModel
    let renderer: CameraRenderer
    static let spring = Animation.spring(response: 0.32, dampingFraction: 0.82)
    @State private var feedHover = false

    var body: some View {
        let g = model.geometry
        let t: CGFloat = model.expanded ? 1 : 0
        ZStack(alignment: .top) {
            Color.clear
            if g.hasNotch {
                IslandShape(t: t, notchW: g.notchW, notchH: g.notchH)
                    .fill(Color.black)
                    .shadow(color: .black.opacity(model.expanded ? 0.5 : 0), radius: 16, x: 0, y: 8)
                    .animation(Self.spring, value: model.expanded)
            } else {
                MorphBarShape(t: t, barW: g.notchW, barH: g.notchH)
                    .fill(Color.black)
                    .shadow(color: .black.opacity(model.expanded ? 0.5 : 0.3), radius: model.expanded ? 16 : 3, x: 0, y: model.expanded ? 8 : 1)
                    .animation(Self.spring, value: model.expanded)
            }
            if g.hasNotch {
                RingView(model: model)
                    .opacity(model.expanded ? 0 : 1)
                    .animation(.easeOut(duration: 0.15), value: model.expanded)
                VStack(spacing: 0) {
                    Color.clear.frame(height: g.notchH + Layout.ringInset + 6)   // clear of the ring, which stays fully visible
                    StatusPeek(model: model, color: ink(model.ringKind ?? model.state.phase), text: peekText(model.state), phase: model.state.phase)
                }
                .opacity(model.expanded ? 0 : 1)
                .animation(.easeOut(duration: 0.12), value: model.expanded)
            } else {
                StatusBar(model: model, text: peekText(model.state))
                    .opacity(model.expanded ? 0 : 1)
                    .animation(.easeOut(duration: 0.12), value: model.expanded)
            }
            content(g)
                .frame(width: Layout.islandW, height: Layout.islandH, alignment: .top)
                .clipShape(IslandShape(t: 1, notchW: g.notchW, notchH: g.notchH))
                .opacity(model.expanded ? 1 : 0)
                .animation(model.expanded ? .easeOut(duration: 0.18).delay(0.08) : .easeIn(duration: 0.1), value: model.expanded)
        }
        .frame(width: Layout.panelW, height: Layout.panelH, alignment: .top)
    }

    func stateWord(_ p: JobPhase) -> String {
        switch p {
        case .printing: return "Printing"
        case .paused: return "Paused"
        case .complete: return "Complete"
        case .cancelled: return "Cancelled"
        case .error: return "Error"
        case .idle: return "Ready"
        case .offline: return "Offline"
        }
    }
    func percentText(_ s: PrinterState) -> String {
        switch s.phase {
        case .printing, .paused, .complete: return "\(Int((s.progress * 100).rounded()))%"
        default: return ""
        }
    }

    func peekText(_ s: PrinterState) -> String {
        let pct = Int((s.progress * 100).rounded())
        switch s.phase {
        case .printing:
            if let r = s.remaining { return "\(pct)% · \(fmtDuration(r))" }
            return "\(pct)%"
        case .paused: return "Paused \(pct)%"
        case .complete: return "Done"
        case .cancelled: return "Cancelled"
        case .error: return "Error"
        case .idle: return "Ready"
        case .offline: return "Offline"
        }
    }

    func remainingText(_ s: PrinterState) -> String {
        if s.isActiveJob, let r = s.remaining { return "\(fmtDuration(r)) left" }
        if s.phase == .complete || s.phase == .cancelled || s.phase == .error, s.elapsed > 0 { return "took " + fmtDuration(s.elapsed) }
        return ""
    }
    func statusColor(_ p: JobPhase) -> Color {
        switch p {
        case .printing: return Color(red: 0.2, green: 0.8, blue: 1)
        case .paused: return .orange
        case .complete, .idle: return .green
        case .error: return .red
        default: return .gray
        }
    }

    func tag(_ x: String) -> some View {
        Text(x).font(.system(size: 8, weight: .semibold)).tracking(1.2).foregroundColor(.white.opacity(0.5)).lineLimit(1).fixedSize()
    }
    func headWord(_ p: JobPhase) -> String {
        switch p {
        case .printing: return "PRINTING"
        case .paused: return "PAUSED"
        case .complete: return "DONE"
        case .cancelled: return "CANCELLED"
        case .error: return "ERROR"
        case .idle: return "READY"
        case .offline: return "OFFLINE"
        }
    }
    func rightHeader(_ s: PrinterState) -> String {
        switch s.phase {
        case .printing: return s.remaining.map { "\(fmtDuration($0)) left" } ?? ""
        case .paused: return s.remaining.map { "paused · \(fmtDuration($0))" } ?? "paused"
        case .complete: return "done · \(fmtDuration(s.elapsed))"
        case .cancelled: return "after \(fmtDuration(s.elapsed))"
        case .error: return "needs attention"
        case .idle: return "Snapmaker U1"
        case .offline: return "no link"
        }
    }

    func content(_ g: NotchGeometry) -> some View {
        let s = model.state
        let gap: CGFloat = g.hasNotch ? g.notchW : 0          // no hardware notch: header spans the full width
        let sideW = (Layout.islandW - gap) / 2
        let c = ink(s.phase)
        let showPct = s.phase == .printing || s.phase == .paused || s.phase == .complete || s.phase == .error
        let innerW = Layout.camW
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: glyphName(s.phase)).font(.system(size: 10, weight: .bold)).foregroundColor(c)
                    if showPct { Text(percentText(s)).font(.system(size: 17, weight: .semibold)).monospacedDigit().foregroundColor(.white) }
                    tag(headWord(s.phase))
                }
                .padding(.leading, 20).frame(width: sideW, alignment: .leading)
                Spacer(minLength: 0).frame(width: gap)
                Text(rightHeader(s)).font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .foregroundColor(.white.opacity(0.8)).lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.trailing, 20).frame(width: sideW, alignment: .trailing)
            }
            .frame(height: g.notchH)
            .padding(.bottom, 4)

            ZStack(alignment: .top) {
                CameraLayerView(renderer: renderer).frame(width: Layout.camW, height: Layout.camH)
                if model.cameraStale || !model.hasFrame {
                    RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(model.cameraStale ? 0.7 : 0.4))
                        .overlay(Text(model.cameraStale ? "Camera offline" : "Connecting…")
                            .font(.system(size: 13, weight: .medium)).foregroundColor(.white.opacity(0.7)))
                }
                HStack {
                    badge
                    Spacer()
                    if model.webcams.count > 1 { switcher.opacity(feedHover ? 1 : 0.55).animation(.easeOut(duration: 0.15), value: feedHover) }
                }.padding(8)
            }
            .onHover { feedHover = $0 }
            .frame(width: Layout.camW, height: Layout.camH)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.12), lineWidth: 0.5))

            VStack(spacing: 7) {
                timeline(s, c).frame(width: innerW, height: 28)
                HStack(alignment: .top, spacing: 10) {
                    sparkCell("NOZZLE", model.nozzleHistory, s.nozzleTarget, s.nozzle)
                    sparkCell("BED", model.bedHistory, s.bedTarget, s.bed)
                }.frame(width: innerW, height: 34)
                HStack(spacing: 5) {
                    Image(systemName: "doc").font(.system(size: 9)).foregroundColor(.white.opacity(0.45))
                    Text(s.filename.isEmpty ? "no file" : s.filename).font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.white.opacity(0.7)).lineLimit(1).truncationMode(.middle)
                    Spacer()
                }.frame(width: innerW, height: 13)
            }.padding(.top, 8)
            Spacer(minLength: 0)
        }
        .foregroundColor(.white)
    }

    /// One bar per layer: the print as a time series. Tall = done, short = to come.
    func timeline(_ s: PrinterState, _ c: Color) -> some View {
        let n = 90
        let frac = s.phase == .complete ? 1.0 : (s.phase == .idle || s.phase == .offline ? 0 : s.progress)
        let done = Int((frac * Double(n)).rounded())
        let barW = (Layout.camW - CGFloat(n - 1) * 1.4) / CGFloat(n)
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                tag("LAYER")
                if let l = s.layer, let tl = s.totalLayers { Text("\(l) / \(tl)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundColor(.white.opacity(0.9)) }
                else if let l = s.layer { Text("\(l)").font(.system(size: 10, weight: .semibold)).monospacedDigit() }
                Spacer()
                if s.elapsed > 0 { Text("elapsed \(fmtDuration(s.elapsed))").font(.system(size: 9.5)).monospacedDigit().foregroundColor(.white.opacity(0.5)) }
            }
            HStack(alignment: .bottom, spacing: 1.4) {
                ForEach(0..<n, id: \.self) { i in
                    let isDone = i < done, isLast = i == done - 1
                    RoundedRectangle(cornerRadius: 0.8)
                        .fill(isLast && s.phase == .error ? ink(.error) : (isLast && s.phase == .printing ? Color.white : (isDone ? c : Color.white.opacity(0.22))))
                        .frame(width: barW, height: isDone ? (isLast ? 13 : 10) : 4)
                }
            }.frame(width: Layout.camW, height: 13, alignment: .bottomLeading)
        }
    }

    func sparkCell(_ label: String, _ hist: [Double], _ target: Double?, _ now: Double?) -> some View {
        let live = model.state.isActiveJob
        let t = target ?? 0
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                tag(label)
                Spark(values: hist, target: t, color: Color.white.opacity(live ? 0.9 : 0.45)).frame(width: 104, height: 22)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(now.map { "\(Int($0.rounded()))°" } ?? "—").font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundColor(.white)
                Text(t > 0 ? "target \(Int(t))°" : "off").font(.system(size: 8.5)).monospacedDigit().foregroundColor(.white.opacity(0.45))
            }
            Spacer(minLength: 0)
        }.frame(width: (Layout.camW - 10) / 2, alignment: .leading)
    }

    var badge: some View {
        let live = model.cameraBadge == "LIVE"
        return HStack(spacing: 5) {
            Circle().fill(live ? Color.red : Color.gray).frame(width: 6, height: 6)
            Text(model.cameraBadge).font(.system(size: 10, weight: .bold, design: .rounded)).foregroundColor(.white)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Capsule().fill(Color.black.opacity(0.55)))
    }

    var switcher: some View {
        HStack(spacing: 2) {
            ForEach(model.webcams) { cam in
                let sel = cam.path == model.selectedPath
                Text(cam.name).font(.system(size: 10, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .foregroundColor(sel ? .black : .white.opacity(0.85))
                    .background(Capsule().fill(sel ? Color.white.opacity(0.9) : Color.clear))
                    .contentShape(Capsule())
                    .onTapGesture { model.selectCamera(cam.path) }
            }
        }
        .padding(2).background(Capsule().fill(Color.black.opacity(0.55)))
    }

}
