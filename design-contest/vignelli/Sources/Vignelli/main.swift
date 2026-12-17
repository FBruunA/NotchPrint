import SwiftUI
import AppKit
import ContestKit

// VIGNELLI — one grid (4 pt module), one typeface (Helvetica Neue), one line (the route).
let green = Color(red: 0.22, green: 0.82, blue: 0.46)
let amber = Color(red: 1.00, green: 0.73, blue: 0.12)
let red = Color(red: 1.00, green: 0.30, blue: 0.26)
let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

func hv(_ s: CGFloat, _ bold: Bool = true) -> Font { .custom(bold ? "HelveticaNeue-Bold" : "HelveticaNeue", size: s) }

func tone(_ p: SimPhase) -> Color {
    switch p {
    case .printing: return green
    case .paused: return amber
    case .error: return red
    case .complete: return .white
    default: return Color.white.opacity(0.55)
    }
}
func stateWord(_ s: Sim) -> String {
    switch s.phase {
    case .idle: return "READY"; case .printing: return "PRINTING"; case .paused: return "PAUSED"
    case .complete: return "COMPLETE"; case .error: return "ERROR"; case .offline: return "OFFLINE"
    }
}

/// The signage bullet. Shape differs per state, so colour is never the only cue.
struct Bullet: View {
    var s: Sim; var d: CGFloat
    var body: some View {
        let c = tone(s.phase)
        ZStack {
            switch s.phase {
            case .printing:
                Circle().fill(c)
                Image(systemName: "play.fill").font(.system(size: d * 0.42, weight: .black)).foregroundColor(.black).offset(x: d * 0.04)
            case .paused:
                Circle().fill(c)
                Image(systemName: "pause.fill").font(.system(size: d * 0.46, weight: .black)).foregroundColor(.black)
            case .complete:
                Circle().fill(c)
                Image(systemName: "checkmark").font(.system(size: d * 0.5, weight: .black)).foregroundColor(.black)
            case .error:
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: d * 0.98, weight: .black)).foregroundColor(c)
            case .idle:
                Circle().strokeBorder(c, lineWidth: d * 0.12)
                Capsule().fill(c).frame(width: d * 0.38, height: d * 0.12)
            case .offline:
                Circle().strokeBorder(c, style: StrokeStyle(lineWidth: d * 0.12, dash: [d * 0.14, d * 0.1]))
                Capsule().fill(c).frame(width: d * 0.7, height: d * 0.1).rotationEffect(.degrees(-45))
            }
        }.frame(width: d, height: d)
    }
}

struct Island: Shape {
    var r: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path(); let w = rect.width, h = rect.height
        p.move(to: .zero); p.addLine(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w, y: h - r))
        p.addArc(tangent1End: CGPoint(x: w, y: h), tangent2End: CGPoint(x: w - r, y: h), radius: r)
        p.addLine(to: CGPoint(x: r, y: h))
        p.addArc(tangent1End: CGPoint(x: 0, y: h), tangent2End: CGPoint(x: 0, y: h - r), radius: r)
        p.closeSubpath(); return p
    }
}

/// The rail runs down the left edge, along the bottom under the notch, up the right edge.
func railPath(w: CGFloat, h: CGFloat, r: CGFloat, inset i: CGFloat) -> Path {
    var p = Path(); let rr = r - i
    p.move(to: CGPoint(x: i, y: 0)); p.addLine(to: CGPoint(x: i, y: h - r))
    p.addArc(tangent1End: CGPoint(x: i, y: h - i), tangent2End: CGPoint(x: i + rr, y: h - i), radius: rr)
    p.addLine(to: CGPoint(x: w - i - rr, y: h - i))
    p.addArc(tangent1End: CGPoint(x: w - i, y: h - i), tangent2End: CGPoint(x: w - i, y: h - r), radius: rr)
    p.addLine(to: CGPoint(x: w - i, y: 0))
    return p
}

struct Collapsed: View {
    var s: Sim; var t: Double
    let lw: CGFloat = 32, rw: CGFloat = 44
    var body: some View {
        let W = lw + NotchSpec.width + rw, H = NotchSpec.height
        let rail = railPath(w: W, h: H, r: 9, inset: 1.5)
        let c = tone(s.phase)
        let frac: Double = s.phase == .printing || s.phase == .paused || s.phase == .error ? s.progress : (s.phase == .complete ? 1 : 0)
        ZStack(alignment: .topLeading) {
            Island(r: 9).fill(Color.black)
            // track
            rail.stroke(Color.white.opacity(0.20), style: StrokeStyle(lineWidth: 2, dash: s.phase == .offline ? [2, 3] : []))
            if frac > 0 {
                rail.trim(from: 0, to: frac).stroke(c, style: StrokeStyle(lineWidth: 2.5, lineCap: .butt))
                if s.phase == .printing {
                    let pt = rail.trimmedPath(from: 0, to: frac).currentPoint ?? .zero
                    let k = reduceMotion ? 0.5 : 0.5 + 0.5 * sin(t * 2 * .pi / 2.6)
                    Circle().fill(Color.white).opacity(0.55 + 0.45 * k).frame(width: 4.5, height: 4.5).position(pt)
                }
            }
            // left wing: bullet
            Bullet(s: s, d: 14).position(x: lw / 2 + 1, y: 15)
            // right wing: numeral
            HStack(alignment: .firstTextBaseline, spacing: 1) { rightLabel }
                .frame(width: rw, height: 30, alignment: .center).offset(x: lw + NotchSpec.width, y: 0)
        }
        .frame(width: W, height: H, alignment: .topLeading)
        .offset(x: (rw - lw) / 2)
        .frame(width: 520, height: 140, alignment: .top)
    }
    @ViewBuilder var rightLabel: some View {
        let c = tone(s.phase)
        switch s.phase {
        case .printing, .paused:
            Text(String(format: "%d", Int((s.progress * 100).rounded()))).font(hv(14)).foregroundColor(.white)
            Text("%").font(hv(8)).foregroundColor(c)
        case .complete: Text("DONE").font(hv(9.5)).foregroundColor(.white)
        case .error: Text("ERR").font(hv(9.5)).foregroundColor(red)
        case .idle: Text("READY").font(hv(8.5)).foregroundColor(.white.opacity(0.75))
        case .offline: Text("OFF").font(hv(9.5)).foregroundColor(.white.opacity(0.6))
        }
    }
}

struct Expanded: View {
    var s: Sim; var t: Double
    var body: some View {
        let c = tone(s.phase)
        let W: CGFloat = 480, H: CGFloat = 420, m: CGFloat = 24, cw = W - 2 * m, ch = (cw * 9 / 16).rounded()
        ZStack(alignment: .topLeading) {
            Island(r: 28).fill(Color.black)
            // header band beside the notch
            HStack(spacing: 8) { Bullet(s: s, d: 14); Text(stateWord(s)).font(hv(12)).foregroundColor(.white).tracking(0.8) }
                .frame(height: 32).offset(x: m, y: 0)
            HStack(spacing: 6) {
                Circle().fill(s.cameraLive ? red : Color.white.opacity(0.4)).frame(width: 6, height: 6)
                Text(s.cameraLive ? "LIVE" : "NO SIGNAL").font(hv(10)).tracking(1).foregroundColor(.white)
            }.frame(width: 140, height: 32, alignment: .trailing).offset(x: W - m - 140, y: 0)
            // camera
            ZStack(alignment: .bottomLeading) {
                Group {
                    if let im = s.camera { Image(nsImage: im).resizable().aspectRatio(contentMode: .fill) } else { Color.gray }
                }.frame(width: cw, height: ch).clipped()
                    .saturation(s.cameraLive ? 1 : 0).opacity(s.cameraLive ? 1 : 0.35)
                LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                HStack {
                    Text("CAM 1  TOOLHEAD").font(hv(9)).tracking(1).foregroundColor(.white)
                    Spacer()
                    HStack(spacing: 4) {
                        ForEach(0..<3, id: \.self) { i in
                            Text("\(i + 1)").font(hv(9)).frame(width: 16, height: 16)
                                .foregroundColor(i == 0 ? .black : .white.opacity(0.8))
                                .background(Circle().fill(i == 0 ? Color.white : Color.white.opacity(0.18)))
                        }
                    }
                }.padding(10).frame(width: cw, height: ch, alignment: .bottom)
                if !s.cameraLive { Text("NO SIGNAL").font(hv(15)).tracking(2).foregroundColor(.white.opacity(0.8)).frame(width: cw, height: ch) }
            }.frame(width: cw, height: ch).clipShape(RoundedRectangle(cornerRadius: 6)).offset(x: m, y: 36)
            // route line with ten stations
            let ly = 36 + ch + 16
            routeLine(c: c, w: cw).frame(width: cw, height: 12).offset(x: m, y: ly)
            // data
            let dy = ly + 20
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .lastTextBaseline) {
                    Text(bigNum).font(hv(34)).foregroundColor(.white).kerning(-1)
                    if s.phase == .printing || s.phase == .paused { Text("%").font(hv(18)).foregroundColor(c) }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(s.phase == .printing || s.phase == .paused ? fmtDuration(s.remaining) : (s.phase == .complete ? fmtDuration(s.elapsed) : "—")).font(hv(20)).foregroundColor(.white)
                        Text(s.phase == .complete ? "TOTAL TIME" : "REMAINING").font(hv(8.5)).tracking(1).foregroundColor(.white.opacity(0.55))
                    }
                }.frame(width: cw)
                Rectangle().fill(Color.white).frame(width: cw, height: 1.5).padding(.top, 6)
                HStack(alignment: .top, spacing: 0) {
                    cell("FILE", s.filename.replacingOccurrences(of: ".gcode", with: ""), 180)
                    cell("LAYER", "\(s.layer)/\(s.totalLayers)", 80)
                    cell("NOZZLE", "\(Int(s.nozzle))°", 76)
                    cell("BED", "\(Int(s.bed))°", 60)
                }.padding(.top, 8)
            }.offset(x: m, y: dy)
        }.frame(width: W, height: H, alignment: .topLeading).frame(width: 520, height: 420, alignment: .top)
    }
    var bigNum: String {
        switch s.phase {
        case .printing, .paused: return "\(Int((s.progress * 100).rounded()))"
        case .complete: return "100%"
        case .error: return "ERR"
        case .idle: return "READY"
        case .offline: return "OFF"
        }
    }
    func cell(_ k: String, _ v: String, _ w: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(hv(8.5)).tracking(1).foregroundColor(.white.opacity(0.55))
            Text(v).font(hv(13)).foregroundColor(.white).lineLimit(1).truncationMode(.middle)
        }.frame(width: w, alignment: .leading)
    }
    func routeLine(c: Color, w: CGFloat) -> some View {
        let f: Double = s.phase == .complete ? 1 : (s.phase == .idle || s.phase == .offline ? 0 : s.progress)
        return ZStack(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.2)).frame(width: w, height: 4)
            Capsule().fill(c).frame(width: max(0, w * f), height: 4)
            ForEach(0..<11, id: \.self) { i in
                let x = w * CGFloat(i) / 10, done = Double(i) / 10 <= f + 0.0001 && f > 0
                Circle().fill(done ? c : Color.black).frame(width: i % 5 == 0 ? 10 : 7, height: i % 5 == 0 ? 10 : 7)
                    .overlay(Circle().strokeBorder(done ? c : Color.white.opacity(0.45), lineWidth: 1.5))
                    .position(x: x, y: 6)
            }
            if f > 0 && f < 1 {
                Circle().fill(Color.white).frame(width: 12, height: 12).overlay(Circle().strokeBorder(c, lineWidth: 3)).position(x: w * f, y: 6)
            }
        }.frame(width: w, height: 12)
    }
}

let entry = DesignEntry(
    name: "Vignelli", designer: "Massimo Vignelli — The Route",
    collapsed: { s, t in AnyView(Collapsed(s: s, t: t)) },
    expanded: { s, t in AnyView(Expanded(s: s, t: t)) })

MainActor.assumeIsolated { Harness.run(entry, outDir: FileManager.default.currentDirectoryPath + "/out") }
