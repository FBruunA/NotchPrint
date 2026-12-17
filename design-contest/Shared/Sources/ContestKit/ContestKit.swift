import SwiftUI
import AppKit

public enum SimPhase: String, CaseIterable { case idle, printing, paused, complete, error, offline }

/// Everything a design may show. progress is 0...1.
public struct Sim {
    public var name: String
    public var phase: SimPhase
    public var progress: Double
    public var remaining: TimeInterval      // seconds
    public var elapsed: TimeInterval
    public var filename: String
    public var layer: Int
    public var totalLayers: Int
    public var nozzle: Double, nozzleTarget: Double
    public var bed: Double, bedTarget: Double
    public var cameraLive: Bool
    public var camera: NSImage?             // 16:9 frame from the real printer
    /// Recent nozzle temps (oldest first) for sparklines etc.
    public var nozzleHistory: [Double]

    public static let cameraImage: NSImage? = {
        guard let u = Bundle.module.url(forResource: "camera", withExtension: "jpg") else { return nil }
        return NSImage(contentsOf: u)
    }()

    static func make(_ name: String, _ p: SimPhase, _ prog: Double, rem: TimeInterval = 0, file: String = "iPhone12_backplate_PETG.gcode") -> Sim {
        var hist = [Double]()
        for i in 0..<40 {
            let x = Double(i)
            let rise: Double = 30.0 * exp(-x / 6.0)
            let wob: Double = sin(x / 2.0) * 0.8
            hist.append(255.0 - rise + wob)
        }
        let hot = (p == .printing || p == .paused)
        let noz: Double = hot ? 255 : 34
        let nozT: Double = hot ? 255 : 0
        let bd: Double = hot ? 70 : 31
        let bdT: Double = hot ? 70 : 0
        return Sim(name: name, phase: p, progress: prog, remaining: rem, elapsed: prog * 3120, filename: file,
                   layer: Int(prog * 90), totalLayers: 90, nozzle: noz, nozzleTarget: nozT, bed: bd, bedTarget: bdT,
                   cameraLive: p != .offline, camera: cameraImage, nozzleHistory: hist)
    }

    /// The fixed state matrix every design must handle.
    public static let cases: [Sim] = [
        make("idle", .idle, 0),
        make("printing-08", .printing, 0.08, rem: 2870),
        make("printing-42", .printing, 0.42, rem: 1810),
        make("printing-87", .printing, 0.87, rem: 405),
        make("paused-55", .paused, 0.55, rem: 1400),
        make("complete", .complete, 1),
        make("error", .error, 0.63, rem: 0),
        make("offline", .offline, 0),
    ]
    public static func printing(_ p: Double) -> Sim { make("printing", .printing, p, rem: (1 - p) * 3120) }
}

public func fmtDuration(_ s: TimeInterval) -> String {
    let t = Int(max(0, s).rounded())
    if t < 60 { return "\(t)s" }
    if t < 3600 { return "\(t / 60)m" }
    return "\(t / 3600)h \(String(format: "%02d", (t % 3600) / 60))m"
}

/// Real hardware: MacBook notch is 179 x 32 pt, bottom corner radius ~9, flush with the top screen edge.
public enum NotchSpec {
    public static let width: CGFloat = 179
    public static let height: CGFloat = 32
    public static let bottomRadius: CGFloat = 9
    /// Canvas the app gives a design (top-centred on the notch, top edge = screen top).
    public static let collapsedCanvas = CGSize(width: 520, height: 140)
    public static let expandedCanvas = CGSize(width: 520, height: 420)   // island must fit in 480x420
}

public struct DesignEntry {
    public var name: String
    public var designer: String
    /// View drawn OVER the hardware notch. t = seconds since start, drives all motion (no @State timers).
    public var collapsed: (Sim, Double) -> AnyView
    /// The expanded island (top edge flush with screen top, horizontally centred). It must show the live camera frame.
    public var expanded: (Sim, Double) -> AnyView
    public init(name: String, designer: String, collapsed: @escaping (Sim, Double) -> AnyView, expanded: @escaping (Sim, Double) -> AnyView) {
        self.name = name; self.designer = designer; self.collapsed = collapsed; self.expanded = expanded
    }
}

// MARK: - Scene (menu bar + wallpaper + the physical notch)
struct NotchHardware: View {
    var body: some View {
        Path { p in
            let w = NotchSpec.width, h = NotchSpec.height, r = NotchSpec.bottomRadius
            p.move(to: .zero); p.addLine(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w, y: h - r))
            p.addArc(tangent1End: CGPoint(x: w, y: h), tangent2End: CGPoint(x: w - r, y: h), radius: r)
            p.addLine(to: CGPoint(x: r, y: h))
            p.addArc(tangent1End: CGPoint(x: 0, y: h), tangent2End: CGPoint(x: 0, y: h - r), radius: r)
            p.closeSubpath()
        }.fill(Color.black).frame(width: NotchSpec.width, height: NotchSpec.height)
    }
}

public enum Backdrop: String, CaseIterable { case dark, light, colorful }

struct SceneView<Content: View>: View {
    var backdrop: Backdrop
    var size: CGSize
    @ViewBuilder var content: () -> Content
    var body: some View {
        ZStack(alignment: .top) {
            // wallpaper
            Group {
                switch backdrop {
                case .dark: LinearGradient(colors: [Color(red: 0.07, green: 0.08, blue: 0.12), Color(red: 0.14, green: 0.12, blue: 0.22)], startPoint: .top, endPoint: .bottom)
                case .light: LinearGradient(colors: [Color(red: 0.93, green: 0.94, blue: 0.97), Color(red: 0.78, green: 0.85, blue: 0.95)], startPoint: .top, endPoint: .bottom)
                case .colorful: LinearGradient(colors: [Color(red: 0.95, green: 0.45, blue: 0.2), Color(red: 0.55, green: 0.2, blue: 0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            // fake app window under the menu bar
            RoundedRectangle(cornerRadius: 10).fill(backdrop == .light ? Color.white.opacity(0.9) : Color.black.opacity(0.35))
                .frame(width: size.width - 60, height: size.height - 90).padding(.top, 62)
            // menu bar
            HStack(spacing: 14) {
                Text("").frame(width: 4)
                Image(systemName: "applelogo"); Text("Finder").fontWeight(.bold); Text("File"); Text("Edit"); Text("View")
                Spacer()
                Image(systemName: "wifi"); Image(systemName: "battery.75"); Text("Thu 21:10")
            }
            .font(.system(size: 12.5)).foregroundColor(backdrop == .light ? .black.opacity(0.85) : .white.opacity(0.9))
            .padding(.horizontal, 10)
            .frame(width: size.width, height: NotchSpec.height)
            .background((backdrop == .light ? Color.white.opacity(0.55) : Color.black.opacity(0.35)))
            .frame(maxHeight: .infinity, alignment: .top)
            NotchHardware()
            content()
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipped()
    }
}

// MARK: - Rendering
@MainActor
public enum Harness {
    static func png<V: View>(_ v: V, to path: String) {
        let r = ImageRenderer(content: v)
        r.scale = 2
        guard let cg = r.cgImage else { print("render failed: \(path)"); return }
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// Renders every required image into `outDir` (collapsed matrix, expanded matrix, storyboard, motion strip).
    public static func run(_ d: DesignEntry, outDir: String) {
        _ = NSApplication.shared
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        let cs = NotchSpec.collapsedCanvas, es = NotchSpec.expandedCanvas
        func collapsedScene(_ s: Sim, _ b: Backdrop, _ t: Double) -> some View {
            SceneView(backdrop: b, size: cs) { d.collapsed(s, t).frame(width: cs.width, height: cs.height, alignment: .top) }
        }
        func expandedScene(_ s: Sim, _ b: Backdrop, _ t: Double) -> some View {
            SceneView(backdrop: b, size: es) { d.expanded(s, t).frame(width: es.width, height: es.height, alignment: .top) }
        }
        for s in Sim.cases {
            png(collapsedScene(s, .dark, 0.3), to: "\(outDir)/collapsed_\(s.name)_dark.png")
        }
        for s in [Sim.cases[2], Sim.cases[5], Sim.cases[7]] {
            png(collapsedScene(s, .light, 0.3), to: "\(outDir)/collapsed_\(s.name)_light.png")
            png(collapsedScene(s, .colorful, 0.3), to: "\(outDir)/collapsed_\(s.name)_colorful.png")
        }
        for s in [Sim.cases[0], Sim.cases[2], Sim.cases[4], Sim.cases[5], Sim.cases[6], Sim.cases[7]] {
            png(expandedScene(s, .dark, 0.3), to: "\(outDir)/expanded_\(s.name).png")
        }
        // storyboard: a whole print in 6 steps (collapsed)
        for (i, p) in [0.03, 0.2, 0.45, 0.7, 0.92, 1.0].enumerated() {
            let s = p >= 1 ? Sim.cases[5] : Sim.printing(p)
            png(collapsedScene(s, .dark, 0.3), to: "\(outDir)/story_\(i)_\(Int(p * 100)).png")
        }
        // motion strip: the same state at 6 moments (shows the idle/active animation)
        for i in 0..<6 {
            png(collapsedScene(Sim.cases[2], .dark, Double(i) * 0.55), to: "\(outDir)/motion_\(i).png")
        }
        sheet(d, outDir: outDir)
        print("rendered into \(outDir)")
    }

    static func sheet(_ d: DesignEntry, outDir: String) {
        func img(_ f: String) -> NSImage? { NSImage(contentsOfFile: "\(outDir)/\(f)") }
        func grid(_ title: String, _ files: [String], cols: Int = 3) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13, weight: .bold)).foregroundColor(.white.opacity(0.7))
                VStack(spacing: 6) {
                    ForEach(0..<((files.count + cols - 1) / cols), id: \.self) { r in
                        HStack(spacing: 6) {
                            ForEach(0..<cols, id: \.self) { c in
                                let i = r * cols + c
                                if i < files.count, let im = img(files[i]) { Image(nsImage: im).resizable().frame(width: im.size.width / 2, height: im.size.height / 2) }
                                else { Color.clear.frame(width: 520, height: 10) }
                            }
                        }
                    }
                }
            }
        }
        let names = Sim.cases.map { $0.name }
        let v = VStack(alignment: .leading, spacing: 14) {
            Text("\(d.name) — \(d.designer)").font(.system(size: 22, weight: .heavy)).foregroundColor(.white)
            grid("COLLAPSED · all 8 states (dark)", names.map { "collapsed_\($0)_dark.png" })
            grid("STORYBOARD · a whole print", (0..<6).map { i in ["3", "20", "45", "70", "92", "100"][i] }.enumerated().map { "story_\($0.offset)_\($0.element).png" })
            grid("MOTION · 6 moments", (0..<6).map { "motion_\($0).png" })
            grid("LIGHT + COLOURFUL WALLPAPER", ["printing-42", "complete", "offline"].flatMap { ["collapsed_\($0)_light.png", "collapsed_\($0)_colorful.png"] })
            grid("EXPANDED", ["idle", "printing-42", "paused-55", "complete", "error", "offline"].map { "expanded_\($0).png" })
        }.padding(20).frame(width: 520 * 3 + 6 * 2 + 40, alignment: .leading).background(Color(white: 0.1))
        png(v, to: "\(outDir)/sheet.png")
    }
}
