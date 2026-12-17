import SwiftUI
import AppKit
import ContestKit

// RAMS — "Weniger, aber besser". One orange line is the instrument; one small tab is the label.
let orange = Color(red: 0.96, green: 0.43, blue: 0.10)
let amber  = Color(red: 0.93, green: 0.76, blue: 0.22)
let lime   = Color(red: 0.62, green: 0.80, blue: 0.30)
let signal = Color(red: 0.93, green: 0.24, blue: 0.20)
let w = NotchSpec.width, h = NotchSpec.height, r = NotchSpec.bottomRadius

func tone(_ s: Sim) -> Color {
    switch s.phase {
    case .printing: return orange
    case .paused: return amber
    case .complete: return lime
    case .error: return signal
    default: return Color.white.opacity(0.45)
    }
}
func glyph(_ s: Sim) -> String {
    switch s.phase {
    case .idle: return "circle"
    case .printing: return "circle.fill"
    case .paused: return "pause.fill"
    case .complete: return "checkmark"
    case .error: return "exclamationmark.triangle.fill"
    case .offline: return "wifi.slash"
    }
}
func label(_ s: Sim) -> String {
    switch s.phase {
    case .idle: return "Ready"
    case .printing: return "Printing"
    case .paused: return "Paused"
    case .complete: return "Complete"
    case .error: return "Error"
    case .offline: return "Offline"
    }
}
func pct(_ s: Sim) -> Int { Int((s.progress * 100).rounded()) }

// The contour hugging the notch, offset outward by d. Runs left-top -> bottom -> right-top.
func contour(_ d: CGFloat) -> Path {
    Path { p in
        p.move(to: CGPoint(x: -d, y: -1))
        p.addLine(to: CGPoint(x: -d, y: h - r))
        p.addArc(tangent1End: CGPoint(x: -d, y: h + d), tangent2End: CGPoint(x: r, y: h + d), radius: r + d)
        p.addLine(to: CGPoint(x: w - r, y: h + d))
        p.addArc(tangent1End: CGPoint(x: w + d, y: h + d), tangent2End: CGPoint(x: w + d, y: h - r), radius: r + d)
        p.addLine(to: CGPoint(x: w + d, y: -1))
    }
}
func pointAt(_ path: Path, _ f: CGFloat) -> CGPoint {
    let a = max(0, f - 0.002), b = min(1, f + 0.002)
    let rc = path.trimmedPath(from: a, to: b).boundingRect
    return CGPoint(x: rc.midX, y: rc.midY)
}

struct TabShape: Shape {
    var e: CGFloat = 6, rb: CGFloat = 8
    func path(in rc: CGRect) -> Path {
        let W = rc.width, H = rc.height
        var p = Path()
        p.move(to: .zero)
        p.addQuadCurve(to: CGPoint(x: e, y: e), control: CGPoint(x: e, y: 0))
        p.addLine(to: CGPoint(x: e, y: H - rb))
        p.addQuadCurve(to: CGPoint(x: e + rb, y: H), control: CGPoint(x: e, y: H))
        p.addLine(to: CGPoint(x: W - e - rb, y: H))
        p.addQuadCurve(to: CGPoint(x: W - e, y: H - rb), control: CGPoint(x: W - e, y: H))
        p.addLine(to: CGPoint(x: W - e, y: e))
        p.addQuadCurve(to: CGPoint(x: W, y: 0), control: CGPoint(x: W - e, y: 0))
        p.closeSubpath()
        return p
    }
}

func tabWidth(_ s: Sim) -> CGFloat {
    switch s.phase {
    case .idle: return 70
    case .printing: return 112
    case .paused: return 124
    case .complete: return 90
    case .error: return 116
    case .offline: return 84
    }
}

struct Instrument: View {
    var s: Sim, t: Double
    var body: some View {
        let d: CGFloat = 2.5
        let c = contour(d)
        let active = s.phase == .printing || s.phase == .paused || s.phase == .error
        let f = s.phase == .complete ? 1.0 : (active ? s.progress : 0)
        let pulse = s.phase == .printing ? 0.5 + 0.5 * sin(2 * .pi * t / 2.4) : 1
        ZStack(alignment: .topLeading) {
            // bezel: the notch, grown by a few points, so the line reads on any wallpaper
            c.stroke(Color.black, style: StrokeStyle(lineWidth: 7, lineCap: .butt))
            // scale
            if s.phase == .offline {
                c.stroke(Color.white.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [2, 3]))
            } else {
                c.stroke(Color.white.opacity(0.26), style: StrokeStyle(lineWidth: 2))
            }
            if f > 0 {
                c.trimmedPath(from: 0, to: f).stroke(tone(s), style: StrokeStyle(lineWidth: 2.4, lineCap: .butt))
            }
            // quarter ticks: little gaps in the line, like a dial
            ForEach([0.25, 0.5, 0.75], id: \.self) { q in
                let pt = pointAt(c, q)
                Circle().fill(Color.black).frame(width: 2.6, height: 2.6).position(pt)
            }
            // the needle tip
            if s.phase == .printing || s.phase == .paused {
                let pt = pointAt(c, f)
                Circle().fill(Color.white).frame(width: 4, height: 4)
                    .opacity(s.phase == .printing ? 0.55 + 0.45 * pulse : 0.9)
                    .position(pt)
            }
        }
        .frame(width: w, height: h, alignment: .topLeading)
    }
}

struct Tab: View {
    var s: Sim
    var body: some View {
        let dim = s.phase == .idle || s.phase == .offline
        HStack(spacing: 4) {
            if s.phase == .printing {
                Text("\(pct(s))").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                Text("%").font(.system(size: 8, weight: .medium)).foregroundColor(.white.opacity(0.6)).padding(.leading, -3)
                Rectangle().fill(Color.white.opacity(0.25)).frame(width: 1, height: 8).padding(.horizontal, 2)
                Text(fmtDuration(s.remaining)).font(.system(size: 9.5, weight: .regular)).monospacedDigit().foregroundColor(.white.opacity(0.75))
            } else {
                Image(systemName: glyph(s)).font(.system(size: 8, weight: .bold)).foregroundColor(tone(s))
                if s.phase == .paused || s.phase == .error {
                    Text("\(pct(s))%").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                }
                Text(label(s)).font(.system(size: 9.5, weight: .regular)).foregroundColor(.white.opacity(dim ? 0.6 : 0.78))
            }
        }
        .foregroundColor(.white)
        .frame(width: tabWidth(s) - 12, height: 16)
        .padding(.top, 5)
        .frame(width: tabWidth(s), height: 21, alignment: .top)
        .background(TabShape().fill(Color.black))
    }
}

func collapsedView(_ s: Sim, _ t: Double) -> AnyView {
    AnyView(
        ZStack(alignment: .top) {
            Instrument(s: s, t: t).frame(width: w, height: h)
            Tab(s: s).offset(y: h + 5.5)
        }
        .frame(width: 520, height: 140, alignment: .top)
    )
}

// MARK: Expanded
struct Scale: View {
    var s: Sim
    var body: some View {
        let W: CGFloat = 400
        let f = s.phase == .complete ? 1 : (s.phase == .idle || s.phase == .offline ? 0 : s.progress)
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.white.opacity(0.18)).frame(width: W, height: 2).offset(y: 6)
            Rectangle().fill(tone(s)).frame(width: W * f, height: 2).offset(y: 6)
            ForEach(0...20, id: \.self) { i in
                let major = i % 10 == 0, mid = i % 2 == 0
                Rectangle().fill(Color.white.opacity(major ? 0.7 : (mid ? 0.4 : 0.22)))
                    .frame(width: 1, height: major ? 8 : (mid ? 5 : 3))
                    .offset(x: CGFloat(i) / 20 * (W - 1), y: 8)
            }
            // pointer
            if f > 0 {
                Path { p in p.move(to: CGPoint(x: -3.5, y: 0)); p.addLine(to: CGPoint(x: 3.5, y: 0)); p.addLine(to: CGPoint(x: 0, y: 6)); p.closeSubpath() }
                    .fill(tone(s)).offset(x: W * f - 0.5, y: 0)
            }
            Group {
                Text("0").position(x: 3, y: 26)
                Text("50").position(x: W / 2, y: 26)
                Text("100").position(x: W - 8, y: 26)
            }.font(.system(size: 7.5, weight: .medium)).monospacedDigit().foregroundColor(.white.opacity(0.45))
        }.frame(width: W, height: 32, alignment: .topLeading)
    }
}

struct Readout: View {
    var k: String, v: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(k).font(.system(size: 7.5, weight: .semibold)).tracking(0.9).foregroundColor(.white.opacity(0.45))
            Text(v).font(.system(size: 14, weight: .regular)).monospacedDigit().foregroundColor(.white)
        }.frame(width: 76, alignment: .leading)
    }
}

func expandedView(_ s: Sim, _ t: Double) -> AnyView {
    let off = s.phase == .offline
    let hot = s.phase == .printing || s.phase == .paused
    let bigText: String = {
        switch s.phase {
        case .complete: return "100"
        case .idle, .offline: return "--"
        default: return "\(pct(s))"
        }
    }()
    return AnyView(
        VStack(alignment: .leading, spacing: 0) {
            // header — sits beside the physical notch
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: glyph(s)).font(.system(size: 9, weight: .bold)).foregroundColor(tone(s))
                    Text(label(s)).font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                }
                Spacer()
                HStack(spacing: 5) {
                    if off {
                        Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 1).frame(width: 6, height: 6)
                        Text("NO SIGNAL").font(.system(size: 8.5, weight: .semibold)).tracking(1).foregroundColor(.white.opacity(0.55))
                    } else {
                        Circle().fill(orange).frame(width: 6, height: 6)
                        Text("LIVE").font(.system(size: 8.5, weight: .semibold)).tracking(1).foregroundColor(.white.opacity(0.85))
                    }
                }
            }
            .frame(height: 32)
            // camera: the hero
            ZStack {
                Color(white: 0.08)
                if let im = s.camera {
                    Image(nsImage: im).resizable().scaledToFill()
                        .saturation(off ? 0 : 1).brightness(off ? -0.35 : 0)
                }
                if off {
                    Text("Camera unavailable").font(.system(size: 11)).foregroundColor(.white.opacity(0.8))
                }
            }
            .frame(width: 400, height: 225).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(s.phase == .error ? signal : Color.white.opacity(0.1), lineWidth: s.phase == .error ? 1.5 : 0.5))
            .padding(.top, 6)
            Scale(s: s).padding(.top, 12)
            // readouts
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(bigText).font(.system(size: 46, weight: .ultraLight)).monospacedDigit().foregroundColor(.white)
                    Text("%").font(.system(size: 14, weight: .light)).foregroundColor(.white.opacity(0.6))
                }.frame(width: 120, alignment: .leading)
                Readout(k: "REMAINING", v: s.phase == .printing || s.phase == .paused ? fmtDuration(s.remaining) : "–")
                Readout(k: "LAYER", v: hot || s.phase == .complete || s.phase == .error ? "\(s.layer) / \(s.totalLayers)" : "–")
                Readout(k: "NOZZLE", v: off ? "–" : "\(Int(s.nozzle))°")
                Readout(k: "BED", v: off ? "–" : "\(Int(s.bed))°").frame(width: 50, alignment: .leading)
            }.padding(.top, 2)
            Rectangle().fill(Color.white.opacity(0.14)).frame(width: 400, height: 0.5).padding(.top, 10)
            HStack {
                Text(s.filename).font(.system(size: 10.5)).foregroundColor(.white.opacity(0.65)).lineLimit(1)
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "video").font(.system(size: 8.5))
                    Text("Toolhead").font(.system(size: 10.5))
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 7))
                }.foregroundColor(.white.opacity(0.65))
            }.frame(width: 400).padding(.top, 8)
        }
        .padding(.horizontal, 16).padding(.bottom, 14)
        .frame(width: 432, alignment: .topLeading)
        .background(
            Path { p in
                let W: CGFloat = 432, H: CGFloat = 416, R: CGFloat = 26
                p.move(to: .zero); p.addLine(to: CGPoint(x: W, y: 0)); p.addLine(to: CGPoint(x: W, y: H - R))
                p.addArc(tangent1End: CGPoint(x: W, y: H), tangent2End: CGPoint(x: W - R, y: H), radius: R)
                p.addLine(to: CGPoint(x: R, y: H))
                p.addArc(tangent1End: CGPoint(x: 0, y: H), tangent2End: CGPoint(x: 0, y: H - R), radius: R)
                p.closeSubpath()
            }.fill(Color.black)
        )
        .frame(width: 520, height: 420, alignment: .top)
    )
}

MainActor.assumeIsolated {
    Harness.run(DesignEntry(name: "Rams", designer: "Dieter Rams / Braun", collapsed: collapsedView, expanded: expandedView),
                outDir: FileManager.default.currentDirectoryPath + "/out")
}
