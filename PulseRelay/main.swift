import AppKit
import ApplicationServices
import SwiftUI

private extension RelayLight {
    var tint: Color {
        switch self {
        case .idle: return .cyan
        case .running: return .purple
        case .attention: return .orange
        case .done: return .green
        }
    }
    var symbol: String {
        switch self {
        case .idle: return "wave.3.right.circle"
        case .running: return "waveform"
        case .attention: return "bell.badge.fill"
        case .done: return "checkmark.circle.fill"
        }
    }
}

private struct StatusPanel: View {
    @ObservedObject var relay: Relay
    private var status: Reading { relay.reading }
    private var permission: Bool { status.source == .permission }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: status.light.symbol)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(status.light.tint)
                    .frame(width: 46, height: 46)
                    .background(status.light.tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(status.preview ? "Testing amber" : relay.paused ? "Paused" :
                         permission ? "Connect ChatGPT" : status.light.label)
                        .font(.system(size: 19, weight: .semibold))
                    Text(status.source.rawValue).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Follow ChatGPT", isOn: Binding(get: { !relay.paused }, set: { relay.pause(!$0) }))
                    .labelsHidden().toggleStyle(.switch).help("Follow ChatGPT")
            }
            Divider()
            if permission {
                Text("Allow PulseRelay in Privacy & Security → Accessibility. If it’s missing, add PulseRelay from Applications with the + button.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Accessibility Settings…", action: relay.requestAccess).buttonStyle(.borderedProminent)
            } else if !relay.paused {
                Text("For more background chats, show Activity in ChatGPT with ⌘⌥U. A visible question takes priority over running tasks.")
                    .fixedSize(horizontal: false, vertical: true)
                if status.controls > 0 {
                    Text("\(status.signal)  ·  \(status.controls) controls").font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                Image(systemName: status.accepted ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .foregroundStyle(status.accepted ? Color.green : Color.orange)
                Text(status.accepted ? "SidePulse connected" : "Waiting for SidePulse")
                Spacer()
                if status.accepted {
                    Button(status.preview ? "End test" : "Test amber", action: relay.preview).disabled(relay.paused)
                } else {
                    Button("Open SidePulse", action: relay.openSidePulse).disabled(!SidePulseOutput.installed)
                }
            }
            Text("Only the status goes to SidePulse. PulseRelay stores no chat text and takes no screenshots.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            if let message = relay.loginMessage { Text(message).font(.caption).foregroundStyle(.orange) }
            HStack {
                Toggle("Open at login", isOn: Binding(get: { relay.login }, set: relay.setLogin))
                Spacer()
                Button("Quit PulseRelay") { NSApp.terminate(nil) }
            }
        }.padding(19).frame(width: 385)
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate {
    let relay = Relay()
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    lazy var window: NSWindow = {
        let host = NSHostingController(rootView: StatusPanel(relay: relay))
        host.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
        let panel = NSWindow(contentViewController: host)
        panel.title = "PulseRelay"
        panel.styleMask = [.titled, .closable]
        panel.isReleasedWhenClosed = false
        panel.center()
        return panel
    }()

    func applicationDidFinishLaunching(_ note: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated }) {
            exit(0)
        }
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        relay.onUpdate = { [weak self] value in self?.display(value) }
        display(relay.reading)
        relay.start()
        if !AXIsProcessTrusted() { showPanel() }
    }

    func display(_ status: Reading) {
        let symbol = status.source == .permission ? "lock.circle" : status.source == .paused
            ? "pause.circle" : status.light.symbol
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "PulseRelay")
            ?? NSImage(systemSymbolName: "circle", accessibilityDescription: "PulseRelay")
        item.button?.toolTip = "PulseRelay · \(status.source.rawValue) · \(status.light.label)"
    }

    @objc func togglePanel() {
        if window.isVisible && window.isKeyWindow { window.orderOut(nil) } else { showPanel() }
    }
    func showPanel() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return true
    }
    func applicationWillTerminate(_ notification: Notification) { relay.stop() }
}

let app = NSApplication.shared
private let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
