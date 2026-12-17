import Foundation
import Network

/// Always-warm MJPEG client. Keeps the newest JPEG in memory so a consumer can render it
/// the instant it is needed. Self-heals: stall watchdog, exponential backoff, path/wake kicks.
///
/// Low-power mode (`warmFPS` set): a permanent low-rate "warm" connection (`?fps=N`) keeps a
/// recent frame cached; `setBoost(true)` additionally opens a full-rate connection whose frames
/// supersede the warm ones. `setBoost(false)` drops it after `boostGrace` seconds.
/// With `warmFPS == nil` (default) a single full-rate connection is kept, as before.
public final class MJPEGClient: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    public enum Status: Equatable, Sendable { case connecting, live, offline }
    public struct Stats: Sendable {
        public var frames = 0, bytes = 0, reconnects = 0, parseErrors = 0, skippedFrames = 0
        public var connectLatencies: [TimeInterval] = []   // connect -> first frame
        public var maxFrameGap: TimeInterval = 0           // longest gap between frames while live
        public var interArrival: [TimeInterval] = []       // capped sample
    }

    /// Called on the client's queue for every new frame (seq increments by 1).
    public var onFrame: (@Sendable (UInt64) -> Void)?
    /// Called on the client's queue on status changes.
    public var onStatus: (@Sendable (Status) -> Void)?

    public let queue = DispatchQueue(label: "notchprint.mjpeg", qos: .userInteractive)
    private final class Conn {
        let boost: Bool
        var task: URLSessionDataTask?
        var taskID = -1
        var parser = MJPEGParser()
        var nativeMultipart = false
        var partBuf = Data()
        var partExpected = -1
        var inPart = false
        var connectStart = Date()
        var lastFrameAt: Date?
        var gotFrame = false
        var alive = false
        var backoff = 0.2
        var token = 0
        init(boost: Bool) { self.boost = boost }
    }

    private var session: URLSession!
    private var warm: Conn?
    private var boostConn: Conn?
    private var boostWanted = false
    private var boostToken = 0
    private var url: URL?
    private var _status: Status = .connecting
    private var watchdog: DispatchSourceTimer?
    private var pathMonitor: NWPathMonitor?
    private var pathSatisfied = true
    private var running = false
    private var pendingBytes = 0
    public var stallTimeout: TimeInterval = 2.0
    /// nil = single full-rate connection. Set before `start`.
    public var warmFPS: Int?
    public var boostGrace: TimeInterval = 4.0

    private let lock = NSLock()
    private var _latest: (data: Data, seq: UInt64)?
    private var _stats = Stats()
    private var seq: UInt64 = 0

    public override init() {
        super.init()
        let cfg = URLSessionConfiguration.ephemeral
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 1e9
        cfg.waitsForConnectivity = false
        cfg.connectionProxyDictionary = [:]
        cfg.networkServiceType = .responsiveData
        let opq = OperationQueue()
        opq.underlyingQueue = queue
        opq.maxConcurrentOperationCount = 1
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: opq)
    }

    // MARK: Public API (thread-safe)
    public var status: Status { lock.lock(); defer { lock.unlock() }; return _status }
    public var stats: Stats { lock.lock(); defer { lock.unlock() }; return _stats }
    /// Newest complete JPEG and its sequence number.
    public func latest() -> (data: Data, seq: UInt64)? { lock.lock(); defer { lock.unlock() }; return _latest }

    public func start(url: URL) {
        queue.async {
            self.url = url
            self.running = true
            self.startWatchdog(); self.startPathMonitor()
            self.connectAll()
        }
    }
    public func setURL(_ url: URL) {
        queue.async {
            guard self.url != url else { return }
            self.url = url
            self.lock.lock(); self._latest = nil; self.lock.unlock()   // never show another camera's frame
            self.kickLocked()
        }
    }
    /// Reconnect right now (wake from sleep, network change).
    public func kick() { queue.async { self.kickLocked() } }
    /// Low-power mode only: request (or release) the full-rate stream. Release keeps it for `boostGrace`.
    public func setBoost(_ on: Bool) {
        queue.async {
            guard self.warmFPS != nil else { return }
            self.boostToken += 1
            self.boostWanted = on
            if on {
                if self.running, self.boostConn == nil { self.connect(boost: true) }
            } else {
                let tok = self.boostToken
                self.queue.asyncAfter(deadline: .now() + self.boostGrace) { [weak self] in
                    guard let self, tok == self.boostToken, !self.boostWanted else { return }
                    self.teardown(self.boostConn); self.boostConn = nil
                }
            }
        }
    }
    public func shutdown() {
        queue.async {
            self.running = false
            self.watchdog?.cancel(); self.watchdog = nil
            self.pathMonitor?.cancel(); self.pathMonitor = nil
            self.teardown(self.warm); self.teardown(self.boostConn)
            self.session.invalidateAndCancel()
        }
    }

    // MARK: Internals (queue-confined)
    private func setStatus(_ s: Status) {
        lock.lock(); let changed = _status != s; _status = s; lock.unlock()
        if changed { onStatus?(s) }
    }

    private func conn(for task: URLSessionTask) -> Conn? {
        if let w = warm, w.taskID == task.taskIdentifier { return w }
        if let b = boostConn, b.taskID == task.taskIdentifier { return b }
        return nil
    }

    private func kickLocked() {
        guard running else { return }
        teardown(warm); teardown(boostConn); boostConn = nil
        connectAll()
    }

    private func connectAll() {
        connect(boost: false)
        if boostWanted && warmFPS != nil { connect(boost: true) }
    }

    private func streamURL(boost: Bool) -> URL? {
        guard let url else { return nil }
        guard !boost, let fps = warmFPS else { return url }
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var items = c.queryItems ?? []
        items.removeAll { $0.name == "fps" }
        items.append(URLQueryItem(name: "fps", value: String(fps)))
        c.queryItems = items
        return c.url ?? url
    }

    private func connect(boost: Bool) {
        guard running, let u = streamURL(boost: boost) else { return }
        let c: Conn
        if boost { c = boostConn ?? Conn(boost: true); boostConn = c } else { c = warm ?? Conn(boost: false); warm = c }
        teardown(c)
        c.parser = MJPEGParser()
        c.nativeMultipart = false; c.inPart = false; c.partBuf = Data(); c.partExpected = -1
        c.connectStart = Date()
        c.gotFrame = false; c.alive = false
        c.token += 1
        if status != .live { setStatus(.connecting) }
        var req = URLRequest(url: u)
        req.setValue("close", forHTTPHeaderField: "Connection-Hint")
        let t = session.dataTask(with: req)
        c.task = t; c.taskID = t.taskIdentifier
        t.resume()
    }

    private func teardown(_ c: Conn?) {
        guard let c else { return }
        c.task?.cancel(); c.task = nil; c.taskID = -1; c.alive = false
        c.partBuf = Data(); c.inPart = false
    }

    private func scheduleReconnect(_ c: Conn) {
        guard running else { return }
        teardown(c)
        if !(warm?.alive ?? false) && !(boostConn?.alive ?? false) { setStatus(.offline) }
        lock.lock(); _stats.reconnects += 1; lock.unlock()
        c.token += 1
        let token = c.token
        let delay = c.backoff
        c.backoff = min(c.backoff * 2, 5)
        queue.asyncAfter(deadline: .now() + delay) { [weak self, weak c] in
            guard let self, let c, self.running, token == c.token else { return }
            // a released boost connection must not come back
            if c.boost && (self.boostConn !== c || !(self.boostWanted)) { return }
            self.connect(boost: c.boost)
        }
    }

    private func startWatchdog() {
        guard watchdog == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 0.5, repeating: 0.5, leeway: .milliseconds(200))
        t.setEventHandler { [weak self] in
            guard let self, self.running else { return }
            for c in [self.warm, self.boostConn] {
                guard let c, c.task != nil else { continue }
                let ref = c.lastFrameAt.map { max($0, c.connectStart) } ?? c.connectStart
                let limit = c.gotFrame ? self.stallTimeout : self.stallTimeout * 2
                if Date().timeIntervalSince(ref) > limit { self.scheduleReconnect(c) }
            }
        }
        t.resume(); watchdog = t
    }

    private func startPathMonitor() {
        guard pathMonitor == nil else { return }
        let m = NWPathMonitor()
        m.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let ok = path.status == .satisfied
            if ok && !self.pathSatisfied { self.kickLocked() }
            self.pathSatisfied = ok
        }
        m.start(queue: queue); pathMonitor = m
    }

    // MARK: URLSessionDataDelegate
    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                           didReceive response: URLResponse,
                           completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let c = conn(for: dataTask) else { completionHandler(.cancel); return }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            completionHandler(.cancel); scheduleReconnect(c); return
        }
        let ct = http.value(forHTTPHeaderField: "Content-Type") ?? ""
        let mime = ct.lowercased()
        if mime.hasPrefix("multipart/") {
            c.nativeMultipart = true          // each following part arrives as its own response
            if let r = ct.range(of: "boundary=") {   // kept for the raw-parser fallback
                var b = String(ct[r.upperBound...]).components(separatedBy: ";")[0]
                b = b.trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
                if !b.isEmpty { c.parser.setBoundary(b) }
            }
        } else if c.nativeMultipart {
            // a new part started: anything unfinished from the previous part is truncated
            if c.inPart && !c.partBuf.isEmpty {
                if c.partExpected <= 0 && MJPEGParser.looksLikeJPEG(c.partBuf) {
                    // server sent no Content-Length: the part ends where the next one starts
                    let done = c.partBuf; c.partBuf = Data(); c.inPart = false; publish(c, [done])
                } else { lock.lock(); _stats.parseErrors += 1; lock.unlock() }
            }
            c.inPart = mime.hasPrefix("image/jpeg") || mime.hasPrefix("image/jpg")
            c.partBuf = Data()
            c.partExpected = Int(http.expectedContentLength)
            if c.inPart && c.partExpected > 0 && c.partExpected <= MJPEGParser.maxFrameBytes {
                c.partBuf.reserveCapacity(c.partExpected)
            }
        }
        completionHandler(.allow)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let c = conn(for: dataTask) else { return }
        // A warm (low-rate) stream is redundant while the boost stream delivers: discard cheaply.
        if !c.boost, warmFPS != nil, boostConn?.gotFrame == true { c.lastFrameAt = Date(); return }
        pendingBytes += data.count
        let errBefore = c.parser.errors
        var frames = [Data]()
        if c.nativeMultipart {
            guard c.inPart else { return }
            c.partBuf.append(data)
            if c.partExpected > 0 {
                if c.partBuf.count >= c.partExpected {
                    var f = c.partBuf
                    if f.count != c.partExpected { f = Data(f.prefix(c.partExpected)) }
                    c.inPart = false; c.partBuf = Data()
                    if MJPEGParser.looksLikeJPEG(f) { frames = [f] }
                    else { lock.lock(); _stats.parseErrors += 1; lock.unlock() }
                }
            } else if c.partBuf.count > MJPEGParser.maxFrameBytes {
                c.inPart = false; c.partBuf = Data(); lock.lock(); _stats.parseErrors += 1; lock.unlock()
            }
        } else {
            frames = c.parser.feed(data)
            if c.parser.errors != errBefore { lock.lock(); _stats.parseErrors += c.parser.errors - errBefore; lock.unlock() }
        }
        publish(c, frames)
    }

    private func publish(_ c: Conn, _ frames: [Data]) {
        guard let newest = frames.last else { return }
        let now = Date()
        lock.lock()
        seq += UInt64(frames.count)
        _latest = (newest, seq)
        _stats.bytes += pendingBytes; pendingBytes = 0
        _stats.frames += frames.count
        _stats.skippedFrames += frames.count - 1
        if !c.gotFrame {
            _stats.connectLatencies.append(now.timeIntervalSince(c.connectStart))
        } else if let l = c.lastFrameAt {
            let gap = now.timeIntervalSince(l)
            _stats.maxFrameGap = max(_stats.maxFrameGap, gap)
            if _stats.interArrival.count < 20000 { _stats.interArrival.append(gap) }
        }
        let s = seq
        lock.unlock()
        c.lastFrameAt = now
        if !c.gotFrame { c.gotFrame = true; c.backoff = 0.2 }
        c.alive = true
        setStatus(.live)
        onFrame?(s)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let c = conn(for: task) else { return }
        scheduleReconnect(c)
    }
}
