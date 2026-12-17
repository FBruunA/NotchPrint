import Foundation

public enum JobPhase: String, Equatable, Sendable {
    case offline, idle, printing, paused, complete, cancelled, error
}

public struct PrinterState: Equatable, Sendable {
    public var phase: JobPhase = .offline
    public var filename: String = ""
    /// 0...1
    public var progress: Double = 0
    public var elapsed: TimeInterval = 0
    public var remaining: TimeInterval? = nil
    public var layer: Int? = nil
    public var totalLayers: Int? = nil
    public var nozzle: Double? = nil
    public var nozzleTarget: Double? = nil
    public var bed: Double? = nil
    public var bedTarget: Double? = nil
    public var message: String = ""
    public init() {}

    public var isActiveJob: Bool { phase == .printing || phase == .paused }
}

public struct FileMeta: Equatable, Sendable {
    public var estimatedTime: Double?
    public var startByte: Int?
    public var endByte: Int?
    public var layerCount: Int?
    public init(estimatedTime: Double? = nil, startByte: Int? = nil, endByte: Int? = nil, layerCount: Int? = nil) {
        self.estimatedTime = estimatedTime; self.startByte = startByte
        self.endByte = endByte; self.layerCount = layerCount
    }
}

public struct Webcam: Equatable, Sendable, Identifiable {
    public var name: String
    /// Path prefix such as "/webcam/" (stream is `<path>stream.mjpg`).
    public var path: String
    public var id: String { path }
    public init(name: String, path: String) { self.name = name; self.path = path }

    public func streamURL(base: URL) -> URL? {
        URL(string: String(path.drop(while: { $0 == "/" })) + "stream.mjpg", relativeTo: base)?.absoluteURL
    }
}

public enum Settings {
    /// Placeholder only: the app asks for the real address on first launch.
    public static let defaultHost = "printer.local"
    public static let fallbackWebcams = [Webcam(name: "Case", path: "/webcam/"),
                                         Webcam(name: "USB", path: "/webcam2/")]

    /// "192.168.1.5", "http://printer.local/", "10.0.0.2:7125/x" -> http://host[:port]/
    public static func normalizeBase(_ input: String) -> URL? {
        var t = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        if !t.contains("://") { t = "http://" + t }
        guard var c = URLComponents(string: t), let host = c.host, !host.isEmpty,
              c.scheme == "http" || c.scheme == "https" else { return nil }
        c.path = "/"; c.query = nil; c.fragment = nil; c.user = nil; c.password = nil
        return c.url
    }
}
