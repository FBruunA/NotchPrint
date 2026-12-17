import SwiftUI
import AppKit
import ContestKit

// MARK: palette (one ink per state, never colour-only: glyph + word always accompany it)
func accent(_ p: SimPhase) -> Color {
    switch p {
    case .printing: return Color(red: 0.42, green: 0.92, blue: 0.72)
    case .complete: return Color(red: 0.62, green: 0.95, blue: 0.80)
    case .paused: return Color(red: 1.0, green: 0.74, blue: 0.30)
    case .error: return Color(red: 1.0, green: 0.38, blue: 0.34)
    case .idle, .offline: return Color.white.opacity(0.55)
    }
}
func glyph(_ p: SimPhase) -> String {
    switch p {
    case .printing: return "arrow.up.right"
    case .paused: return "pause.fill"
    case .complete: return "checkmark"
    case .error: return "exclamationmark.triangle.fill"
    case .idle: return "circle.dotted"
    case .offline: return "wifi.slash"
    }
}
func word(_ p: SimPhase) -> String {
    switch p {
    case .printing: return "PRINTING"
    case .paused: return "PAUSED"
    case .complete: return "DONE"
    case .error: return "ERROR"
    case .idle: return "IDLE"
    case .offline: return "OFFLINE"
    }
}
func pct(_ s: Sim) -> String { "\(Int((s.progress * 100).rounded()))%" }

// MARK: the notch outline as a progress track (left top -> down -> under -> right top)
struct NotchTrack: Shape {
    var o: CGFloat
    func path(in rect: CGRect) -> Path {
        let w = NotchSpec.width, h = NotchSpec.height, r = NotchSpec.bottomRadius + o
        let x0 = rect.minX - o, x1 = rect.minX + w + o, y0 = rect.minY, yb = rect.minY + h + o
        var p = Path()
        p.move(to: CGPoint(x: x0, y: y0))
        p.addLine(to: CGPoint(x: x0, y: yb - r))
        p.addArc(tangent1End: CGPoint(x: x0, y: yb), tangent2End: CGPoint(x: x0 + r, y: yb), radius: r)
        p.addLine(to: CGPoint(x: x1 - r, y: yb))
        p.addArc(tangent1End: CGPoint(x: x1, y: yb), tangent2End: CGPoint(x: x1, y: yb - r), radius: r)
        p.addLine(to: CGPoint(x: x1, y: y0))
        return p
    }
}

struct CollapsedView: View {
    let s: Sim, t: Double
    var body: some View {
        let rect = CGRect(x: 0, y: 0, width: NotchSpec.width, height: NotchSpec.height)
        let track = NotchTrack(o: 1.2)
        let c = accent(s.phase)
        let hot = s.phase == .printing || s.phase == .paused || s.phase == .error
        let p = s.phase == .complete ? 1.0 : s.progress
        let head = track.trim(from: 0, to: max(0.0005, p)).path(in: rect).currentPoint ?? .zero
        let pulse = 0.5 + 0.5 * sin(2 * .pi * t / 4.0)
        let g = p * (t / 7.0).truncatingRemainder(dividingBy: 1.0)
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                track.stroke(Color.black.opacity(0.9), style: StrokeStyle(lineWidth: 3.8, lineCap: .round))
                if s.phase == .offline {
                    track.stroke(Color.white.opacity(0.4), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                } else if s.phase == .idle {
                    track.stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [0.5, 3.5]))
                } else {
                    track.stroke(Color.white.opacity(0.26), style: StrokeStyle(lineWidth: 1.2))
                    track.trim(from: 0, to: p).stroke(c, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                    if hot {
                        ForEach([0.25, 0.5, 0.75], id: \.self) { f in
                            let q = track.trim(from: 0, to: f).path(in: rect).currentPoint ?? .zero
                            Circle().fill(Color.black).frame(width: 2.2, height: 2.2).position(q)
                        }
                    }
                    if s.phase == .printing && p > 0.04 {
                        track.trim(from: max(0, g - 0.07), to: g)
                            .stroke(Color.white.opacity(0.85 * sin(.pi * (t / 7.0).truncatingRemainder(dividingBy: 1.0))), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                    }
                    if hot {
                        if s.phase == .printing || s.phase == .error {
                            Circle().fill(c.opacity(0.18 + 0.22 * pulse)).frame(width: 9, height: 9).position(head)
                        }
                        if s.phase == .paused {
                            Circle().stroke(c, lineWidth: 1.4).background(Circle().fill(Color.black)).frame(width: 5.5, height: 5.5).position(head)
                        } else {
                            Circle().fill(c).frame(width: s.phase == .error ? 5 : 4, height: s.phase == .error ? 5 : 4).position(head)
                        }
                    }
                }
            }
            .frame(width: rect.width, height: rect.height, alignment: .topLeading)
            .offset(x: 260 - rect.width / 2, y: 0)

            satellite
                .frame(height: 22)
                .offset(x: 260 + rect.width / 2 + 7, y: 5)
        }
        .frame(width: 520, height: 140, alignment: .topLeading)
    }

    var satellite: some View {
        let c = accent(s.phase)
        return HStack(spacing: 4) {
            Image(systemName: glyph(s.phase)).font(.system(size: 8.5, weight: .bold)).foregroundColor(c)
            switch s.phase {
            case .printing:
                Text(pct(s)).font(.system(size: 10.5, weight: .semibold)).monospacedDigit().foregroundColor(.white)
                Text(fmtDuration(s.remaining)).font(.system(size: 9.5, weight: .regular)).monospacedDigit().foregroundColor(.white.opacity(0.6))
            case .paused:
                Text(pct(s)).font(.system(size: 10.5, weight: .semibold)).monospacedDigit().foregroundColor(.white)
                Text("paused").font(.system(size: 9.5)).foregroundColor(.white.opacity(0.6))
            case .complete: Text("done").font(.system(size: 10.5, weight: .semibold)).foregroundColor(.white)
            case .error: Text("error").font(.system(size: 10.5, weight: .semibold)).foregroundColor(.white)
            case .idle: Text("idle").font(.system(size: 10.5, weight: .medium)).foregroundColor(.white.opacity(0.75))
            case .offline: Text("offline").font(.system(size: 10.5, weight: .medium)).foregroundColor(.white.opacity(0.75))
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(Capsule().fill(Color.black.opacity(0.9)))
        .fixedSize()
    }
}

// MARK: expanded
struct IslandShape: Shape {
    func path(in r: CGRect) -> Path {
        let e: CGFloat = 10, R: CGFloat = 26
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + e, y: r.minY + e), control: CGPoint(x: r.minX + e, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + e, y: r.maxY - R))
        p.addArc(tangent1End: CGPoint(x: r.minX + e, y: r.maxY), tangent2End: CGPoint(x: r.minX + e + R, y: r.maxY), radius: R)
        p.addLine(to: CGPoint(x: r.maxX - e - R, y: r.maxY))
        p.addArc(tangent1End: CGPoint(x: r.maxX - e, y: r.maxY), tangent2End: CGPoint(x: r.maxX - e, y: r.maxY - R), radius: R)
        p.addLine(to: CGPoint(x: r.maxX - e, y: r.minY + e))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - e, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct Spark: View {
    var values: [Double], target: Double, color: Color
    var body: some View {
        let lo = min(values.min() ?? 0, target > 0 ? target : .infinity), hi = max(values.max() ?? 1, target)
        let span = max(hi - lo, 6)
        func pt(_ i: Int, _ v: Double, _ w: CGFloat, _ h: CGFloat) -> CGPoint {
            CGPoint(x: w * CGFloat(i) / CGFloat(max(1, values.count - 1)), y: h - 3 - (h - 6) * CGFloat((v - lo) / span))
        }
        return GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                if target > 0 {
                    Path { q in q.move(to: CGPoint(x: 0, y: h - 3 - (h - 6) * CGFloat((target - lo) / span))); q.addLine(to: CGPoint(x: w, y: h - 3 - (h - 6) * CGFloat((target - lo) / span))) }
                        .stroke(Color.white.opacity(0.3), style: StrokeStyle(lineWidth: 0.6, dash: [2, 2]))
                }
                Path { q in
                    for (i, v) in values.enumerated() { i == 0 ? q.move(to: pt(i, v, w, h)) : q.addLine(to: pt(i, v, w, h)) }
                }.stroke(color, style: StrokeStyle(lineWidth: 1.1, lineJoin: .round))
                Circle().fill(color).frame(width: 4, height: 4).position(pt(values.count - 1, values.last ?? 0, w, h))
            }
        }
    }
}

struct ExpandedView: View {
    let s: Sim, t: Double
    var hot: Bool { s.phase == .printing || s.phase == .paused }
    var noz: [Double] { hot ? s.nozzleHistory : (0..<40).map { 34 + 221 * exp(-Double($0) / 3) * (s.phase == .complete ? 1 : 0) } }
    var bed: [Double] { hot ? (0..<40).map { 70 - 40 * exp(-Double($0) / 9) } : (0..<40).map { 31 + 39 * exp(-Double($0) / 3) * (s.phase == .complete ? 1 : 0) } }
    func tag(_ x: String) -> some View { Text(x).font(.system(size: 8, weight: .semibold)).tracking(1.2).foregroundColor(.white.opacity(0.5)).lineLimit(1).fixedSize() }

    var rightHeader: String {
        switch s.phase {
        case .printing: return "\(fmtDuration(s.remaining)) left"
        case .paused: return "paused · \(fmtDuration(s.remaining))"
        case .complete: return "done · \(fmtDuration(s.elapsed))"
        case .error: return "needs attention"
        case .idle: return "ready"
        case .offline: return "no link"
        }
    }

    var body: some View {
        let c = accent(s.phase)
        ZStack(alignment: .top) {
            IslandShape().fill(Color.black)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: glyph(s.phase)).font(.system(size: 10, weight: .bold)).foregroundColor(c)
                        Text(s.phase == .idle || s.phase == .offline ? "" : pct(s)).font(.system(size: 17, weight: .semibold)).monospacedDigit().foregroundColor(.white)
                        tag(word(s.phase))
                    }.frame(width: 126, alignment: .leading)
                    Spacer()
                    Text(rightHeader).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundColor(.white.opacity(0.8))
                        .frame(width: 126, alignment: .trailing)
                }.frame(height: 32).padding(.horizontal, 20)
                Spacer().frame(height: 6)
                camera
                Spacer().frame(height: 8)
                timeline.frame(width: 440, height: 30)
                Spacer().frame(height: 8)
                HStack(alignment: .top, spacing: 10) {
                    sparkCell("NOZZLE", noz, s.nozzleTarget, s.nozzle)
                    sparkCell("BED", bed, s.bedTarget, s.bed)
                }.frame(width: 440, height: 38)
                Spacer().frame(height: 8)
                HStack {
                    Image(systemName: "doc").font(.system(size: 9)).foregroundColor(.white.opacity(0.45))
                    Text(s.filename).font(.system(size: 10, design: .monospaced)).foregroundColor(.white.opacity(0.7)).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text("Snapmaker U1").font(.system(size: 10)).foregroundColor(.white.opacity(0.4))
                }.frame(width: 440, height: 16)
                Spacer(minLength: 0)
            }
        }
        .frame(width: 480, height: 408)
    }

    var camera: some View {
        ZStack {
            if let im = s.camera {
                Image(nsImage: im).resizable().scaledToFill().frame(width: 440, height: 247.5).clipped()
                    .saturation(s.cameraLive ? 1 : 0).brightness(s.cameraLive ? 0 : -0.35)
            } else { Color(white: 0.12) }
            if !s.cameraLive {
                VStack(spacing: 4) { Image(systemName: "video.slash").font(.system(size: 20)); Text("NO SIGNAL").font(.system(size: 10, weight: .semibold)).tracking(1.5) }.foregroundColor(.white.opacity(0.85))
            }
            VStack {
                HStack {
                    HStack(spacing: 4) {
                        Circle().fill(s.cameraLive ? Color(red: 1, green: 0.3, blue: 0.3) : Color.gray).frame(width: 5, height: 5)
                        Text(s.cameraLive ? "LIVE" : "OFF").font(.system(size: 8.5, weight: .bold)).tracking(1).foregroundColor(.white)
                    }.padding(.horizontal, 7).padding(.vertical, 3).background(Capsule().fill(Color.black.opacity(0.6)))
                    Spacer()
                }
                Spacer()
                HStack {
                    Text("Cam 1 · Toolhead").font(.system(size: 9.5, weight: .medium)).foregroundColor(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3).background(Capsule().fill(Color.black.opacity(0.6)))
                    Spacer()
                    Image(systemName: "arrow.left.arrow.right").font(.system(size: 9, weight: .semibold)).foregroundColor(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3.5).background(Capsule().fill(Color.black.opacity(0.6)))
                }
            }.padding(8)
        }
        .frame(width: 440, height: 247.5)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.12), lineWidth: 0.5))
    }

    /// One bar per layer: the print as a time series. Tall = done, short = to come.
    var timeline: some View {
        let n = max(1, s.totalLayers)
        let done = s.phase == .complete ? n : s.layer
        let c = accent(s.phase)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                tag("LAYER")
                Text("\(done) / \(n)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundColor(.white.opacity(0.9))
                Spacer()
                Text("elapsed \(fmtDuration(s.elapsed))").font(.system(size: 9.5)).monospacedDigit().foregroundColor(.white.opacity(0.5))
            }
            HStack(alignment: .bottom, spacing: 1.5) {
                ForEach(0..<n, id: \.self) { i in
                    let isDone = i < done
                    let isLast = i == done - 1
                    RoundedRectangle(cornerRadius: 0.8)
                        .fill(isLast && s.phase == .error ? accent(.error) : (isLast && s.phase == .printing ? Color.white : (isDone ? c : Color.white.opacity(0.22))))
                        .frame(width: 3.4, height: isDone ? (isLast ? 14 : 11) : 4)
                }
            }.frame(width: 440, height: 14, alignment: .bottomLeading)
        }
    }

    func sparkCell(_ label: String, _ v: [Double], _ target: Double, _ now: Double) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                tag(label)
                Spark(values: v, target: target, color: hot ? Color.white.opacity(0.9) : Color.white.opacity(0.45)).frame(width: 110, height: 24)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("\(Int(now.rounded()))°").font(.system(size: 16, weight: .semibold)).monospacedDigit().foregroundColor(.white)
                Text(target > 0 ? "target \(Int(target))°" : "off").font(.system(size: 8.5)).monospacedDigit().foregroundColor(.white.opacity(0.45))
            }
            Spacer(minLength: 0)
        }.frame(width: 215, alignment: .leading)
    }
}

MainActor.assumeIsolated {
    let entry = DesignEntry(
        name: "Tufte", designer: "Edward Tufte lens: the notch as an instrument",
        collapsed: { s, t in AnyView(CollapsedView(s: s, t: t)) },
        expanded: { s, t in AnyView(ExpandedView(s: s, t: t)) })
    Harness.run(entry, outDir: FileManager.default.currentDirectoryPath + "/out")
}
