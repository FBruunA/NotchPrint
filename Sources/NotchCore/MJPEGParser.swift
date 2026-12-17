import Foundation

/// Incremental multipart/x-mixed-replace JPEG parser. Tolerates arbitrary chunking,
/// garbage between parts, missing Content-Length and truncated/corrupt frames (it resyncs
/// on the next boundary instead of failing).
public struct MJPEGParser {
    public private(set) var errors = 0
    public private(set) var framesParsed = 0
    public static let maxFrameBytes = 12 * 1024 * 1024
    public static let maxHeaderBytes = 2048

    private var buffer = Data()
    private var bodyScanned = 0   // bytes of the pending Content-Length body already checked for a stray boundary
    private var boundary: Data
    private let crlfcrlf = Data([13, 10, 13, 10])
    private let lflf = Data([10, 10])

    public init(boundary: String = "frame") {
        self.boundary = Data(("--" + boundary).utf8)
    }

    public mutating func setBoundary(_ b: String) {
        let clean = b.hasPrefix("--") ? b : "--" + b
        boundary = Data(clean.utf8)
    }

    public mutating func reset() { buffer.removeAll(keepingCapacity: true); bodyScanned = 0 }
    public var bufferedBytes: Int { buffer.count }

    public static func looksLikeJPEG(_ d: Data) -> Bool { isJPEG(d) }

    private static func isJPEG(_ d: Data) -> Bool {
        guard d.count > 4 else { return false }
        let s = d.startIndex
        guard d[s] == 0xFF, d[s + 1] == 0xD8 else { return false }
        // EOI within the last few bytes (tolerates tiny padding)
        let tail = d.suffix(8)
        var prev: UInt8 = 0
        for b in tail { if prev == 0xFF && b == 0xD9 { return true }; prev = b }
        return false
    }

    private static func contentLength(in header: Data) -> Int? {
        guard let s = String(data: header, encoding: .utf8) ?? String(data: header, encoding: .isoLatin1) else { return nil }
        // NB: split on unicode scalars; "\r\n" is ONE Character in Swift, so a Character split never matched.
        for line in s.unicodeScalars.split(whereSeparator: { $0 == "\r" || $0 == "\n" }) {
            let l = String(String.UnicodeScalarView(line)).lowercased()
            if l.hasPrefix("content-length:") {
                return Int(l.dropFirst(15).trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    public mutating func feed(_ chunk: Data) -> [Data] {
        buffer.append(chunk)
        var out = [Data]()
        var pos = 0

        loop: while pos < buffer.count {
            guard let br = buffer.range(of: boundary, in: pos..<buffer.count) else {
                // keep only a possible partial boundary at the tail
                let keep = boundary.count - 1
                let newPos = max(pos, buffer.count - keep)
                if buffer.count - pos > Self.maxFrameBytes + Self.maxHeaderBytes { errors += 1 }
                pos = newPos
                break loop
            }
            let hs = br.upperBound
            let searchEnd = min(buffer.count, hs + Self.maxHeaderBytes)
            var hdrEnd = buffer.range(of: crlfcrlf, in: hs..<searchEnd)
            if hdrEnd == nil { hdrEnd = buffer.range(of: lflf, in: hs..<searchEnd) }
            guard let he = hdrEnd else {
                if buffer.count - hs >= Self.maxHeaderBytes { errors += 1; pos = hs; continue loop } // bogus boundary
                pos = br.lowerBound; break loop // need more bytes
            }
            let header = buffer.subdata(in: hs..<he.lowerBound)
            let bodyStart = he.upperBound

            if let len = Self.contentLength(in: header) {
                guard len > 4, len <= Self.maxFrameBytes else { errors += 1; pos = hs; continue loop }
                let bodyEnd = bodyStart + len
                // A boundary inside the declared body means the length lies (truncated frame or
                // bogus/oversized length): resync on that boundary instead of swallowing the next parts.
                let avail = min(buffer.count, bodyEnd)
                let from = bodyStart + max(0, bodyScanned - (boundary.count - 1))
                if from < avail, let nb = buffer.range(of: boundary, in: from..<avail) {
                    errors += 1; bodyScanned = 0; pos = nb.lowerBound; continue loop
                }
                if buffer.count < bodyEnd { bodyScanned = avail - bodyStart; pos = br.lowerBound; break loop }
                bodyScanned = 0
                let frame = buffer.subdata(in: bodyStart..<bodyEnd)
                if Self.isJPEG(frame) { out.append(frame); framesParsed += 1; pos = bodyEnd }
                else { errors += 1; pos = bodyStart }   // bad body: rescan it, a boundary may straddle bodyEnd
            } else {
                guard let nb = buffer.range(of: boundary, in: bodyStart..<buffer.count) else {
                    if buffer.count - bodyStart > Self.maxFrameBytes { errors += 1; pos = bodyStart; continue loop }
                    pos = br.lowerBound; break loop
                }
                var frame = buffer.subdata(in: bodyStart..<nb.lowerBound)
                while let l = frame.last, l == 10 || l == 13 { frame.removeLast() }
                if Self.isJPEG(frame) { out.append(frame); framesParsed += 1 } else { errors += 1 }
                pos = nb.lowerBound
            }
        }
        if pos > 0 { buffer.removeSubrange(0..<min(pos, buffer.count)) }
        return out
    }
}
