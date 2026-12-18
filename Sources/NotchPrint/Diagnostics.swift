import AppKit
import Darwin
import NotchCore

func rssMB() -> Double {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count) }
    }
    return kr == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : 0
}
func cpuSeconds() -> Double {
    var u = rusage(); getrusage(RUSAGE_SELF, &u)
    return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
}
func percentile(_ a: [Double], _ p: Double) -> Double {
    guard !a.isEmpty else { return 0 }
    let s = a.sorted()
    return s[min(s.count - 1, Int((Double(s.count - 1) * p).rounded()))]
}

extension AppController {
    func runStress(cycles n: Int) {
        let rss0 = rssMB()
        let cpu0 = cpuSeconds()
        var done = 0
        func step() {
            if done >= n { finish(); return }
            panelCtl.setExpanded(true)
            DispatchQueue.main.asyncAfter(deadline: .now() + Double.random(in: 0.06...0.4)) { [self] in
                panelCtl.setExpanded(false)
                done += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + Double.random(in: 0.06...0.4)) { step() }
            }
        }
        func finish() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
                let s = renderer.samples
                let c = renderer.counters
                let st = client.stats
                let obj: [String: Any] = [
                    "cycles": n, "latencySamples": s.count,
                    "hoverLatencyMs": ["p50": percentile(s, 0.5), "p95": percentile(s, 0.95), "p99": percentile(s, 0.99), "max": s.max() ?? 0],
                    "rssMBStart": rss0, "rssMBEnd": rssMB(), "cpuSeconds": cpuSeconds() - cpu0,
                    "framesDecoded": c.decoded, "skippedDecodes": c.skipped, "decodeFailures": c.failures,
                    "clientStats": ["frames": st.frames, "bytes": st.bytes, "reconnects": st.reconnects, "parseErrors": st.parseErrors,
                                    "skippedFrames": st.skippedFrames, "maxFrameGap": st.maxFrameGap],
                ]
                if let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]), let str = String(data: d, encoding: .utf8) { print(str) }
                fflush(stdout)
                exit(0)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { step() }
    }

    func runSnapshot(path: String, collapsed: Bool) {
        DispatchQueue.main.asyncAfter(deadline: .now() + (collapsed ? 4 : 1.5)) { [self] in
            if !collapsed { panelCtl.setExpanded(true) }
            let start = Date()
            func poll() {
                let ready = collapsed ? Date().timeIntervalSince(start) > 2.5 : (renderer.hasPresented && Date().timeIntervalSince(start) > 1.0)
                if ready || Date().timeIntervalSince(start) > 10 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in capture(path: path, collapsed: collapsed); exit(0) }
                } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { poll() } }
            }
            poll()
        }
    }

    private func capture(path: String, collapsed: Bool) {
        let raw = NSTemporaryDirectory() + "notch_raw_\(getpid()).png"
        var img: CGImage?
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-l\(panelCtl.panel.windowNumber)", "-x", "-o", raw]
        try? p.run(); p.waitUntilExit()
        if p.terminationStatus == 0, let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: raw) as CFURL, nil),
           let i = CGImageSourceCreateImageAtIndex(src, 0, nil) { img = i }
        if img == nil {
            // fallback: cacheDisplay + composite camera frame
            let hv = panelCtl.hostingView
            if let rep = hv.bitmapImageRepForCachingDisplay(in: hv.bounds) {
                hv.cacheDisplay(in: hv.bounds, to: rep)
                img = rep.cgImage
            }
        }
        guard let base = img else { FileHandle.standardError.write(Data("snapshot failed\n".utf8)); return }
        let scale = CGFloat(base.width) / Layout.panelW
        let g = model.geometry
        let outH = collapsed ? 90 : Layout.panelH
        let W = Int(Layout.panelW * scale), H = Int(outH * scale)
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(CGColor(red: 0.42, green: 0.45, blue: 0.5, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        // notch hardware
        let nw = g.notchW * scale, nh = g.notchH * scale, nx = (CGFloat(W) - nw) / 2
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.addPath(CGPath(roundedRect: CGRect(x: nx, y: CGFloat(H) - nh, width: nw, height: nh), cornerWidth: 9 * scale, cornerHeight: 9 * scale, transform: nil))
        ctx.fillPath()
        ctx.draw(base, in: CGRect(x: 0, y: CGFloat(H) - base.height.cg, width: base.width.cg, height: base.height.cg))
        if let out = ctx.makeImage() {
            let rep = NSBitmapImageRep(cgImage: out)
            if let d = rep.representation(using: .png, properties: [:]) { try? d.write(to: URL(fileURLWithPath: path)) }
        }
        try? FileManager.default.removeItem(atPath: raw)
    }
}
private extension Int { var cg: CGFloat { CGFloat(self) } }
