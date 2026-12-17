import Foundation
import Darwin
import NotchCore

// MARK: - CLI
var mockScript = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Tools/mock_printer.py").path
var realBase: String?
var quick = false
var smoke = true   // default; --full runs everything
do {
    var a = Array(CommandLine.arguments.dropFirst())
    while !a.isEmpty {
        let x = a.removeFirst()
        switch x {
        case "--mock-script": mockScript = a.removeFirst()
        case "--real": realBase = a.removeFirst()
        case "--quick": quick = true; smoke = false
        case "--full": smoke = false
        case "--smoke": smoke = true
        default: print("unknown arg \(x)"); exit(2)
        }
    }
}

// MARK: - Reporting
struct Result { var name: String; var pass: Bool; var detail: String }
var results = [Result]()
func report(_ name: String, _ pass: Bool, _ detail: String) {
    results.append(Result(name: name, pass: pass, detail: detail))
    print((pass ? "PASS  " : "FAIL  ") + name.padding(toLength: 34, withPad: " ", startingAt: 0) + detail)
    fflush(stdout)
}
func suite(_ s: String) { print("\n== \(s)"); fflush(stdout) }

// MARK: - System helpers
func rssMB() -> Double {
    var info = mach_task_basic_info(); var cnt = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / 4)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(cnt)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &cnt) }
    }
    return kr == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : 0
}
func threadCount() -> Int {
    var list: thread_act_array_t?; var n = mach_msg_type_number_t(0)
    guard task_threads(mach_task_self_, &list, &n) == KERN_SUCCESS, let l = list else { return -1 }
    vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: l)), vm_size_t(Int(n) * MemoryLayout<thread_t>.size))
    return Int(n)
}
func cpuSeconds() -> Double {
    var u = rusage(); getrusage(RUSAGE_SELF, &u)
    return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
}
func nap(_ s: Double) { Thread.sleep(forTimeInterval: s) }
func now() -> Double { Date().timeIntervalSince1970 }
func pct(_ a: [Double], _ p: Double) -> Double {
    guard !a.isEmpty else { return 0 }
    let s = a.sorted(); return s[min(s.count - 1, Int(Double(s.count) * p))]
}
func f(_ x: Double, _ d: Int = 2) -> String { String(format: "%.\(d)f", x) }

let plainSession: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = 2; c.connectionProxyDictionary = [:]; c.urlCache = nil
    return URLSession(configuration: c)
}()
func httpGet(_ url: String, timeout: Double = 2) -> (Int, Data)? {
    guard let u = URL(string: url) else { return nil }
    var req = URLRequest(url: u); req.timeoutInterval = timeout
    let sem = DispatchSemaphore(value: 0)
    var out: (Int, Data)?
    plainSession.dataTask(with: req) { d, r, _ in
        if let h = r as? HTTPURLResponse { out = (h.statusCode, d ?? Data()) }
        sem.signal()
    }.resume()
    _ = sem.wait(timeout: .now() + timeout + 1)
    return out
}

// MARK: - Mock process
final class Mock {
    let port = Int.random(in: 20000..<40000)
    let epoch = now()
    var proc: Process?
    var base: String { "http://127.0.0.1:\(port)" }
    var baseURL: URL { URL(string: base + "/")! }
    func start() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["python3", "-u", mockScript, "--port", "\(port)", "--epoch", "\(epoch)"]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try? p.run(); proc = p
        for _ in 0..<150 { if httpGet(base + "/__stats", timeout: 0.5) != nil { return }; nap(0.1) }
        print("mock failed to start"); exit(3)
    }
    func kill() { if let p = proc { Darwin.kill(p.processIdentifier, SIGKILL); p.waitUntilExit() }; proc = nil }
    var stats: (active: Int, total: Int)? {
        guard let (_, d) = httpGet(base + "/__stats"), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return ((j["active"] as? Int) ?? -1, (j["total"] as? Int) ?? -1)
    }
    func chaos(_ m: String) { _ = httpGet(base + "/__chaos?mode=\(m)") }
    func url(_ cam: Int = 1, chaos: String? = nil, p: Double? = nil) -> URL {
        var s = base + (cam == 1 ? "/webcam/" : "/webcam2/") + "stream.mjpg"
        var q = [String]()
        if let c = chaos { q.append("chaos=\(c)") }
        if let p = p { q.append("p=\(p)") }
        if !q.isEmpty { s += "?" + q.joined(separator: "&") }
        return URL(string: s)!
    }
}

// MARK: - Frame log
final class FrameLog: @unchecked Sendable {
    private let l = NSLock()
    private var times = [Double]()
    func add() { l.lock(); times.append(now()); l.unlock() }
    var count: Int { l.lock(); defer { l.unlock() }; return times.count }
    func since(_ t: Double) -> Int { l.lock(); defer { l.unlock() }; return times.filter { $0 >= t }.count }
    var last: Double? { l.lock(); defer { l.unlock() }; return times.last }
    func firstAfter(_ t: Double) -> Double? { l.lock(); defer { l.unlock() }; return times.first { $0 >= t } }
    func maxGap(from a: Double, to b: Double) -> Double {
        l.lock(); defer { l.unlock() }
        let t = times.filter { $0 >= a && $0 <= b }
        var m = 0.0; for i in 1..<max(1, t.count) { m = max(m, t[i] - t[i - 1]) }
        return t.isEmpty ? b - a : max(m, t[0] - a, b - t[t.count - 1])
    }
}
func makeClient(_ log: FrameLog) -> MJPEGClient {
    let c = MJPEGClient(); c.onFrame = { _ in log.add() }; return c
}

// MARK: - Suite 1: parser fuzz
func jpegBytes(_ n: Int, _ rng: inout SystemRandomNumberGenerator) -> Data {
    var d = Data([0xFF, 0xD8])
    d.append(Data((0..<max(1, n)).map { _ in UInt8.random(in: 0...255, using: &rng) }.map { $0 == 0x2D ? 0x2E : $0 }))
    d.append(contentsOf: [0xFF, 0xD9]); return d
}
func part(_ jpeg: Data, cl: Bool, lenOverride: Int? = nil, header: String = "Content-Type: image/jpeg\r\n") -> Data {
    var d = Data("--frame\r\n\(header)".utf8)
    if cl { d.append(Data("Content-Length: \(lenOverride ?? jpeg.count)\r\n".utf8)) }
    d.append(Data("\r\n".utf8)); d.append(jpeg); d.append(Data("\r\n".utf8)); return d
}
func junk(_ n: Int, _ rng: inout SystemRandomNumberGenerator) -> Data {
    Data((0..<n).map { _ in UInt8.random(in: 0...255, using: &rng) }.map { $0 == 0x2D ? 0x2B : $0 })
}
func feedAll(_ parser: inout MJPEGParser, _ stream: Data, mode: Int, rng: inout SystemRandomNumberGenerator, maxBuf: inout Int) -> Int {
    var count = 0, i = 0
    let n = stream.count
    while i < n {
        let step: Int
        switch mode { case 0: step = 1; case 1: step = Int.random(in: 1...4096, using: &rng); case 2: step = Int.random(in: 1...64, using: &rng); default: step = n }
        let e = min(n, i + step)
        count += parser.feed(stream.subdata(in: i..<e)).count
        maxBuf = max(maxBuf, parser.bufferedBytes); i = e
    }
    return count
}

func runParserFuzz() {
    suite("1. Parser fuzz")
    var rng = SystemRandomNumberGenerator()
    let iters = smoke ? 300 : (quick ? 2000 : 4000)
    var fails = [String](); var maxBuf = 0; var bufLimitBreaches = 0
    let t0 = now()
    for it in 0..<iters {
        let kind = it % 8
        let mode = it % 4
        let big = it % 25 == 0 && (mode == 1 || mode == 3)
        let nFrames = Int.random(in: 2...(mode == 0 ? 8 : 14), using: &rng)
        var stream = Data(); var expect = 0
        let sizeRange = big ? 50_000...400_000 : (mode == 0 ? 20...1500 : 50...30_000)
        func jp() -> Data { jpegBytes(Int.random(in: sizeRange, using: &rng), &rng) }
        var hostile = false
        let itStart = now(); defer { if now() - itStart > 2 { print("  slow iter \(it) kind \(kind) mode \(mode) big \(big) \(f(now() - itStart,1))s") } }
        var tail = 0
        switch kind {
        case 0: for _ in 0..<nFrames { stream += part(jp(), cl: true); expect += 1 }                   // valid CL
        case 1: for _ in 0..<nFrames { stream += part(jp(), cl: false); expect += 1 }; stream += Data("--frame\r\n".utf8) // valid no CL
        case 2: for i in 0..<nFrames { stream += part(jp(), cl: i % 2 == 0); expect += 1 }; stream += Data("--frame\r\n".utf8) // mixed
        case 3: for _ in 0..<nFrames { stream += junk(Int.random(in: 0...200, using: &rng), &rng); stream += part(jp(), cl: true); expect += 1 } // junk between (CL)
        case 4: // truncated frames then clean tail
            hostile = true
            for _ in 0..<nFrames {
                let j = jp(); let cut = Int.random(in: 5..<max(6, j.count), using: &rng)
                stream += part(j.prefix(cut), cl: true, lenOverride: j.count)
            }
        case 5: // oversized / zero / bogus content-length
            hostile = true
            for _ in 0..<nFrames {
                let j = jp()
                switch Int.random(in: 0...3, using: &rng) {
                case 0: stream += part(j, cl: true, lenOverride: 0)
                case 1: stream += part(j, cl: true, lenOverride: j.count + Int.random(in: 1...3_000_000, using: &rng))
                case 2: stream += part(j, cl: true, lenOverride: 50_000_000)
                default: stream += part(j, cl: true, lenOverride: Int.random(in: 1...4, using: &rng))
                }
            }
        case 6: // junk everywhere incl. no-CL parts and truncated headers
            hostile = true
            for _ in 0..<nFrames {
                stream += junk(Int.random(in: 0...500, using: &rng), &rng)
                if Bool.random(using: &rng) { stream += Data("--frame\r\nContent-Ty".utf8) }
                stream += part(jp(), cl: Bool.random(using: &rng), header: "X-J: \(String(decoding: junk(20, &rng).map { $0 % 90 + 33 }, as: UTF8.self))\r\n")
            }
        default: // pure random noise + endless headerless boundaries
            hostile = true
            for _ in 0..<nFrames { stream += junk(Int.random(in: 1...20_000, using: &rng), &rng); stream += Data("--frame\r\n".utf8) }
            stream += Data(repeating: 0x41, count: 5000)
        }
        if hostile { tail = 3; for _ in 0..<tail { stream += part(jp(), cl: true) }; expect = tail }
        var p = MJPEGParser()
        var mb = 0
        let got = feedAll(&p, stream, mode: mode, rng: &rng, maxBuf: &mb)
        maxBuf = max(maxBuf, mb)
        let allowedBuf = MJPEGParser.maxFrameBytes + MJPEGParser.maxHeaderBytes + 8192 + 4_000_000
        if mb > allowedBuf && !(kind == 5) { bufLimitBreaches += 1; fails.append("it\(it) k\(kind) buffer \(mb)") }
        if kind == 5 && mb > MJPEGParser.maxFrameBytes + 100_000 + (mode == 3 ? stream.count : 0) { bufLimitBreaches += 1; fails.append("it\(it) k5 buffer \(mb)") }
        if hostile ? got < tail : got != expect {
            if fails.count < 8 { fails.append("it\(it) kind\(kind) mode\(mode) got \(got) expect \(hostile ? ">=\(tail)" : "\(expect)")") }
            else { fails.append("") }
        }
    }
    let real = fails.filter { !$0.isEmpty }
    report("parser fuzz (\(iters) iters)", fails.isEmpty, "\(f(now() - t0, 1))s maxBuf=\(maxBuf / 1024)KB failures=\(fails.count) \(real.prefix(4))")
    // long garbage-only stream stays bounded
    var p = MJPEGParser(); var mb = 0
    for _ in 0..<2000 { _ = p.feed(junk(65536, &rng)); mb = max(mb, p.bufferedBytes) }
    report("parser bounded on 128MB junk", mb < 1_000_000, "maxBuf=\(mb)B")
}

// MARK: - Suite 2: client vs mock chaos
func runClientChaos(_ m: Mock) {
    suite("2. Client vs mock chaos")
    let T: Double = quick ? 8 : 30
    struct Mode { var name: String; var chaos: String?; var p: Double?; var minFps: Double; var maxGap: Double?; var expectNoFrames = false }
    let modes: [Mode] = [
        Mode(name: "none", chaos: nil, p: nil, minFps: 20, maxGap: 1.0),
        Mode(name: "garbage", chaos: "garbage", p: nil, minFps: 15, maxGap: 1.0),
        Mode(name: "nolength", chaos: "nolength", p: nil, minFps: 15, maxGap: 1.0),
        Mode(name: "truncate", chaos: "truncate", p: nil, minFps: 10, maxGap: 1.0),
        Mode(name: "badjpeg", chaos: "badjpeg", p: nil, minFps: 10, maxGap: 1.0),
        Mode(name: "drip", chaos: "drip", p: nil, minFps: 0.5, maxGap: 3.0),
        Mode(name: "die", chaos: "die", p: nil, minFps: 3, maxGap: 4.0),
        Mode(name: "stall", chaos: "stall", p: nil, minFps: 3, maxGap: 6.0),
        Mode(name: "slowstart", chaos: "slowstart", p: nil, minFps: 3, maxGap: 6.0),
        Mode(name: "http500 p=0.7", chaos: "http500", p: 0.7, minFps: 3, maxGap: 8.0),
        Mode(name: "http500 p=1 (no frames)", chaos: "http500", p: 1, minFps: 0, maxGap: nil, expectNoFrames: true),
    ]
    for md in modes {
        let log = FrameLog()
        let c = makeClient(log)
        let t0 = now()
        c.start(url: m.url(1, chaos: md.chaos, p: md.p))
        nap(T)
        let tEnd = now()
        let s = c.stats; let st = c.status
        let hasLatest = c.latest() != nil
        let tailFrames = log.since(tEnd - 3)
        let gap = log.maxGap(from: (log.firstAfter(t0) ?? t0), to: tEnd)
        c.shutdown(); nap(0.3)
        var ok = true; var why = [String]()
        let fps = Double(s.frames) / T
        if md.expectNoFrames {
            if s.frames != 0 { ok = false; why.append("frames>0") }
            if st == .live { ok = false; why.append("status live") }
            if s.reconnects > Int(T * 4) + 4 { ok = false; why.append("reconnect storm") }
        } else {
            if fps < md.minFps { ok = false; why.append("fps<\(md.minFps)") }
            if tailFrames == 0 { ok = false; why.append("no frames in last 3s") }
            if md.name == "none" && (s.parseErrors != 0 || !hasLatest || fps < 20) { ok = false; why.append("regression: fps>=20/0 parseErr/latest!=nil") }
            if let mg = md.maxGap, gap > mg { ok = false; why.append("gap>\(mg)") }
        }
        report("chaos \(md.name)", ok, "frames=\(s.frames) fps=\(f(fps,1)) maxGap=\(f(gap))s reconn=\(s.reconnects) parseErr=\(s.parseErrors) \(why.joined(separator: ","))")
    }
    nap(1)
    if let st = m.stats { report("chaos: no leaked server conns", st.active <= 1, "active=\(st.active) total=\(st.total)") }
}

// MARK: - Suite 3: outage
func runOutage(_ m: Mock) {
    suite("3. Outage / recovery")
    let log = FrameLog(); let c = makeClient(log)
    let mon = PrinterMonitor(base: m.baseURL)
    let stateLock = NSLock(); var lastGood = 0.0
    mon.onState = { s in if s.phase != .offline { stateLock.lock(); lastGood = now(); stateLock.unlock() } }
    c.start(url: m.url(1)); mon.start()
    nap(smoke ? 1 : 2)
    var worstC = 0.0, worstM = 0.0; var allOK = true
    for i in 1...(smoke ? 1 : 5) {
        let down = smoke ? 1.0 : Double.random(in: 1...4)
        m.kill(); nap(down)
        m.start()
        let tUp = now()
        var cT: Double?, mT: Double?
        while now() - tUp < 12 && (cT == nil || mT == nil) {
            if cT == nil, let t = log.firstAfter(tUp) { cT = t - tUp }
            stateLock.lock(); let g = lastGood; stateLock.unlock()
            if mT == nil, g > tUp { mT = g - tUp }
            nap(0.02)
        }
        let ok = (cT ?? 99) <= 6 && (mT ?? 99) <= 6
        allOK = allOK && ok; worstC = max(worstC, cT ?? 99); worstM = max(worstM, mT ?? 99)
        report("outage #\(i) down=\(f(down,1))s", ok, "client recovered in \(cT.map { f($0) } ?? "never")s, monitor in \(mT.map { f($0) } ?? "never")s")
        nap(smoke ? 0.1 : 1.5)
    }
    report("outage worst-case", allOK, "client \(f(worstC))s monitor \(f(worstM))s (limit 6s)")
    c.shutdown(); mon.stop()
}

// MARK: - Suite 4: switch storm
func runStorm(_ m: Mock) {
    suite("4. Camera switch storm")
    let log = FrameLog(); let c = makeClient(log)
    c.start(url: m.url(1)); nap(1)
    let t0 = now()
    for i in 0..<500 { c.setURL(m.url(i % 2 == 0 ? 2 : 1, chaos: nil, p: nil).appendingQuery("n=\(i)")); nap(0.004) }
    let dur = now() - t0
    // final URL was i=499 -> cam1
    nap(0.3)
    var stale = 0, samples = 0
    let tEnd = now() + 3
    var gotFrame = false
    while now() < tEnd {
        if let l = c.latest() { samples += 1; gotFrame = true
            if l.data.range(of: Data("CAM2".utf8), in: 0..<min(l.data.count, 64)) != nil { stale += 1 } }
        nap(0.01)
    }
    report("storm: no stale-camera frames", stale == 0 && gotFrame, "500 switches in \(f(dur,1))s, \(samples) samples after settle, stale=\(stale), flowing=\(gotFrame)")
    // switch + immediate check: after setURL(cam2) settles, never cam1
    var stale2 = 0
    for _ in 0..<20 {
        c.setURL(m.url(2)); nap(0.15)
        for _ in 0..<10 { if let l = c.latest(), l.data.range(of: Data("CAM1".utf8), in: 0..<min(l.data.count, 64)) != nil { stale2 += 1 }; nap(0.01) }
        c.setURL(m.url(1)); nap(0.15)
        for _ in 0..<10 { if let l = c.latest(), l.data.range(of: Data("CAM2".utf8), in: 0..<min(l.data.count, 64)) != nil { stale2 += 1 }; nap(0.01) }
    }
    report("switch settle: no stale frames", stale2 == 0, "stale=\(stale2)")
    c.shutdown(); nap(2)
    var active = -1
    for _ in 0..<10 { active = m.stats?.active ?? -1; if active <= 1 && active >= 0 { break }; nap(0.5) }
    report("storm: server conns return to <=1", active >= 0 && active <= 1, "active=\(active) totalConnections=\(m.stats?.total ?? -1)")
}

// MARK: - Suite 5: monitor vs JSON chaos
func runMonitorChaos(_ m: Mock) {
    suite("5. Monitor vs JSON chaos")
    let lk = NSLock(); var states = [(Double, PrinterState)]()
    let mon = PrinterMonitor(base: m.baseURL)
    mon.activeInterval = 0.5; mon.idleInterval = 0.5
    mon.onState = { s in lk.lock(); states.append((now(), s)); lk.unlock() }
    mon.start(); nap(2)
    func snap() -> [(Double, PrinterState)] { lk.lock(); defer { lk.unlock() }; return states }
    var lastProg = -1.0; var progViol = 0; var remBad = 0; var maxDrop = 0.0
    func scan(_ arr: [(Double, PrinterState)], from i: Int) {
        for (_, s) in arr[i...] {
            if s.isActiveJob {
                if lastProg >= 0 && s.progress < lastProg - 1e-9 { progViol += 1; maxDrop = max(maxDrop, lastProg - s.progress) }
                lastProg = s.progress
                if let r = s.remaining, !(r.isFinite && r >= 0 && r < 100_000) { remBad += 1 }
            } else { lastProg = -1 }
        }
    }
    var idx = 0
    let hold: Double = quick ? 9 : 14
    for mode in ["500", "timeout", "badjson", "empty", "partialjson"] {
        let before = snap().count
        m.chaos(mode); let t0 = now()
        var wentOffline: Double?
        while now() - t0 < hold + (mode == "timeout" ? 4 : 0) {
            let a = snap(); if wentOffline == nil, a.count > before, a[before...].contains(where: { $0.1.phase == .offline }) { wentOffline = now() - t0 }
            nap(0.1)
        }
        m.chaos("off"); let tOff = now()
        var rec: Double?
        while now() - tOff < 10 {
            let a = snap(); if let g = a.last(where: { $0.0 >= tOff && $0.1.phase != .offline }) { rec = g.0 - tOff; break }
            nap(0.05)
        }
        report("monitor chaos \(mode)", wentOffline != nil && (rec ?? 99) <= 6,
               "offline after \(wentOffline.map { f($0, 1) } ?? "never")s, recovered in \(rec.map { f($0) } ?? "never")s")
        let a = snap(); scan(a, from: idx); idx = a.count
    }
    nap(3); let a = snap(); scan(a, from: idx)
    let hasActive = a.contains { $0.1.isActiveJob }
    report("monitor progress monotonic", progViol == 0 && hasActive, "violations=\(progViol) maxDrop=\(f(maxDrop,3)) states=\(a.count)")
    report("monitor remaining sane", remBad == 0, "bad=\(remBad)")
    let s = mon.stats
    report("monitor survived", true, "polls=\(s.polls) failures=\(s.failures) parseFailures=\(s.parseFailures) maxConsecFail=\(s.maxConsecutiveFailures)")
    mon.stop()
}

// MARK: - Suite 6: churn
func runChurn(_ m: Mock) {
    suite("6. Client churn x200")
    for _ in 0..<20 { let c = MJPEGClient(); c.start(url: m.url(1)); nap(0.03); c.shutdown() }
    nap(1)
    let r0 = rssMB(); let th0 = threadCount()
    weak var probe: MJPEGClient?
    for i in 0..<200 {
        autoreleasepool {
            let c = MJPEGClient(); if i == 100 { probe = c }
            c.start(url: m.url(1)); nap(Double.random(in: 0.01...0.08)); c.shutdown()
        }
    }
    nap(2)
    let r1 = rssMB(); let th1 = threadCount()
    report("churn memory bounded", r1 - r0 < 30, "RSS \(f(r0,1)) -> \(f(r1,1)) MB, threads \(th0) -> \(th1)")
    report("churn client deallocated", probe == nil, probe == nil ? "freed" : "client #100 still alive after shutdown")
    report("churn threads bounded", th1 < th0 + 25, "threads \(th0) -> \(th1)")
    nap(1); if let st = m.stats { report("churn server conns closed", st.active <= 1, "active=\(st.active)") }
}

// MARK: - Suite 7: soak
func runSoak(_ m: Mock) {
    suite("7. Soak with random chaos")
    let T: Double = quick ? 15 : 60
    let log = FrameLog(); let c = makeClient(log)
    let mon = PrinterMonitor(base: m.baseURL)
    var crashed = false; _ = crashed
    mon.activeInterval = 1; mon.idleInterval = 1
    let mix: [String?] = [nil, nil, "garbage", "nolength", "drip", "truncate", "badjpeg", "die", "stall", "slowstart", "http500"]
    let jmix = ["off", "off", "off", "500", "badjson", "partialjson", "empty"]
    c.start(url: m.url(1)); mon.start()
    nap(4)
    let r0 = rssMB(); let th0 = threadCount(); var thMax = th0; let cpu0 = cpuSeconds(); let t0 = now()
    var nextC = 0.0, nextJ = 0.0
    while now() - t0 < T {
        let e = now() - t0
        if e >= nextC { c.setURL(m.url(Bool.random() ? 1 : 2, chaos: mix.randomElement()!, p: 0.8).appendingQuery("s=\(Int(e * 10))")); nextC = e + Double.random(in: 1.5...4) }
        if e >= nextJ { m.chaos(jmix.randomElement()!); nextJ = e + Double.random(in: 2...6) }
        thMax = max(thMax, threadCount()); nap(0.1)
    }
    m.chaos("off")
    c.setURL(m.url(1)); nap(3)
    let r1 = rssMB(); let cpu = (cpuSeconds() - cpu0) / (now() - t0)
    let s = c.stats; let ms = mon.stats
    let recovered = log.since(now() - 2.5) > 10
    report("soak RSS growth < 20MB", r1 - r0 < 20, "RSS \(f(r0,1)) -> \(f(r1,1)) MB, cpu \(f(cpu * 100,1))%")
    report("soak threads bounded", thMax < th0 + 30, "threads \(th0) peak \(thMax)")
    report("soak client recovers after chaos", recovered, "frames=\(s.frames) reconn=\(s.reconnects) parseErr=\(s.parseErrors) maxGap=\(f(s.maxFrameGap))s")
    report("soak monitor alive", mon.stats.polls > Int(T / 3), "polls=\(ms.polls) fail=\(ms.failures)")
    c.shutdown(); mon.stop()
}

// MARK: - Suite 8: real printer
func runReal(_ baseStr: String) {
    suite("8. REAL printer (read-only)")
    guard let base = Settings.normalizeBase(baseStr), let url = URL(string: "webcam/stream.mjpg", relativeTo: base)?.absoluteURL else { report("real: base url", false, baseStr); return }
    guard let (code, _) = httpGet(base.absoluteString + "server/info", timeout: 3), code == 200 else { report("real reachable", false, "GET /server/info failed"); return }
    // cold connects
    var lat = [Double](); var failed = 0
    let N = smoke ? 3 : (quick ? 20 : 50)
    for _ in 0..<N {
        let log = FrameLog(); let c = makeClient(log)
        let t0 = now(); c.start(url: url)
        var got: Double?
        while now() - t0 < 3 { if let t = log.firstAfter(t0) { got = t - t0; break }; nap(0.002) }
        if let g = got { lat.append(g) } else { failed += 1 }
        c.shutdown(); nap(0.3)
    }
    let p50 = pct(lat, 0.5), p95 = pct(lat, 0.95), mx = lat.max() ?? 0
    report("real cold connect->frame p95<400ms", failed == 0 && p95 < 0.4, "n=\(N) failed=\(failed) p50=\(f(p50*1000,0))ms p95=\(f(p95*1000,0))ms max=\(f(mx*1000,0))ms")
    // warm soak
    let T: Double = smoke ? 5 : (quick ? 20 : 90)
    let log = FrameLog(); let c = makeClient(log)
    c.start(url: url); nap(smoke ? 1 : 2)
    let cpu0 = cpuSeconds(); let t0 = now(); let r0 = rssMB()
    let s0 = c.stats
    nap(T)
    let s = c.stats; let el = now() - t0
    let fps = Double(s.frames - s0.frames) / el
    let ia = Array(s.interArrival.dropFirst(s0.interArrival.count))
    let gapMax = ia.max() ?? 0
    report("real warm fps>=20", fps >= 20, "fps=\(f(fps,1)) frames=\(s.frames - s0.frames) over \(f(el,0))s")
    report("real warm max gap<500ms", gapMax < 0.5, "inter-arrival p50=\(f(pct(ia,0.5)*1000,0))ms p95=\(f(pct(ia,0.95)*1000,0))ms p99=\(f(pct(ia,0.99)*1000,0))ms max=\(f(gapMax*1000,0))ms")
    report("real regression latest()!=nil", c.latest() != nil && fps >= 20, "latest=\(c.latest().map { "\($0.data.count)B seq \($0.seq)" } ?? "nil")")
    report("real zero parse errors", s.parseErrors == 0, "parseErrors=\(s.parseErrors) skipped=\(s.skippedFrames)")
    report("real zero reconnects", s.reconnects == 0, "reconnects=\(s.reconnects)")
    report("real harness cost", true, "RSS \(f(r0,1))->\(f(rssMB(),1)) MB, CPU \(f((cpuSeconds()-cpu0)/el*100,1))%")
    c.shutdown(); nap(0.5)
    // monitor
    let lk = NSLock(); var sts = [PrinterState]()
    let mon = PrinterMonitor(base: base); mon.activeInterval = 1; mon.idleInterval = 1
    mon.onState = { s in lk.lock(); sts.append(s); lk.unlock() }
    var cams = [Webcam]()
    mon.onWebcams = { lk.lock(); cams = $0; lk.unlock() }
    mon.start(); nap(smoke ? 3 : (quick ? 20 : 60)); mon.stop()
    lk.lock(); let a = sts; let cm = cams; lk.unlock()
    var last = -1.0, viol = 0, bad = 0
    for s in a {
        if s.phase == .offline || !(0...1).contains(s.progress) { bad += 1 }
        if s.isActiveJob { if last >= 0 && s.progress < last - 1e-9 { viol += 1 }; last = s.progress } else { last = -1 }
        if let r = s.remaining, !(r.isFinite && r >= 0) { bad += 1 }
    }
    let ms = mon.stats; let l = a.last
    report("real monitor sane", !a.isEmpty && bad == 0 && ms.failures == 0 && ms.parseFailures == 0,
           "states=\(a.count) polls=\(ms.polls) fail=\(ms.failures) phase=\(l?.phase.rawValue ?? "-") prog=\(f((l?.progress ?? 0)*100,1))% layer=\(l?.layer ?? -1)/\(l?.totalLayers ?? -1) rem=\(l?.remaining.map { f($0,0) } ?? "-")s webcams=\(cm.map { $0.path })")
    report("real progress monotonic", viol == 0, "violations=\(viol)")
}

extension URL {
    func appendingQuery(_ q: String) -> URL {
        URL(string: absoluteString + (absoluteString.contains("?") ? "&" : "?") + q)!
    }
}

// MARK: - Main
setvbuf(stdout, nil, _IOLBF, 0)
print("StressTest \(smoke ? "(smoke, default; --quick / --full for the long suites)" : quick ? "(quick)" : "(full)") mock=\(mockScript) real=\(realBase ?? "-")")
let tStart = now()
runParserFuzz()
let mock = Mock(); mock.start()
if smoke {
    runOutage(mock)
    mock.kill()
    if let r = realBase { runReal(r) }
} else {
    runClientChaos(mock)
    runOutage(mock)
    runStorm(mock)
    runMonitorChaos(mock)
    runChurn(mock)
    runSoak(mock)
    mock.kill()
    if let r = realBase { runReal(r) }
}

let failed = results.filter { !$0.pass }
print("\n\(results.count - failed.count)/\(results.count) passed in \(f(now() - tStart, 0))s")
let json: [String: Any] = ["passed": results.count - failed.count, "failed": failed.count, "quick": quick,
                           "results": results.map { ["name": $0.name, "pass": $0.pass, "detail": $0.detail] }]
if let d = try? JSONSerialization.data(withJSONObject: json), let s = String(data: d, encoding: .utf8) { print(s) }
exit(failed.isEmpty ? 0 : 1)
