import AppKit
import ServiceManagement
import NotchCore

final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let model = IslandModel()
    let client = MJPEGClient()
    var monitor: PrinterMonitor!
    var renderer: CameraRenderer!
    var panelCtl: PanelController!
    var statusItem: NSStatusItem?
    var activity: NSObjectProtocol?
    let defaults = UserDefaults.standard
    var base: URL = URL(string: "http://\(Settings.defaultHost)/")!
    var demoProgress: Double?
    var demoRun: Double?
    var demoPhase: JobPhase?
    var usbFlag = false
    var stressN: Int?
    var snapshotPath: String?
    var snapshotCollapsed = false
    var noHoverDelay = false
    var hostOverride: String?

    func parseArgs() {
        let a = CommandLine.arguments
        var i = 1
        while i < a.count {
            switch a[i] {
            case "--host": if i + 1 < a.count { hostOverride = a[i + 1]; i += 1 }
            case "--stress-ui": if i + 1 < a.count { stressN = Int(a[i + 1]); i += 1 }
            case "--snapshot": if i + 1 < a.count { snapshotPath = a[i + 1]; i += 1 }
            case "--snapshot-collapsed": if i + 1 < a.count { snapshotPath = a[i + 1]; snapshotCollapsed = true; i += 1 }
            case "--demo-progress": if i + 1 < a.count { demoProgress = Double(a[i + 1]); i += 1 }
            case "--demo-run": demoRun = (i + 1 < a.count ? Double(a[i + 1]) : nil) ?? 24; if i + 1 < a.count, Double(a[i + 1]) != nil { i += 1 }
            case "--demo-phase": if i + 1 < a.count { demoPhase = JobPhase(rawValue: a[i + 1]); i += 1 }
            case "--no-hover-delay": noHoverDelay = true
            case "--usb": model.selectedPath = "/webcam2/"; usbFlag = true
            case "--no-notch": NotchGeometry.forceNoNotch = true
            default: break
            }
            i += 1
        }
    }

    var cameraURL: URL? {
        Webcam(name: "", path: model.selectedPath).streamURL(base: base)
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.accessory)
        parseArgs()
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Live print camera")
        let host = hostOverride ?? defaults.string(forKey: "printerHost") ?? Settings.defaultHost
        base = Settings.normalizeBase(host) ?? URL(string: "http://\(Settings.defaultHost)/")!
        if !usbFlag { model.selectedPath = defaults.string(forKey: "cameraPath") ?? "/webcam/" }

        renderer = CameraRenderer(client: client)
        renderer.setGrade(model.selectedPath != "/webcam/")   // USB camera gets a colour grade
        renderer.onHasFrame = { [weak self] v in DispatchQueue.main.async { self?.model.hasFrame = v } }
        client.onFrame = { [weak self] seq in self?.renderer.frameArrived(seq) }
        client.onStatus = { [weak self] s in DispatchQueue.main.async { self?.cameraStatusChanged(s) } }
        client.warmFPS = 2   // low-power: 2 fps warm stream; full rate only while hovering
        if let u = cameraURL { client.start(url: u) }
        model.onSelectCamera = { [weak self] p in
            guard let self else { return }
            self.defaults.set(p, forKey: "cameraPath")
            self.renderer.setGrade(p != "/webcam/")
            if let u = self.cameraURL { self.renderer.clear(); self.client.setURL(u) }
        }

        monitor = PrinterMonitor(base: base)
        monitor.onState = { [weak self] s in DispatchQueue.main.async { self?.stateReceived(s) } }
        monitor.onWebcams = { [weak self] w in DispatchQueue.main.async { if !w.isEmpty { self?.model.webcams = w } } }
        monitor.start()

        panelCtl = PanelController(model: model, renderer: renderer)
        let hd = defaults.object(forKey: "hoverDelay") as? Double ?? 0.05
        panelCtl.hoverDelay = noHoverDelay ? 0 : hd
        panelCtl.updateGeometry()
        panelCtl.startHover()
        if stressN != nil || snapshotPath != nil { panelCtl.hoverEnabled = false }

        var screenDebounce: DispatchWorkItem?
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            screenDebounce?.cancel()
            let w = DispatchWorkItem { self?.panelCtl.reassert() }
            screenDebounce = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.panelCtl.reassert()
        }
        let wc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            wc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.client.kick(); self?.monitor.pokeNow(); self?.panelCtl.updateGeometry()
            }
        }
        setupStatusItem()
        // first launch: nothing saved and no --host -> ask where the printer is (firstRunPrompt)
        if hostOverride == nil, defaults.string(forKey: "printerHost") == nil, stressN == nil, snapshotPath == nil {
            DispatchQueue.main.async { [weak self] in self?.askPrinterAddress() }
        }
        if demoRun != nil {
            Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.stateReceived(PrinterState()) }
        }
        if let n = stressN { runStress(cycles: n) }
        if let p = snapshotPath { runSnapshot(path: p, collapsed: snapshotCollapsed) }
    }

    func stateReceived(_ s: PrinterState) {
        var st = s
        if let d = demoRun { st = demoState(period: d) }
        if let ph = demoPhase {
            st.phase = ph; st.filename = "iPhone12_backplate_PETG.gcode"; st.totalLayers = 90
            st.progress = ph == .idle ? 0 : (ph == .complete ? 1 : 0.55); st.layer = Int(st.progress * 90)
            st.elapsed = st.progress * 3120; st.remaining = ph == .paused ? 1400 : nil
            if ph == .paused || ph == .printing { st.nozzle = 255; st.nozzleTarget = 255; st.bed = 70; st.bedTarget = 70 }
        }
        if let d = demoProgress { st.phase = .printing; st.progress = d; st.remaining = st.remaining ?? 4200; st.filename = st.filename.isEmpty ? "demo_part.gcode" : st.filename }
        model.apply(st)
    }

    /// Replays a whole print (0 -> 100 %, then "Done", then again) so the collapsed look can be judged.
    func demoState(period d: Double) -> PrinterState {
        let t = Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: d + 5)
        var s = PrinterState()
        s.filename = "iPhone12_backplate_PETG.gcode"; s.totalLayers = 90; s.nozzle = 255; s.bed = 70
        if t < d {
            s.phase = .printing; s.progress = t / d; s.elapsed = t; s.remaining = (1 - s.progress) * 3120
            s.layer = Int(s.progress * 90)
        } else { s.phase = .complete; s.progress = 1; s.elapsed = 3120 }
        return s
    }

    func cameraStatusChanged(_ s: MJPEGClient.Status) {
        model.cameraStatus = s
        if s == .live {
            model.cameraStale = false
            renderer.cameraBecameLive()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, self.client.status != .live else { return }
                self.model.cameraStale = true
                self.renderer.clear()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        askPrinterAddress(); return false
    }

    // MARK: status item
    func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = item.button {
            let img = NSImage(systemSymbolName: "printer.fill", accessibilityDescription: "NotchPrint")
            img?.isTemplate = true
            b.image = img
        }
        let menu = NSMenu(); menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let s = model.state
        var line = model.statusLine
        if s.isActiveJob, !s.filename.isEmpty { line += " · \(s.filename)" }
        let st = NSMenuItem(title: line, action: nil, keyEquivalent: ""); st.isEnabled = false
        menu.addItem(st)
        menu.addItem(.separator())
        let cam = NSMenuItem(title: "Camera", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for w in model.webcams {
            let it = NSMenuItem(title: w.name, action: #selector(pickCamera(_:)), keyEquivalent: "")
            it.target = self; it.representedObject = w.path
            it.state = w.path == model.selectedPath ? .on : .off
            sub.addItem(it)
        }
        cam.submenu = sub
        menu.addItem(cam)
        let addr = NSMenuItem(title: "Printer Address…", action: #selector(addrAction), keyEquivalent: ""); addr.target = self
        menu.addItem(addr)
        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: ""); login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        let q = NSMenuItem(title: "Quit NotchPrint", action: #selector(quit), keyEquivalent: "q"); q.target = self
        menu.addItem(q)
    }

    @objc func pickCamera(_ i: NSMenuItem) { if let p = i.representedObject as? String { model.selectCamera(p) } }
    @objc func addrAction() { askPrinterAddress() }
    @objc func quit() { client.shutdown(); monitor.stop(); NSApp.terminate(nil) }
    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert(); a.messageText = "Could not change Launch at Login"; a.informativeText = error.localizedDescription
            a.runModal()
        }
    }

    func askPrinterAddress() {
        NSApp.activate(ignoringOtherApps: true)
        var message = "Hostname or IP of the Snapmaker (Moonraker)."
        while true {
            let a = NSAlert()
            a.messageText = "Printer Address"
            a.informativeText = message
            let tf = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
            tf.stringValue = base.host.map { h in base.port.map { "\(h):\($0)" } ?? h } ?? Settings.defaultHost
            a.accessoryView = tf
            a.addButton(withTitle: "Save"); a.addButton(withTitle: "Cancel")
            a.window.initialFirstResponder = tf
            guard a.runModal() == .alertFirstButtonReturn else { return }
            if let u = Settings.normalizeBase(tf.stringValue) {
                defaults.set(u.absoluteString, forKey: "printerHost")
                base = u
                monitor.setBase(u)
                if let cu = cameraURL { renderer.clear(); client.setURL(cu) }
                return
            }
            message = "That address is not valid. Try e.g. 192.168.1.20 or printer.local."
        }
    }
}
