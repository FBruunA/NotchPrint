import SwiftUI
import AppKit
import ContestKit

// SAUL BASS — one gesture: the notch itself becomes a cut-paper silhouette; a bold
// flat-colour line is drawn around it, like the title-sequence bar that sweeps the frame.

enum Pal {
    static let orange = Color(red: 1.0, green: 0.38, blue: 0.10)
    static let amber  = Color(red: 1.0, green: 0.80, blue: 0.12)
    static let green  = Color(red: 0.25, green: 0.88, blue: 0.52)
    static let red    = Color(red: 1.0, green: 0.24, blue: 0.28)
    static let grey   = Color(white: 0.62)
    static func of(_ p: SimPhase) -> Color {
        switch p { case .printing: return orange; case .paused: return amber; case .complete: return green
        case .error: return red; case .idle, .offline: return grey }
    }
}

func label(_ p: SimPhase) -> String {
    switch p { case .idle: return "IDLE"; case .printing: return "PRINTING"; case .paused: return "PAUSED"
    case .complete: return "COMPLETE"; case .error: return "ERROR"; case .offline: return "OFFLINE" }
}

let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

func frac(_ s: Sim) -> Double {
    switch s.phase { case .idle, .offline: return 0; case .complete: return 1; default: return min(max(s.progress, 0), 1) }
}

// MARK: geometry
func outline(_ x0: CGFloat, _ x1: CGFloat, d: CGFloat, closed: Bool = false) -> Path {
    let h = NotchSpec.height, r = NotchSpec.bottomRadius + d
    let l = x0 - d, rt = x1 + d, b = h + d
    var p = Path()
    p.move(to: CGPoint(x: l, y: closed ? -4 : 0))
    p.addLine(to: CGPoint(x: l, y: b - r))
    p.addArc(tangent1End: CGPoint(x: l, y: b), tangent2End: CGPoint(x: l + r, y: b), radius: r)
    p.addLine(to: CGPoint(x: rt - r, y: b))
    p.addArc(tangent1End: CGPoint(x: rt, y: b), tangent2End: CGPoint(x: rt, y: b - r), radius: r)
    p.addLine(to: CGPoint(x: rt, y: closed ? -4 : 0))
    if closed { p.closeSubpath() }
    return p
}

struct Glyph: View {
    var phase: SimPhase; var size: CGFloat; var t: Double
    var body: some View {
        let c = Pal.of(phase)
        ZStack {
            switch phase {
            case .idle:
                Circle().stroke(Color.white.opacity(0.75), lineWidth: size * 0.16).frame(width: size * 0.8, height: size * 0.8)
            case .printing:
                Circle().fill(c).frame(width: size * 0.8, height: size * 0.8)
            case .paused:
                HStack(spacing: size * 0.18) {
                    Rectangle().fill(c).frame(width: size * 0.24, height: size * 0.82)
                    Rectangle().fill(c).frame(width: size * 0.24, height: size * 0.82)
                }
            case .complete:
                Path { p in
                    p.move(to: CGPoint(x: size * 0.08, y: size * 0.55)); p.addLine(to: CGPoint(x: size * 0.38, y: size * 0.85))
                    p.addLine(to: CGPoint(x: size * 0.92, y: size * 0.15))
                }.stroke(c, style: StrokeStyle(lineWidth: size * 0.26, lineCap: .butt, lineJoin: .miter)).frame(width: size, height: size)
            case .error:
                let o = reduceMotion ? 1.0 : 0.72 + 0.28 * (0.5 + 0.5 * cos(t * 2 * .pi / 2.4))
                ZStack {
                    Path { p in
                        p.move(to: CGPoint(x: size * 0.5, y: 0)); p.addLine(to: CGPoint(x: size, y: size * 0.92))
                        p.addLine(to: CGPoint(x: 0, y: size * 0.92)); p.closeSubpath()
                    }.fill(c)
                    Rectangle().fill(Color.black).frame(width: size * 0.12, height: size * 0.34).offset(y: size * 0.06)
                    Rectangle().fill(Color.black).frame(width: size * 0.12, height: size * 0.12).offset(y: size * 0.32)
                }.frame(width: size, height: size).opacity(o)
            case .offline:
                ZStack {
                    Circle().stroke(c, lineWidth: size * 0.16).frame(width: size * 0.8, height: size * 0.8)
                    Rectangle().fill(c).frame(width: size * 0.16, height: size * 1.05).rotationEffect(.degrees(45))
                }.frame(width: size, height: size)
            }
        }.frame(width: size, height: size)
    }
}

// MARK: collapsed
struct BassCollapsed: View {
    let s: Sim; let t: Double
    var rText: String {
        switch s.phase {
        case .printing, .paused: return "\(Int((s.progress * 100).rounded()))"
        case .complete: return "DONE"; case .error: return "ERR"; case .offline: return "OFF"; case .idle: return ""
        }
    }
    var body: some View {
        let L: CGFloat = 32
        let R: CGFloat = s.phase == .idle ? 0 : (s.phase == .complete ? 56 : (s.phase == .printing || s.phase == .paused ? (s.progress >= 0.995 ? 56 : 52) : 46))
        let nx0: CGFloat = (520 - NotchSpec.width) / 2
        let x0 = nx0 - L, x1 = nx0 + NotchSpec.width + R
        let c = Pal.of(s.phase)
        let f = frac(s)
        let track = outline(x0, x1, d: 2.2)
        ZStack(alignment: .topLeading) {
            // cut-paper silhouette
            outline(x0, x1, d: 0, closed: true).fill(Color.black)
            track.stroke(Color.black, style: StrokeStyle(lineWidth: 4.6))
            if s.phase == .idle {
                track.stroke(Color.white.opacity(0.4), style: StrokeStyle(lineWidth: 1.2, dash: [1.5, 4]))
            }
            if s.phase == .offline {
                track.stroke(Pal.grey.opacity(0.85), style: StrokeStyle(lineWidth: 1.6, dash: [2, 5]))
            }
            if f > 0 {
                track.trimmedPath(from: 0, to: f)
                    .stroke(c, style: StrokeStyle(lineWidth: 3.2, lineCap: .butt, dash: s.phase == .paused ? [5, 3] : []))
                // quartile cuts (segments, like a film leader)
                ForEach([0.25, 0.5, 0.75], id: \.self) { q in
                    if q < f - 0.01 {
                        track.trimmedPath(from: q - 0.0035, to: q + 0.0035).stroke(Color.black, style: StrokeStyle(lineWidth: 4.6))
                    }
                }
                if s.phase == .printing {
                    // head: a square cut-out, the lead of the line
                    let hp = track.trimmedPath(from: 0, to: f).currentPoint ?? .zero
                    Rectangle().fill(Color.white).frame(width: 4.4, height: 4.4).position(hp)
                    // a single slow comet sweeps the printed portion every 6 s
                    if !reduceMotion {
                        let u = (t / 6).truncatingRemainder(dividingBy: 1)
                        let e = u * u * (3 - 2 * u)
                        let hd = f * e
                        track.trimmedPath(from: max(0, hd - 0.07), to: hd)
                            .stroke(Color.white.opacity(0.85 * sin(.pi * u)), style: StrokeStyle(lineWidth: 1.6))
                    }
                }
                if s.phase == .error {
                    let hp = track.trimmedPath(from: 0, to: f).currentPoint ?? .zero
                    Rectangle().fill(Color.white).frame(width: 4.4, height: 4.4).position(hp)
                }
            }
            // left tab glyph
            Glyph(phase: s.phase, size: 13, t: t).position(x: nx0 - L / 2, y: NotchSpec.height / 2)
            // right tab numeral / word
            if R > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    if s.phase == .printing || s.phase == .paused {
                        Text(rText).font(.system(size: 17, weight: .black)).monospacedDigit().foregroundColor(.white)
                            .opacity(s.phase == .paused ? 0.85 : 1)
                        Text("%").font(.system(size: 9, weight: .heavy)).foregroundColor(c)
                    } else {
                        Text(rText).font(.system(size: 11, weight: .black)).tracking(1.2).foregroundColor(c)
                    }
                }
                .position(x: nx0 + NotchSpec.width + R / 2, y: NotchSpec.height / 2 - 0.5)
            }
        }
        .frame(width: 520, height: 140, alignment: .topLeading)
    }
}

// MARK: expanded
struct IslandShape: Shape {
    var r: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY - 4))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - r))
        p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX + r, y: rect.maxY), radius: r)
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.maxY))
        p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY - r), radius: r)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY - 4))
        p.closeSubpath(); return p
    }
}

struct BassExpanded: View {
    let s: Sim; let t: Double
    var big: String {
        switch s.phase {
        case .offline: return "--"; case .idle: return "00"; case .complete: return "100"
        default: return String(Int((s.progress * 100).rounded()))
        }
    }
    func stat(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(k).font(.system(size: 9, weight: .heavy)).tracking(1.4).foregroundColor(Color.white.opacity(0.55))
            Text(v).font(.system(size: 16, weight: .heavy)).monospacedDigit().foregroundColor(.white)
        }
    }
    var body: some View {
        let c = Pal.of(s.phase)
        let f = frac(s)
        let W: CGFloat = 480, camW: CGFloat = 440, camH = camW * 9 / 16
        let camY: CGFloat = 38, barY = camY + camH + 8
        ZStack(alignment: .topLeading) {
            IslandShape(r: 30).fill(Color.black)
            // shoulder row beside the notch: state (left) and camera (right)
            HStack(spacing: 7) {
                Glyph(phase: s.phase, size: 13, t: t)
                Text(label(s.phase)).font(.system(size: 12, weight: .black)).tracking(1.8).foregroundColor(c)
            }.position(x: 20 + 68, y: 16)
            HStack(spacing: 7) {
                Text(s.cameraLive ? "CAM 1" : "CAM —").font(.system(size: 11, weight: .heavy)).tracking(1.2).foregroundColor(.white.opacity(0.7))
                Image(systemName: "arrow.left.arrow.right").font(.system(size: 10, weight: .heavy)).foregroundColor(.white.opacity(0.7))
            }.position(x: W - 20 - 40, y: 16)
            // camera
            ZStack(alignment: .topLeading) {
                if let im = s.camera {
                    Image(nsImage: im).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: camW, height: camH).clipped()
                        .saturation(s.cameraLive ? 1 : 0).opacity(s.cameraLive ? 1 : 0.28)
                } else { Color.gray.frame(width: camW, height: camH) }
                if s.cameraLive {
                    HStack(spacing: 5) {
                        Rectangle().fill(Color.white).frame(width: 6, height: 6)
                        Text("LIVE").font(.system(size: 10, weight: .black)).tracking(1.4).foregroundColor(.white)
                    }.padding(.horizontal, 7).padding(.vertical, 4).background(Pal.red).padding(8)
                } else {
                    Text("NO SIGNAL").font(.system(size: 13, weight: .black)).tracking(3).foregroundColor(.white.opacity(0.8))
                        .frame(width: camW, height: camH)
                }
            }
            .frame(width: camW, height: camH).clipShape(RoundedRectangle(cornerRadius: 5)).offset(x: 20, y: camY)
            // progress bar: flat blocks, quartile cuts
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.14))
                Rectangle().fill(c).frame(width: camW * f)
                ForEach([0.25, 0.5, 0.75], id: \.self) { q in
                    Rectangle().fill(Color.black).frame(width: 2.5).offset(x: camW * q - 1.25)
                }
            }.frame(width: camW, height: 8).offset(x: 20, y: barY)
            // giant numeral
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(big).font(.system(size: s.phase == .complete ? 62 : 74, weight: .black)).monospacedDigit().tracking(-3)
                    .foregroundColor(c).minimumScaleFactor(0.5).lineLimit(1)
                Text("%").font(.system(size: 22, weight: .black)).foregroundColor(.white)
            }.offset(x: 18, y: barY + 8)
            // facts
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 20) {
                    stat("TIME LEFT", s.phase == .printing || s.phase == .paused ? fmtDuration(s.remaining) : "—")
                    stat("LAYER", s.phase == .idle || s.phase == .offline ? "—" : "\(s.layer)/\(s.totalLayers)")
                }
                HStack(alignment: .top, spacing: 20) {
                    stat("NOZZLE", s.nozzleTarget > 0 ? "\(Int(s.nozzle))°" : "\(Int(s.nozzle))° cold")
                    stat("BED", "\(Int(s.bed))°")
                }
            }.offset(x: 232, y: barY + 14)
            Text(s.filename).font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundColor(.white.opacity(0.6))
                .lineLimit(1).frame(width: camW, alignment: .leading).offset(x: 20, y: 398)
        }
        .frame(width: W, height: 420, alignment: .topLeading)
        .frame(width: 520, height: 420, alignment: .top)
    }
}

let entry = DesignEntry(
    name: "Bass — Cut Paper", designer: "Saul Bass",
    collapsed: { s, t in AnyView(BassCollapsed(s: s, t: t)) },
    expanded: { s, t in AnyView(BassExpanded(s: s, t: t)) })

MainActor.assumeIsolated {
    Harness.run(entry, outDir: FileManager.default.currentDirectoryPath + "/out")
}
