import AppKit
import ApplicationServices
import ServiceManagement
import SwiftUI

/// Serialized, so a slow report never arrives after its replacement. Dedupe until
/// the input changes or the vendor service creates a new socket.
private final class Reporter {
    private var state = RelayState()
    private var service: String?
    private var sent: RelayLight?
    private var retry: TimeInterval = 0

    func update(paused: Bool, previewEnd: TimeInterval) -> Reading {
        let scan = paused ? ChatStatus(source: .paused) : ChatStatus.read()
        let now = ProcessInfo.processInfo.systemUptime
        if paused || scan.source == .permission || scan.source == .closed { state = RelayState() }
        let sampled = state.sample(scan.activity, at: now)
        let previewing = !paused && now < previewEnd
        let desired: RelayLight = previewing ? .attention : sampled
        let current = SidePulseOutput.serviceID
        if service != current { sent = nil; retry = 0; service = current }
        if current != nil && sent != desired && now >= retry {
            if SidePulseOutput.send(desired) {
                sent = desired
                retry = 0
            } else {
                sent = nil
                retry = now + 4
            }
        }
        return Reading(source: scan.source, controls: scan.controls, signal: scan.activity?.signal ?? "", light: desired,
                       accepted: current != nil && sent == desired, preview: previewing)
    }

    func stop() { _ = SidePulseOutput.send(.idle) }
}

struct Reading: Equatable {
    var source = ChatStatus.Source.noWindow
    var controls = 0
    var signal = ""
    var light = RelayLight.idle
    var accepted = false
    var preview = false
}

final class Relay: ObservableObject {
    @Published private(set) var reading = Reading()
    @Published var paused = false
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var loginMessage: String?
    var onUpdate: ((Reading) -> Void)?
    private let worker = DispatchQueue(label: "com.mitchellstride.PulseRelay.reports", qos: .utility)
    private let reporter = Reporter()
    private var timer: Timer?
    private var busy = false
    private var ending = false
    private var previewEnd: TimeInterval = 0

    func start() {
        if SidePulseOutput.serviceID == nil && SidePulseOutput.installed { openSidePulse() }
        let timer = Timer(timeInterval: 1.2, repeats: true) { [weak self] _ in self?.poll() }
        timer.tolerance = 0.18
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        poll()
    }

    func poll() {
        guard !busy && !ending else { return }
        busy = true
        worker.async { [paused, previewEnd, reporter, weak self] in
            let result = autoreleasepool { reporter.update(paused: paused, previewEnd: previewEnd) }
            DispatchQueue.main.async {
                guard let self, !self.ending else { return }
                self.busy = false
                if self.reading != result {
                    self.reading = result
                    self.onUpdate?(result)
                }
            }
        }
    }

    func pause(_ value: Bool) {
        paused = value
        previewEnd = 0
        poll()
    }

    func preview() {
        previewEnd = reading.preview ? 0 : ProcessInfo.processInfo.systemUptime + 8
        poll()
    }

    func stop() {
        ending = true
        timer?.invalidate()
        worker.sync { reporter.stop() }
    }

    func openSidePulse() {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/Applications/SidePulse.app"),
                                           configuration: config, completionHandler: nil)
    }

    func requestAccess() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func setLogin(_ enabled: Bool) {
        loginMessage = nil
        do {
            let service = SMAppService.mainApp
            if enabled { try service.register() } else { try service.unregister() }
            if service.status == .requiresApproval {
                loginMessage = "Approve PulseRelay in System Settings → Login Items."
            }
        } catch { loginMessage = "Check System Settings → Login Items." }
        login = SMAppService.mainApp.status == .enabled
    }
}
