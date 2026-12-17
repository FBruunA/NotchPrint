import SwiftUI
import AppKit
import ContestKit

// MARK: tokens
func accent(_ s: Sim) -> Color {
    switch s.phase {
    case .printing: return Color(red: 0.62, green: 0.90, blue: 1.0)
    case .paused: return Color(red: 1.0, green: 0.76, blue: 0.30)
    case .complete: return Color(red: 0.45, green: 0.95, blue: 0.62)
    case .error: return Color(red: 1.0, green: 0.38, blue: 0.34)
    case .idle: return Color.white.opacity(0.55)
    case .offline: return Color(white: 0.55)
    }
}
func glyph(_ s: Sim) -> String {
    switch s.phase {
    case .printing: return "printer.fill"
    case .paused: return "pause.fill"
    case .complete: return "checkmark"
    case .error: return "exclamationmark.triangle.fill"
    case .idle: return "printer"
    case .offline: return "wifi.slash"
    }
}
func word(_ s: Sim) -> String {
    switch s.phase {
    case .printing: return "Printing"; case .paused: return "Paused"; case .complete: return "Complete"
    case .error: return "Error"; case .idle: return "Idle"; case .offline: return "Offline"
    }
}
func shortText(_ s: Sim) -> String {
    switch s.phase {
    case .printing, .paused: return "\(Int((s.progress * 100).rounded()))%"
    case .complete: return "Done"; case .error: return "Error"; case .idle: return "Idle"; case .offline: return "Off"
    }
}
func shownProgress(_ s: Sim) -> Double {
    switch s.phase { case .printing, .paused, .error: return s.progress; case .complete: return 1; default: return 0 }
}

// MARK: shapes
/// Flush-top body with concave top fillets (grows out of the notch) and concentric bottom radii.
struct IslandShape: Shape {
    var fillet: CGFloat, radius: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path(); let f = fillet, R = radius, w = r.width, h = r.height
        p.move(to: CGPoint(x: 0, y: 0))
        p.addQuadCurve(to: CGPoint(x: f, y: f), control: CGPoint(x: f, y: 0))
        p.addLine(to: CGPoint(x: f, y: h - R))
        p.addArc(tangent1End: CGPoint(x: f, y: h), tangent2End: CGPoint(x: f + R, y: h), radius: R)
        p.addLine(to: CGPoint(x: w - f - R, y: h))
        p.addArc(tangent1End: CGPoint(x: w - f, y: h), tangent2End: CGPoint(x: w - f, y: h - R), radius: R)
        p.addLine(to: CGPoint(x: w - f, y: f))
        p.addQuadCurve(to: CGPoint(x: w, y: 0), control: CGPoint(x: w - f, y: 0))
        p.closeSubpath(); return p
    }
}
struct WingShape: Shape { // notch + wings: flat top, bottom radius 9
    func path(in r: CGRect) -> Path {
        var p = Path(); let R: CGFloat = 9, w = r.width, h = r.height
        p.move(to: .zero); p.addLine(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w, y: h - R))
        p.addArc(tangent1End: CGPoint(x: w, y: h), tangent2End: CGPoint(x: w - R, y: h), radius: R)
        p.addLine(to: CGPoint(x: R, y: h))
        p.addArc(tangent1End: CGPoint(x: 0, y: h), tangent2End: CGPoint(x: 0, y: h - R), radius: R)
        p.closeSubpath(); return p
    }
}
/// The light rim: runs down the left edge, along the bottom, up the right edge, inset into the black.
struct RimShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); let i: CGFloat = 1.6, R: CGFloat = 9 - i
        let l = i, rt = r.width - i, b = r.height - i
        p.move(to: CGPoint(x: l, y: 0)); p.addLine(to: CGPoint(x: l, y: b - R))
        p.addArc(tangent1End: CGPoint(x: l, y: b), tangent2End: CGPoint(x: l + R, y: b), radius: R)
        p.addLine(to: CGPoint(x: rt - R, y: b))
        p.addArc(tangent1End: CGPoint(x: rt, y: b), tangent2End: CGPoint(x: rt, y: b - R), radius: R)
        p.addLine(to: CGPoint(x: rt, y: 0)); return p
    }
}

// MARK: collapsed
struct Collapsed: View {
    var s: Sim, t: Double
    let wing: CGFloat = 36
    var W: CGFloat { NotchSpec.width + wing * 2 }
    var body: some View {
        let a = accent(s), p = shownProgress(s)
        // motion: head breath (4 s), a single sheen sweep every 7 s (1.4 s long); nothing when idle/offline
        let active = s.phase == .printing
        let breath = active ? 0.78 + 0.22 * (0.5 + 0.5 * sin(t * 2 * .pi / 4)) : 1.0
        let ph = (t.truncatingRemainder(dividingBy: 7)) / 1.4
        let sheenOn = active && ph < 1
        let sp = p * min(max(ph, 0), 1)
        let rim = RimShape()
        ZStack(alignment: .top) {
            WingShape().fill(LinearGradient(colors: [.black, Color(white: 0.055)], startPoint: .top, endPoint: .bottom))
            // glass lip: hairline highlight on the lower edge
            WingShape().stroke(LinearGradient(colors: [.white.opacity(0.0), .white.opacity(0.16)], startPoint: .top, endPoint: .bottom), lineWidth: 0.6)
            // track
            rim.stroke(Color.white.opacity(s.phase == .offline ? 0.10 : 0.17), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: s.phase == .offline ? [2, 3.5] : []))
            if p > 0 {
                rim.trim(from: 0, to: p).stroke(a.opacity(0.55), style: StrokeStyle(lineWidth: 4, lineCap: .round)).blur(radius: 2.5).opacity(breath)
                rim.trim(from: 0, to: p).stroke(a, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                rim.trim(from: max(0, p - 0.012), to: p).stroke(Color.white, style: StrokeStyle(lineWidth: 2.8, lineCap: .round)).opacity(breath)
                if sheenOn {
                    rim.trim(from: max(0, sp - 0.09), to: sp).stroke(Color.white.opacity(0.85 * sin(ph * .pi)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round)).blur(radius: 0.6)
                }
            }
            // left wing: glyph; right wing: tabular numeral
            HStack(spacing: 0) {
                Image(systemName: glyph(s)).font(.system(size: 12, weight: .semibold)).foregroundColor(a)
                    .frame(width: wing + 4, height: 30)
                Spacer(minLength: 0)
                Text(shortText(s)).font(.system(size: 11.5, weight: .semibold)).monospacedDigit().foregroundColor(.white.opacity(s.phase == .offline || s.phase == .idle ? 0.6 : 0.95))
                    .frame(width: wing + 8, height: 30, alignment: .center)
            }.frame(width: W, height: 32)
        }.frame(width: W, height: 32)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(word(s)), \(Int(s.progress * 100)) percent")
    }
}

// MARK: expanded
struct Chip: View {
    var icon: String, text: String
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10, weight: .semibold))
            Text(text).font(.system(size: 11, weight: .semibold)).monospacedDigit()
        }.foregroundColor(.white.opacity(0.95)).padding(.horizontal, 9).frame(height: 22)
        .background(Capsule().fill(.black.opacity(0.45))).overlay(Capsule().stroke(.white.opacity(0.14), lineWidth: 0.5))
    }
}

struct Expanded: View {
    var s: Sim, t: Double
    let W: CGFloat = 480, H: CGFloat = 416
    var body: some View {
        let a = accent(s), p = shownProgress(s)
        let live = s.cameraLive && s.phase != .offline
        ZStack(alignment: .top) {
            IslandShape(fillet: 10, radius: 34).fill(LinearGradient(colors: [.black, Color(white: 0.06)], startPoint: .top, endPoint: .bottom))
            IslandShape(fillet: 10, radius: 34).stroke(LinearGradient(colors: [.white.opacity(0), .white.opacity(0.18)], startPoint: .top, endPoint: .bottom), lineWidth: 0.7)
            // header flanking the notch
            HStack(spacing: 6) {
                Image(systemName: glyph(s)).font(.system(size: 11, weight: .semibold)).foregroundColor(a)
                Text(word(s)).font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
            }.frame(width: 140, height: 32, alignment: .leading).offset(x: -146)
            HStack {
                Spacer()
                Text("Layer \(s.layer) / \(s.totalLayers)").font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundColor(.white.opacity(0.6))
            }.frame(width: 140, height: 32).offset(x: 146)
            // camera hero (radius is concentric with the island: 34 - 14)
            ZStack(alignment: .topLeading) {
                if let im = s.camera {
                    Image(nsImage: im).resizable().aspectRatio(16 / 9, contentMode: .fill)
                        .frame(width: 452, height: 254).saturation(live ? 1 : 0).opacity(live ? 1 : 0.28)
                } else { Color(white: 0.12) }
                LinearGradient(colors: [.black.opacity(0.35), .clear, .clear, .black.opacity(0.4)], startPoint: .top, endPoint: .bottom)
                if live { // LIVE badge
                    HStack(spacing: 5) {
                        Circle().fill(Color(red: 1, green: 0.3, blue: 0.3)).frame(width: 6, height: 6)
                        Text("LIVE").font(.system(size: 10, weight: .bold)).tracking(0.8)
                    }.foregroundColor(.white).padding(.horizontal, 9).frame(height: 22)
                    .background(Capsule().fill(.black.opacity(0.45))).overlay(Capsule().stroke(.white.opacity(0.14), lineWidth: 0.5)).offset(x: 12, y: 12)
                } else {
                    Text("Camera offline").font(.system(size: 12, weight: .medium)).foregroundColor(.white.opacity(0.8)).frame(width: 452, height: 254)
                }
                HStack(spacing: 6) {
                    Chip(icon: "video.fill", text: "Cam 1")
                    Chip(icon: "chevron.left.chevron.right", text: "Switch")
                }.offset(x: 452 - 12 - 160, y: 254 - 12 - 22)
            }.frame(width: 452, height: 254)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.white.opacity(0.14), lineWidth: 0.6))
            .offset(y: 38)
            // numeral + time
            HStack(alignment: .firstTextBaseline) {
                Text(s.phase == .idle || s.phase == .offline ? "—" : "\(Int((s.progress * 100).rounded()))")
                    .font(.system(size: 44, weight: .thin)).monospacedDigit().foregroundColor(.white)
                + Text(s.phase == .idle || s.phase == .offline ? "" : "%").font(.system(size: 20, weight: .light)).foregroundColor(.white.opacity(0.6))
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(s.phase == .complete ? "Finished" : (s.phase == .printing || s.phase == .paused) ? "\(fmtDuration(s.remaining)) left" : word(s))
                        .font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundColor(.white)
                    Text("\(fmtDuration(s.elapsed)) elapsed").font(.system(size: 11)).monospacedDigit().foregroundColor(.white.opacity(0.55))
                }
            }.frame(width: 436).offset(y: 290)
            // machined slot
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.10)).frame(width: 436, height: 6)
                Capsule().stroke(Color.black.opacity(0.7), lineWidth: 0.6).frame(width: 436, height: 6)
                if p > 0 {
                    Capsule().fill(a.opacity(0.5)).frame(width: max(6, 436 * p), height: 6).blur(radius: 3)
                    Capsule().fill(LinearGradient(colors: [a.opacity(0.75), a], startPoint: .leading, endPoint: .trailing)).frame(width: max(6, 436 * p), height: 6)
                    Capsule().fill(.white).frame(width: 2.5, height: 6).offset(x: max(3, 436 * p) - 3)
                }
            }.offset(y: 362)
            // temps + file
            HStack(spacing: 18) {
                Label { Text("\(Int(s.nozzle))°").monospacedDigit() } icon: { Image(systemName: "flame") }
                Label { Text("\(Int(s.bed))°").monospacedDigit() } icon: { Image(systemName: "square.stack.3d.down.right") }
                Spacer()
                Label { Text(s.filename).lineLimit(1).truncationMode(.middle) } icon: { Image(systemName: "doc") }
            }.font(.system(size: 11.5, weight: .medium)).foregroundColor(.white.opacity(0.78)).frame(width: 436).offset(y: 380)
        }.frame(width: W, height: H, alignment: .top)
    }
}

let entry = DesignEntry(
    name: "Ive — Light Rim", designer: "Jony Ive lens",
    collapsed: { s, t in AnyView(Collapsed(s: s, t: t)) },
    expanded: { s, t in AnyView(Expanded(s: s, t: t)) })
MainActor.assumeIsolated { Harness.run(entry, outDir: FileManager.default.currentDirectoryPath + "/out") }
