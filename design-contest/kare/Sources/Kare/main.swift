import SwiftUI
import AppKit
import ContestKit

// MARK: palette (one hue per state, but every state ALSO has its own face + word)
func hue(_ p: SimPhase) -> Color {
    switch p {
    case .idle: return Color(white: 0.72)
    case .printing: return Color(red: 0.42, green: 0.95, blue: 0.78)
    case .paused: return Color(red: 1.0, green: 0.78, blue: 0.25)
    case .complete: return Color(red: 0.55, green: 0.95, blue: 0.40)
    case .error: return Color(red: 1.0, green: 0.42, blue: 0.36)
    case .offline: return Color(white: 0.5)
    }
}
func word(_ s: Sim) -> String {
    switch s.phase {
    case .idle: return "IDLE"; case .printing: return "PRINTING"; case .paused: return "PAUSED"
    case .complete: return "DONE"; case .error: return "ERROR"; case .offline: return "OFFLINE"
    }
}
func pct(_ s: Sim) -> String { "\(Int((s.progress * 100).rounded()))%" }
let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

// MARK: the character — a 16x12 pixel printer with a face (Susan Kare's Happy Mac, reborn)
typealias PX = (x: Int, y: Int)
func facePixels(_ p: SimPhase, blink: Bool) -> [PX] {
    switch p {
    case .idle: return [(4,4),(5,4),(10,4),(11,4)]
    case .printing:
        let eyes: [PX] = blink ? [(4,4),(5,4),(10,4),(11,4)] : [(4,3),(5,3),(4,4),(5,4),(10,3),(11,3),(10,4),(11,4)]
        return eyes + [(5,6),(10,6),(6,7),(7,7),(8,7),(9,7)]
    case .paused: return [(5,3),(5,4),(5,5),(10,3),(10,4),(10,5),(6,7),(7,7),(8,7),(9,7)]
    case .complete: return [(4,4),(5,3),(6,4),(9,4),(10,3),(11,4),(4,6),(11,6),(5,7),(6,7),(7,7),(8,7),(9,7),(10,7)]
    case .error: return [(4,3),(6,3),(5,4),(4,5),(6,5),(9,3),(11,3),(10,4),(9,5),(11,5),(5,7),(7,7),(9,7),(6,6),(8,6)]
    case .offline: return [(4,4),(5,4),(10,4),(11,4),(7,7),(8,7)]
    }
}
func boxPixels(_ p: SimPhase) -> [PX] {
    var o = [PX]()
    for x in 2...13 { o.append((x, 0)); o.append((x, 9)) }
    for y in 1...8 { o.append((1, y)); o.append((14, y)) }
    if p == .offline { o = o.filter { ($0.x + $0.y) % 2 == 0 } }      // dashed = disconnected
    o += [(7,10),(8,10)]                                              // nozzle
    for x in 2...13 where p != .offline { o.append((x, 11)) }        // bed
    if p == .error { o += [(14,-1),(15,-2)] }                         // the little bomb spark
    return o
}
struct Face: View {
    var phase: SimPhase; var u: CGFloat; var t: Double
    var body: some View {
        let blink = phase == .printing && !reduceMotion && t.truncatingRemainder(dividingBy: 3) > 2.1 && t.truncatingRemainder(dividingBy: 3) < 2.3
        Canvas { c, _ in
            let oy: CGFloat = 2 * u
            for q in boxPixels(phase) { c.fill(Path(CGRect(x: CGFloat(q.x) * u, y: oy + CGFloat(q.y) * u, width: u, height: u)), with: .color(phase == .offline ? Color(white: 0.55) : Color(white: 0.95))) }
            for q in facePixels(phase, blink: blink) { c.fill(Path(CGRect(x: CGFloat(q.x) * u, y: oy + CGFloat(q.y) * u, width: u, height: u)), with: .color(hue(phase))) }
        }.frame(width: 16 * u, height: 14 * u)
    }
}

// MARK: chunky Mac-style progress bar
struct Chunks: View {
    var s: Sim; var w: CGFloat; var h: CGFloat; var n: Int; var t: Double
    var body: some View {
        Canvas { c, _ in
            let pitch = w / CGFloat(n), cw = pitch - 1.5
            let col = hue(s.phase)
            let fill = s.phase == .complete ? 1.0 : (s.phase == .idle || s.phase == .offline ? 0 : s.progress)
            let lead = min(n - 1, Int(fill * Double(n)))
            let on = reduceMotion || Int(t) % 2 == 0
            for i in 0..<n {
                let r = CGRect(x: (CGFloat(i) * pitch).rounded(), y: 0, width: cw.rounded(), height: h)
                let f = fill * Double(n) - Double(i)
                if f >= 1 { c.fill(Path(r), with: .color(col)) }
                else if f > 0 {
                    c.fill(Path(r), with: .color(Color.white.opacity(0.22)))
                    var rr = r; rr.size.width = max(1, r.width * CGFloat(f))
                    c.fill(Path(rr), with: .color(s.phase == .printing && !on ? col.opacity(0.6) : col))
                } else if s.phase == .offline {
                    c.fill(Path(CGRect(x: r.minX, y: r.midY - 0.5, width: r.width, height: 1)), with: .color(Color.white.opacity(0.35)))
                } else { c.fill(Path(r), with: .color(Color.white.opacity(s.phase == .idle ? 0.14 : 0.22))) }
                _ = lead
            }
        }.frame(width: w, height: h)
    }
}

struct BottomRounded: Shape {
    var r: CGFloat; var leftR: CGFloat = -1; var rightR: CGFloat = -1
    func path(in rect: CGRect) -> Path {
        let l = leftR < 0 ? r : leftR, rr = rightR < 0 ? r : rightR
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - rr))
        p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX - rr, y: rect.maxY), radius: rr)
        p.addLine(to: CGPoint(x: rect.minX + l, y: rect.maxY))
        p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY - l), radius: l)
        p.closeSubpath(); return p
    }
}

func mono(_ size: CGFloat, _ w: Font.Weight = .bold) -> Font { .system(size: size, weight: w, design: .monospaced).monospacedDigit() }

// MARK: collapsed — wings + drawer
func collapsedView(_ s: Sim, _ t: Double) -> AnyView {
    let nl = (NotchSpec.collapsedCanvas.width - NotchSpec.width) / 2
    let nr = nl + NotchSpec.width
    let lw: CGFloat = 40, rw: CGFloat = 56
    let showDrawer = true
    let rightText: String = s.phase == .printing || s.phase == .paused ? pct(s) : word(s).capitalized
    return AnyView(
        ZStack(alignment: .topLeading) {
            // left wing (face)
            BottomRounded(r: 9, leftR: 9, rightR: 0).fill(Color.black).frame(width: lw + 10, height: 32).offset(x: nl - lw, y: 0)
            Face(phase: s.phase, u: 1.5, t: t).frame(width: 24, height: 21).offset(x: nl - lw + 9, y: 4.5)
            // right wing (number / word)
            BottomRounded(r: 9, leftR: 0, rightR: 9).fill(Color.black).frame(width: rw + 10, height: 32).offset(x: nr - 10, y: 0)
            Text(rightText).font(mono(s.phase == .printing || s.phase == .paused ? 13 : 11)).foregroundColor(hue(s.phase) )
                .frame(width: rw - 4, height: 32, alignment: .leading).offset(x: nr + 4, y: 0).minimumScaleFactor(0.8)
            if s.phase == .paused { Text("‖").font(mono(9)).foregroundColor(hue(.paused)).offset(x: nr + 36, y: 0).frame(height: 32) }
            // drawer under the notch = the build plate
            if showDrawer {
                BottomRounded(r: 5).fill(Color.black).frame(width: NotchSpec.width, height: 16).offset(x: nl, y: 26)
                Chunks(s: s, w: 163, h: 4, n: 24, t: t).offset(x: nl + 8, y: 34)
            }
        }.frame(width: 520, height: 140, alignment: .topLeading)
    )
}

// MARK: expanded
func expandedView(_ s: Sim, _ t: Double) -> AnyView {
    let W: CGFloat = 460, H: CGFloat = 406
    let cw: CGFloat = 420, ch: CGFloat = cw * 9 / 16
    let col = hue(s.phase)
    let live = s.cameraLive && s.camera != nil
    func stat(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundColor(.white.opacity(0.5))
            Text(v).font(mono(14, .semibold)).foregroundColor(.white)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    let layerS = "\(s.layer)/\(s.totalLayers)"
    let noz = s.nozzleTarget > 0 ? "\(Int(s.nozzle))/\(Int(s.nozzleTarget))°" : "\(Int(s.nozzle))°"
    let bed = s.bedTarget > 0 ? "\(Int(s.bed))/\(Int(s.bedTarget))°" : "\(Int(s.bed))°"
    let left: String = (s.phase == .printing || s.phase == .paused || s.phase == .error) ? fmtDuration(s.remaining) : "–"
    return AnyView(
        ZStack(alignment: .top) {
            BottomRounded(r: 26).fill(Color.black).frame(width: W, height: H)
                .overlay(BottomRounded(r: 26).stroke(Color.white.opacity(0.10), lineWidth: 1))
            VStack(spacing: 0) {
                // top row flanks the physical notch
                HStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Face(phase: s.phase, u: 1.5, t: t)
                        Text(word(s)).font(mono(12)).foregroundColor(col)
                    }.frame(width: (W - NotchSpec.width) / 2 - 12, alignment: .leading).padding(.leading, 22 - 6)
                    Spacer().frame(width: NotchSpec.width)
                    HStack(spacing: 8) {
                        Spacer()
                        Text(pct(s)).font(mono(16)).foregroundColor(.white)
                    }.frame(width: (W - NotchSpec.width) / 2 - 12).padding(.trailing, 6)
                }.frame(height: 32).padding(.top, 3)
                // camera in a classic Mac window
                VStack(spacing: 0) {
                    ZStack {
                        Color.white
                        Canvas { c, sz in
                            var y: CGFloat = 4
                            while y < sz.height - 3 { c.fill(Path(CGRect(x: 0, y: y, width: sz.width, height: 1)), with: .color(.black)); y += 3 }
                        }
                        HStack(spacing: 0) {
                            Rectangle().stroke(Color.black, lineWidth: 1.5).background(Color.white).frame(width: 10, height: 10).padding(.leading, 8)
                            Spacer()
                            Text(live ? "LIVE" : "NO SIGNAL").font(.system(size: 9, weight: .heavy, design: .monospaced)).foregroundColor(.black)
                                .padding(.horizontal, 6).padding(.vertical, 1).background(Color.white).padding(.trailing, 8)
                        }
                        Text(" Camera 1 · Snapmaker U1 ").font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundColor(.black).background(Color.white)
                    }.frame(width: cw, height: 18)
                    ZStack {
                        Color(white: 0.06)
                        if live, let im = s.camera { Image(nsImage: im).resizable().scaledToFill().frame(width: cw, height: ch).clipped() }
                        else {
                            VStack(spacing: 10) { Face(phase: .offline, u: 5, t: t); Text("Printer is napping").font(mono(12)).foregroundColor(.white.opacity(0.6)) }
                        }
                    }.frame(width: cw, height: ch)
                }
                .overlay(Rectangle().stroke(Color.white, lineWidth: 1.5))
                .clipShape(RoundedRectangle(cornerRadius: 6)).padding(.top, 8)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white, lineWidth: 1.5).padding(.top, 8))
                // progress
                Chunks(s: s, w: cw, h: 10, n: 42, t: t).padding(.top, 14)
                // stats
                HStack(spacing: 8) {
                    stat("TIME LEFT", left); stat("LAYER", s.phase == .idle || s.phase == .offline ? "–" : layerS); stat("NOZZLE", noz); stat("BED", bed)
                }.frame(width: cw).padding(.top, 14)
                // file row
                HStack(spacing: 6) {
                    Image(systemName: "doc.text").font(.system(size: 11)).foregroundColor(.white.opacity(0.6))
                    Text(s.phase == .idle || s.phase == .offline ? "No job" : s.filename).font(mono(11, .regular)).foregroundColor(.white.opacity(0.75)).lineLimit(1)
                    Spacer()
                    HStack(spacing: 4) { Text("Cam 1").font(mono(11, .regular)); Image(systemName: "chevron.up.chevron.down").font(.system(size: 8)) }.foregroundColor(.white.opacity(0.7))
                }.frame(width: cw).padding(.top, 12)
                Spacer(minLength: 0)
            }.frame(width: W, height: H)
        }.frame(width: 520, height: 420, alignment: .top)
    )
}

MainActor.assumeIsolated {
    let e = DesignEntry(name: "Kare — Happy Printer", designer: "Susan Kare", collapsed: collapsedView, expanded: expandedView)
    Harness.run(e, outDir: FileManager.default.currentDirectoryPath + "/out")
}
