import AppKit
import ServiceManagement

final class Controller: ObservableObject {
    @Published private(set) var dot: DotConnection?
    @Published private(set) var switching = false
    @Published private(set) var problem: String?
    @Published private(set) var preview: Light?
    @Published private(set) var state: Light = .off
    @Published private(set) var linked = Codex.local.configured
    @Published private(set) var login = SMAppService.mainApp.status
    @Published private(set) var paused = UserDefaults.standard.bool(forKey: "paused")
    @Published var brightness = UserDefaults.standard.object(forKey: "level") as? Double ?? 35

    private let mailbox = Signals()
    private let queue = DispatchQueue(label: "com.mitchellstride.PulseBar.device", qos: .userInitiated)
    private var watcher: DispatchSourceFileSystemObject?
    private var expiry: Timer?
    private var endPreview: Timer?
    private var last: String?
    private var revision = 0
    private var discovery = 0
    private var usbTimer: Timer?
    private var lastPorts: [DotUSB] = []
    private var recent = Signals.Snapshot()
    var onChange: (() -> Void)?

    func start() {
        do {
            try mailbox.prepare()
            let fd = open(mailbox.directory.path, O_EVTONLY)
            guard fd >= 0 else { throw CocoaError(.fileReadUnknown) }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename], queue: .main)
            source.setEventHandler { [weak self] in self?.refresh() }
            source.setCancelHandler { close(fd) }
            watcher = source
            source.resume()
        } catch { alert("Could not watch for Codex updates", error.localizedDescription) }
        let center = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didWakeNotification] {
            center.addObserver(self, selector: #selector(rescan), name: event, object: nil)
        }
        // Storage-free devices do not generate volume notifications. Poll just the registry
        // identities and open the USB device only when a connection changes.
        lastPorts = DotUSB.all()
        usbTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            guard let self, !self.switching else { return }
            let ports = DotUSB.all()
            if ports != self.lastPorts {
                self.lastPorts = ports
                self.rescan()
            }
        }
        usbTimer?.tolerance = 0.6
        refresh()
        rescan()
    }

    @objc func rescan() {
        guard !switching else { return }
        discovery += 1
        let ticket = discovery
        queue.async {
            let found = DotConnection.scan()
            DispatchQueue.main.async {
                guard ticket == self.discovery else { return }
                self.dot = found
                self.last = nil
                self.problem = nil
                if found == nil { self.cancelPreview() }
                self.refresh()
            }
        }
    }

    func setWorkMode(_ enabled: Bool) {
        guard let target = dot, target.canSwitch, target.workMode != enabled, !switching else { return }
        let dialog = NSAlert()
        dialog.messageText = enabled ? "Turn on Work Mode?" : "Restore the Dot’s USB drive?"
        dialog.informativeText = enabled
            ? "Close any open files on the Dot. PulseBar will eject its drive, disable USB storage and reconnect the LEDs directly. This setting follows the Dot to all devices. Turn it off for iPhone or file-based controls. Use only where this USB accessory is permitted."
            : "The Dot will reconnect with storage enabled on this Mac and future devices. Use a computer that allows USB storage."
        dialog.addButton(withTitle: enabled ? "Turn On Work Mode" : "Restore Drive")
        dialog.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard dialog.runModal() == .alertFirstButtonReturn, dot == target else { return }
        switching = true
        cancelPreview()
        discovery += 1
        revision += 1
        last = nil
        problem = nil
        queue.async {
            let result = Result { try target.switching(workMode: enabled) }
            let detected: DotConnection?
            let issue: String?
            switch result {
            case .success(let connection):
                detected = connection
                issue = nil
            case .failure(let error):
                detected = DotConnection.scan()
                issue = error.localizedDescription
            }
            DispatchQueue.main.async {
                self.dot = detected
                self.lastPorts = DotUSB.all()
                self.switching = false
                self.refresh()
                if let issue { self.alert("Check Work Mode", issue) }
            }
        }
    }

    func refresh() {
        recent = mailbox.snapshot()
        expiry?.invalidate()
        if let date = recent.expires {
            expiry = Timer.scheduledTimer(withTimeInterval: max(0.05, date.timeIntervalSinceNow), repeats: false) {
                [weak self] _ in self?.refresh()
            }
        }
        render()
    }

    private func render() {
        state = preview ?? (paused ? .off : recent.state)
        onChange?()
        guard !switching, let target = dot, target.canDisplay else { return }
        let command = state.program(percent: Int(brightness))
        guard last != command else { return }
        last = command
        revision += 1
        let request = revision
        queue.async {
            do {
                try target.send(command)
                DispatchQueue.main.async { if request == self.revision { self.problem = nil } }
            } catch {
                DispatchQueue.main.async {
                    guard request == self.revision, target == self.dot else { return }
                    self.problem = target.volume == nil ? error.localizedDescription :
                        "Write failed. Check removable volume access or reconnect the Dot."
                }
            }
        }
    }

    func play(_ light: Light) {
        cancelPreview()
        last = nil
        preview = light
        let duration = light == .demo ? Light.demoSeconds : 8
        endPreview = Timer.scheduledTimer(withTimeInterval: Double(duration), repeats: false) { [weak self] _ in
            self?.stopPreview()
        }
        render()
    }

    private func cancelPreview() {
        endPreview?.invalidate()
        preview = nil
    }

    func stopPreview() { cancelPreview(); refresh() }

    func follow(_ enabled: Bool) {
        paused = !enabled
        UserDefaults.standard.set(paused, forKey: "paused")
        stopPreview()
    }

    func saveBrightness() {
        UserDefaults.standard.set(brightness, forKey: "level")
        if let active = preview { play(active) } else { render() }
    }

    func updateSettings() {
        linked = Codex.local.configured
        login = SMAppService.mainApp.status
    }

    func configure() {
        let codex = Codex.local
        updateSettings()
        let install = !linked
        if install {
            let parent = Bundle.main.bundleURL.deletingLastPathComponent().standardizedFileURL.path
            let user = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path
            guard parent == "/Applications" || parent == user else {
                alert("Move PulseBar to Applications", "Quit and move the app to Applications before connecting. Codex needs a stable path.")
                return
            }
        }
        let message = install
            ? "Add a global rule in \(codex.guide.lastPathComponent) and six status hooks in hooks.json under \(codex.home.path). Only status and an anonymous session key are kept locally. Review the hooks in Codex after setup."
            : "Remove PulseBar’s global rule and status hooks. Your other Codex settings will stay in place."
        let dialog = NSAlert()
        dialog.messageText = install ? "Connect PulseBar to Codex?" : "Disconnect PulseBar?"
        dialog.informativeText = message
        dialog.addButton(withTitle: install ? "Connect" : "Disconnect")
        dialog.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard dialog.runModal() == .alertFirstButtonReturn else { return }
        do {
            try codex.configure(install)
            updateSettings()
            if install { follow(true) }
            else { follow(false) }
            alert(install ? "Codex settings saved" : "Codex disconnected",
                  install ? "Start a new Codex session. Review the PulseBar commands in /hooks before automatic events can run. The global rule also covers sessions without trusted hooks."
                          : "Restart Codex to reload your settings.")
        } catch { alert("Check your Codex configuration", error.localizedDescription) }
    }

    func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
        } catch { alert("Open at Login", error.localizedDescription) }
        updateSettings()
    }

    func stop() {
        watcher?.cancel()
        usbTimer?.invalidate()
        expiry?.invalidate()
        endPreview?.invalidate()
        if !switching, let target = dot, target.canDisplay { queue.sync { try? target.send("off\n") } }
    }

    private func alert(_ title: String, _ message: String) {
        let box = NSAlert()
        box.messageText = title
        box.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        box.runModal()
    }
}
