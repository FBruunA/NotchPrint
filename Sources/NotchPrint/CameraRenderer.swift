import AppKit
import ImageIO
import CoreImage
import NotchCore

/// Owns the CALayer showing the camera. The MJPEG client stays connected; decoding only happens while enabled.
final class CameraRenderer: @unchecked Sendable {
    let layer = CALayer()
    let hostView: NSView
    private let client: MJPEGClient
    private let decodeQueue = DispatchQueue(label: "notchprint.decode", qos: .userInteractive)
    private let lock = NSLock()
    private var enabled = false
    private var busy = false
    private var lastSeq: UInt64 = 0
    private var generation = 0
    private var t0: CFAbsoluteTime?
    private var presentedSinceClear = false
    private var disableToken = 0
    private var latencySamplesMs: [Double] = []
    private var framesDecoded = 0
    private var skippedDecodes = 0
    private var decodeFailures = 0
    private var _currentImage: CGImage?
    var onHasFrame: ((Bool) -> Void)?

    var currentImage: CGImage? { lock.lock(); defer { lock.unlock() }; return _currentImage }
    var hasPresented: Bool { lock.lock(); defer { lock.unlock() }; return presentedSinceClear }
    var samples: [Double] { lock.lock(); defer { lock.unlock() }; return latencySamplesMs }
    var counters: (decoded: Int, skipped: Int, failures: Int) {
        lock.lock(); defer { lock.unlock() }; return (framesDecoded, skippedDecodes, decodeFailures)
    }

    init(client: MJPEGClient) {
        self.client = client
        layer.backgroundColor = NSColor.black.cgColor
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        layer.contentsGravity = .resizeAspectFill
        layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        let v = NSView(frame: NSRect(x: 0, y: 0, width: Layout.camW, height: Layout.camH))
        v.layer = layer
        v.wantsLayer = true
        hostView = v
    }

    /// Colour grade for the USB camera, applied by the compositor (no per-frame CPU): it runs dark with
    /// flat colour, so lift the shadows, add contrast and a little saturation to sit next to the case camera.
    /// Main thread. Turn off with `defaults write com.notchprint.island usbGrade -bool false`.
    func setGrade(_ on: Bool) {
        guard on, UserDefaults.standard.object(forKey: "usbGrade") as? Bool ?? true else { layer.filters = nil; return }
        // Shadows up, highlights down (so the glare is not amplified), then a touch of contrast and colour.
        let tone = CIFilter(name: "CIHighlightShadowAdjust", parameters: ["inputShadowAmount": 0.7, "inputHighlightAmount": 0.45])
        let color = CIFilter(name: "CIColorControls", parameters: [kCIInputSaturationKey: 1.25, kCIInputContrastKey: 1.08, kCIInputBrightnessKey: 0.0])
        layer.filters = [tone, color].compactMap { $0 }
    }

    func setEnabled(_ on: Bool) {
        lock.lock()
        if on == enabled { lock.unlock(); return }
        enabled = on
        disableToken += 1
        t0 = on ? CFAbsoluteTimeGetCurrent() : nil
        lock.unlock()
        client.setBoost(on)          // full-rate stream only while expanded (+ grace)
        if on { startDecode() }      // shows the cached warm frame immediately
    }

    /// Drop the current picture (camera switched / went offline). Main thread.
    func clear() {
        lock.lock()
        generation += 1
        busy = false
        lastSeq = 0
        let had = presentedSinceClear
        presentedSinceClear = false
        _currentImage = nil
        lock.unlock()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        layer.contents = nil
        CATransaction.commit()
        if had { onHasFrame?(false) }
    }

    func cameraBecameLive() { startDecode() }

    func frameArrived(_ seq: UInt64) {
        lock.lock()
        guard enabled else { lock.unlock(); return }
        if busy { skippedDecodes += 1; lock.unlock(); return }
        lock.unlock()
        startDecode()
    }

    private func startDecode() {
        lock.lock()
        guard enabled, !busy, client.status == .live, let l = client.latest(), l.seq != lastSeq else { lock.unlock(); return }
        busy = true
        let gen = generation
        lock.unlock()
        decodeQueue.async { [weak self] in
            let img = CameraRenderer.decode(l.data)
            DispatchQueue.main.async { [weak self] in self?.present(img, seq: l.seq, gen: gen) }
        }
    }

    static func decode(_ data: Data) -> CGImage? {
        let opts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithData(data as CFData, opts as CFDictionary) else { return nil }
        let t: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1000,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, t as CFDictionary)
    }

    private func present(_ img: CGImage?, seq: UInt64, gen: Int) {
        lock.lock()
        busy = false
        guard gen == generation, enabled, let img else {
            if img == nil && gen == generation { decodeFailures += 1; lastSeq = seq }
            lock.unlock(); return
        }
        lastSeq = seq
        framesDecoded += 1
        _currentImage = img
        let start = t0; t0 = nil
        let first = !presentedSinceClear
        presentedSinceClear = true
        lock.unlock()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let start {
            CATransaction.setCompletionBlock { [weak self] in
                let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000
                guard let self else { return }
                self.lock.lock(); self.latencySamplesMs.append(ms); self.lock.unlock()
            }
        }
        layer.contents = img
        CATransaction.commit()
        if first { onHasFrame?(true) }
        startDecode()
    }
}
