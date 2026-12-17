import Foundation

public enum PrinterAPI {
    public enum APIError: Error { case malformed, http(Int) }

    static func num(_ x: Any?) -> Double? { (x as? NSNumber)?.doubleValue }

    public static let statusQuery =
        "printer/objects/query?print_stats&virtual_sdcard&display_status&heater_bed&extruder&extruder1&extruder2&extruder3"

    public static func parseStatus(_ data: Data, meta: FileMeta?) throws -> PrinterState {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [String: Any],
              let st = result["status"] as? [String: Any] else { throw APIError.malformed }
        var s = PrinterState()
        let ps = st["print_stats"] as? [String: Any] ?? [:]
        let sd = st["virtual_sdcard"] as? [String: Any] ?? [:]
        switch (ps["state"] as? String) ?? "" {
        case "printing": s.phase = .printing
        case "paused": s.phase = .paused
        case "complete": s.phase = .complete
        case "cancelled": s.phase = .cancelled
        case "error": s.phase = .error
        default: s.phase = .idle
        }
        s.filename = (ps["filename"] as? String) ?? ""
        s.message = (ps["message"] as? String) ?? ""
        s.elapsed = num(ps["print_duration"]) ?? 0
        // Match the printer's own touchscreen: progress is the G-code byte position within the file's
        // print section (gcode_start_byte...gcode_end_byte from the file metadata), and the time left is the
        // slicer's estimate scaled by what remains. (display_status.progress is a different, time-weighted
        // number and disagrees with the screen; so does the raw file_position / file_size.)
        var p = num(sd["progress"]) ?? 0
        if let m = meta, let a = m.startByte, let b = m.endByte, b > a, let pos = num(sd["file_position"]) {
            p = (pos - Double(a)) / Double(b - a)
        }
        let timeWeighted = true
        s.progress = min(1, max(0, p.isFinite ? p : 0))
        if s.phase == .complete { s.progress = 1 }
        if s.phase == .idle { s.progress = 0 }
        if let info = ps["info"] as? [String: Any] {
            if let c = num(info["current_layer"]) { s.layer = Int(c) }
            if let t = num(info["total_layer"]) { s.totalLayers = Int(t) }
        }
        if (s.totalLayers ?? 0) == 0 { s.totalLayers = meta?.layerCount }
        if s.isActiveJob {
            if timeWeighted, let est = meta?.estimatedTime, est > 0 {
                s.remaining = max(0, est * (1 - s.progress))          // same model as the printer screen
            } else if s.progress >= 0.03 && s.elapsed > 5 {
                s.remaining = s.elapsed * (1 - s.progress) / s.progress
            } else if let est = meta?.estimatedTime { s.remaining = max(0, est - s.elapsed) }
        }
        // hottest nozzle (by target, then temperature)
        var best: (t: Double, tg: Double)?
        for k in ["extruder", "extruder1", "extruder2", "extruder3"] {
            guard let e = st[k] as? [String: Any], let t = num(e["temperature"]) else { continue }
            let tg = num(e["target"]) ?? 0
            if best == nil || (tg, t) > (best!.tg, best!.t) { best = (t, tg) }
        }
        s.nozzle = best?.t; s.nozzleTarget = best?.tg
        if let b = st["heater_bed"] as? [String: Any] { s.bed = num(b["temperature"]); s.bedTarget = num(b["target"]) }
        return s
    }

    public static func parseMeta(_ data: Data) -> FileMeta? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let r = root["result"] as? [String: Any] else { return nil }
        return FileMeta(estimatedTime: num(r["estimated_time"]),
                        startByte: num(r["gcode_start_byte"]).map(Int.init),
                        endByte: num(r["gcode_end_byte"]).map(Int.init),
                        layerCount: num(r["layer_count"]).map(Int.init))
    }

    public static func parseWebcams(_ data: Data) -> [Webcam] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let r = root["result"] as? [String: Any],
              let list = r["webcams"] as? [[String: Any]] else { return [] }
        var out = [Webcam]()
        for w in list {
            guard (w["enabled"] as? Bool) ?? true,
                  let snap = w["snapshot_url"] as? String, snap.hasSuffix("snapshot.jpg"),
                  (w["service"] as? String) != "iframe" else { continue }
            let path = String(snap.dropLast("snapshot.jpg".count))
            let raw = (w["name"] as? String) ?? "Camera"
            let name = raw.count <= 4 && raw.lowercased() == "usb" ? "USB" : raw.prefix(1).uppercased() + raw.dropFirst()
            out.append(Webcam(name: name, path: path.hasPrefix("/") ? path : "/" + path))
        }
        return out
    }
}

/// Polls Moonraker. Robust to timeouts, 5xx, garbage JSON; never throws to callers.
public final class PrinterMonitor: @unchecked Sendable {
    public struct Stats: Sendable { public var polls = 0, failures = 0, maxConsecutiveFailures = 0, parseFailures = 0 }
    public private(set) var base: URL
    /// Called from a background context.
    public var onState: (@Sendable (PrinterState) -> Void)?
    public var onWebcams: (@Sendable ([Webcam]) -> Void)?

    private let session: URLSession
    private var task: Task<Void, Never>?
    private let lock = NSLock()
    private var metaCache: [String: FileMeta] = [:]
    private var metaTries: [String: Int] = [:]
    private var _stats = Stats()
    private var wake: CheckedContinuation<Void, Never>?
    public var stats: Stats { lock.lock(); defer { lock.unlock() }; return _stats }
    public var activeInterval: TimeInterval = 1.0
    public var idleInterval: TimeInterval = 2.0

    public init(base: URL) {
        self.base = base
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 2.5
        cfg.timeoutIntervalForResource = 4
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        cfg.waitsForConnectivity = false
        cfg.httpMaximumConnectionsPerHost = 2
        cfg.connectionProxyDictionary = [:]
        session = URLSession(configuration: cfg)
    }

    public func start() {
        lock.lock(); defer { lock.unlock() }
        guard task == nil else { return }
        task = Task.detached { [weak self] in await self?.run() }
    }
    public func stop() {
        lock.lock(); let t = task; task = nil; lock.unlock()
        t?.cancel()
    }
    public func setBase(_ url: URL) {
        stop()
        lock.lock(); base = url; metaCache = [:]; metaTries = [:]; lock.unlock()
        start()
    }
    private func metaLookup(_ f: String) -> (FileMeta?, Int) { lock.lock(); defer { lock.unlock() }; return (metaCache[f], metaTries[f] ?? 0) }
    private func noteMetaTry(_ f: String, _ n: Int) { lock.lock(); metaTries[f] = n; lock.unlock() }
    private func storeMeta(_ f: String, _ m: FileMeta) { lock.lock(); metaCache[f] = m; lock.unlock() }
    private func setWake(_ c: CheckedContinuation<Void, Never>) { lock.lock(); wake = c; lock.unlock() }
    private func takeWake() -> CheckedContinuation<Void, Never>? { lock.lock(); defer { lock.unlock() }; let w = wake; wake = nil; return w }
    private func bump(_ f: (inout Stats) -> Void) { lock.lock(); f(&_stats); lock.unlock() }

    private func get(_ rel: String) async throws -> Data {
        guard let u = URL(string: rel, relativeTo: base)?.absoluteURL else { throw URLError(.badURL) }
        let (d, r) = try await session.data(from: u)
        if let h = r as? HTTPURLResponse, h.statusCode != 200 { throw PrinterAPI.APIError.http(h.statusCode) }
        return d
    }

    private func fetchMeta(_ file: String) async -> FileMeta? {
        var c = URLComponents(); c.path = "server/files/metadata"; c.queryItems = [URLQueryItem(name: "filename", value: file)]
        guard let rel = c.string, let d = try? await get(rel) else { return nil }
        return PrinterAPI.parseMeta(d)
    }

    private func pollOnce() async throws -> PrinterState {
        let d = try await get(PrinterAPI.statusQuery)
        var st: PrinterState
        do { st = try PrinterAPI.parseStatus(d, meta: nil) } catch { bump { $0.parseFailures += 1 }; throw error }
        guard !st.filename.isEmpty else { return st }
        var (meta, tries) = metaLookup(st.filename)
        if meta == nil && tries < 5 {
            noteMetaTry(st.filename, tries + 1)
            if let m = await fetchMeta(st.filename) { meta = m; storeMeta(st.filename, m) }
        }
        _ = tries
        if meta != nil { st = (try? PrinterAPI.parseStatus(d, meta: meta)) ?? st }
        return st
    }

    /// Poll immediately (e.g. after wake).
    public func pokeNow() { lock.lock(); let w = wake; wake = nil; lock.unlock(); w?.resume() }

    private func run() async {
        var fails = 0
        var haveWebcams = false
        var phase = JobPhase.offline
        while !Task.isCancelled {
            bump { $0.polls += 1 }
            do {
                let st = try await pollOnce()
                fails = 0; phase = st.phase
                onState?(st)
                if !haveWebcams, let d = try? await get("server/webcams/list") {
                    let cams = PrinterAPI.parseWebcams(d)
                    if !cams.isEmpty { haveWebcams = true; onWebcams?(cams) }
                }
            } catch {
                if Task.isCancelled { break }
                fails += 1
                bump { $0.failures += 1; $0.maxConsecutiveFailures = max($0.maxConsecutiveFailures, fails) }
                if fails >= 2 { phase = .offline; onState?(PrinterState()) }
                if fails >= 2 { haveWebcams = false }
            }
            let delay = fails > 0 ? min(4.0, 0.75 * Double(fails)) : ((phase == .printing || phase == .paused) ? activeInterval : idleInterval)
            await withTaskGroup(of: Void.self) { g in
                g.addTask { try? await Task.sleep(nanoseconds: UInt64(delay * 1e9)) }
                g.addTask { [weak self] in
                    await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                        guard let self else { c.resume(); return }
                        self.setWake(c)
                    }
                }
                await g.next(); g.cancelAll()
                self.takeWake()?.resume()
            }
        }
    }
}
