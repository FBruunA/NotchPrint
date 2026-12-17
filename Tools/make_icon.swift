// Usage: swift Tools/make_icon.swift <outdir>   -> writes AppIcon.iconset + AppIcon.icns into <outdir>
import AppKit
import CoreGraphics

func render(size S: Int) -> Data {
    let s = CGFloat(S)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let u = s / 1024
    ctx.scaleBy(x: u, y: u)
    func C(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: cs, components: [r, g, b, a])! }

    // Icon body: 824pt squircle inset in 1024 canvas
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let path = CGPath(roundedRect: body, cornerWidth: 824 * 0.225, cornerHeight: 824 * 0.225, transform: nil)

    // Drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: C(0, 0, 0, 0.45))
    ctx.addPath(path); ctx.setFillColor(C(0.05, 0.06, 0.09)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    // background gradient
    let bg = CGGradient(colorsSpace: cs, colors: [C(0.13, 0.15, 0.21), C(0.03, 0.035, 0.06)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    // soft cyan glow from top
    let glow = CGGradient(colorsSpace: cs, colors: [C(0.1, 0.8, 1, 0.28), C(0.1, 0.8, 1, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 760), startRadius: 0, endCenter: CGPoint(x: 512, y: 760), endRadius: 460, options: [])

    // Notch silhouette (black pill hanging from the top edge)
    let nw: CGFloat = 400, nh: CGFloat = 150
    let notch = CGRect(x: 512 - nw / 2, y: 924 - nh, width: nw, height: nh + 60)
    let np = CGPath(roundedRect: notch, cornerWidth: 70, cornerHeight: 70, transform: nil)

    // Progress ring hugging the notch (track + 72% arc)
    let ringRect = notch.insetBy(dx: -34, dy: -34)
    let rp = CGPath(roundedRect: ringRect, cornerWidth: 104, cornerHeight: 104, transform: nil)
    ctx.saveGState()
    ctx.setLineWidth(26); ctx.setLineCap(.round)
    ctx.addPath(rp); ctx.setStrokeColor(C(1, 1, 1, 0.09)); ctx.strokePath()
    ctx.restoreGState()

    // Arc: build path along the ring from left-top going down and around the bottom to ~72%
    let arc = CGMutablePath()
    let rr = ringRect
    let r: CGFloat = 104
    // start at top-left, go counter-clockwise visually down left side, across bottom, up right side
    arc.move(to: CGPoint(x: rr.minX, y: rr.maxY - 40))
    arc.addLine(to: CGPoint(x: rr.minX, y: rr.minY + r))
    arc.addArc(center: CGPoint(x: rr.minX + r, y: rr.minY + r), radius: r, startAngle: .pi, endAngle: 1.5 * .pi, clockwise: false)
    arc.addLine(to: CGPoint(x: rr.maxX - r, y: rr.minY))
    arc.addArc(center: CGPoint(x: rr.maxX - r, y: rr.minY + r), radius: r, startAngle: 1.5 * .pi, endAngle: 2 * .pi, clockwise: false)
    arc.addLine(to: CGPoint(x: rr.maxX, y: rr.minY + r + 120))

    // glow pass
    ctx.saveGState()
    ctx.setLineWidth(26); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.setShadow(offset: .zero, blur: 40, color: C(0.1, 0.75, 1, 0.9))
    ctx.addPath(arc); ctx.setStrokeColor(C(0.1, 0.75, 1)); ctx.strokePath()
    ctx.restoreGState()
    // gradient pass (clip to stroked path)
    ctx.saveGState()
    ctx.addPath(arc); ctx.setLineWidth(26); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.replacePathWithStrokedPath(); ctx.clip()
    let rg = CGGradient(colorsSpace: cs, colors: [C(0.1, 0.95, 0.95), C(0.15, 0.55, 1), C(0.3, 0.3, 1)] as CFArray, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(rg, start: CGPoint(x: rr.minX, y: rr.maxY), end: CGPoint(x: rr.maxX, y: rr.minY), options: [])
    ctx.restoreGState()

    // Notch fill with subtle edge highlight
    ctx.addPath(np); ctx.setFillColor(C(0, 0, 0)); ctx.fillPath()
    ctx.saveGState()
    ctx.addPath(np); ctx.setLineWidth(3); ctx.setStrokeColor(C(1, 1, 1, 0.12)); ctx.strokePath()
    ctx.restoreGState()
    // camera lens dot
    let lens = CGRect(x: 512 - 22, y: 924 - nh + 64, width: 44, height: 44)
    let lg = CGGradient(colorsSpace: cs, colors: [C(0.2, 0.35, 0.6), C(0.02, 0.04, 0.1)] as CFArray, locations: [0, 1])!
    ctx.saveGState(); ctx.addEllipse(in: lens); ctx.clip()
    ctx.drawRadialGradient(lg, startCenter: CGPoint(x: 505, y: lens.midY + 8), startRadius: 0, endCenter: CGPoint(x: 512, y: lens.midY), endRadius: 24, options: [])
    ctx.restoreGState()
    ctx.setStrokeColor(C(0.3, 0.8, 1, 0.5)); ctx.setLineWidth(2); ctx.strokeEllipse(in: lens)

    // glass top highlight
    let hl = CGGradient(colorsSpace: cs, colors: [C(1, 1, 1, 0.10), C(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(hl, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 600), options: [])
    ctx.restoreGState()

    // rim
    ctx.addPath(path); ctx.setLineWidth(3); ctx.setStrokeColor(C(1, 1, 1, 0.14)); ctx.strokePath()

    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let set = out.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(size: base).write(to: set.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(size: base * 2).write(to: set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try render(size: 1024).write(to: out.appendingPathComponent("AppIcon-1024.png"))
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", out.appendingPathComponent("AppIcon.icns").path]
try p.run(); p.waitUntilExit()
exit(p.terminationStatus)
