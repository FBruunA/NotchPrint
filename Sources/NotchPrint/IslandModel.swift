import AppKit
import SwiftUI
import NotchCore

final class IslandModel: ObservableObject {
    @Published var state = PrinterState()
    @Published var expanded = false
    @Published var webcams: [Webcam] = Settings.fallbackWebcams
    @Published var selectedPath: String = "/webcam/"
    @Published var cameraStale = false
    @Published var hasFrame = false
    @Published var cameraStatus: MJPEGClient.Status = .connecting
    @Published var geometry = NotchGeometry(screenFrame: .zero, notchRect: CGRect(x: 0, y: 0, width: 190, height: 32), hasNotch: false)
    @Published var banner: JobPhase? = nil

    /// Rolling temperature samples (oldest first) for the sparklines.
    var nozzleHistory: [Double] = []
    var bedHistory: [Double] = []

    var onSelectCamera: ((String) -> Void)?
    private var prevPhase: JobPhase?
    private var bannerWork: DispatchWorkItem?

    func apply(_ s: PrinterState) {
        let p = s.phase
        if let prev = prevPhase, prev == .printing || prev == .paused,
           p == .complete || p == .cancelled || p == .error {
            showBanner()
        } else if p == .printing || p == .paused, banner != nil {
            clearBanner()
        }
        prevPhase = p
        if let n = s.nozzle { nozzleHistory.append(n); if nozzleHistory.count > 90 { nozzleHistory.removeFirst() } }
        if let b = s.bed { bedHistory.append(b); if bedHistory.count > 90 { bedHistory.removeFirst() } }
        if state != s { state = s }
    }
    private func showBanner() {
        banner = state.phase == .offline ? .complete : .complete
        bannerWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.clearBanner() }
        bannerWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 120, execute: w)
    }
    private func clearBanner() { banner = nil; bannerWork?.cancel(); bannerWork = nil }

    var ringProgress: Double {
        switch state.phase {
        case .printing, .paused: return state.progress
        default: return banner != nil ? 1 : 0
        }
    }
    var ringKind: JobPhase? {
        switch state.phase {
        case .printing, .paused: return state.phase
        case .complete, .cancelled, .error: return banner != nil ? state.phase : nil
        default: return nil
        }
    }
    var cameraBadge: String { cameraStale ? "Offline" : (hasFrame ? "LIVE" : "Connecting") }
    var statusLine: String {
        let pct = Int((state.progress * 100).rounded())
        switch state.phase {
        case .printing: return "Printing \(pct)%"
        case .paused: return "Paused \(pct)%"
        case .complete: return "Complete"
        case .cancelled: return "Cancelled"
        case .error: return "Error"
        case .idle: return "Idle"
        case .offline: return "Printer offline"
        }
    }
    func selectCamera(_ path: String) {
        guard path != selectedPath else { return }
        selectedPath = path
        onSelectCamera?(path)
    }
}
