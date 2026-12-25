import AppKit
import SwiftUI
import ServiceManagement

// This same executable is the lightweight command hook. Never start a GUI for a signal.
let args = CommandLine.arguments
if args.dropFirst().first == "--hook" {
    Signals().hook(FileHandle.standardInput.readDataToEndOfFile())
    print("{}")
    exit(0)
}
if args.dropFirst().first == "--signal" {
    if args.count == 3, let light = Light(rawValue: args[2]), light != .demo {
        let session = ProcessInfo.processInfo.environment["CODEX_THREAD_ID"] ?? "local"
        try? Signals().send(light, session: session)
    }
    exit(0)
}

private extension Light {
    var tint: Color {
        switch self {
        case .working: return .cyan
        case .waiting: return .orange
        case .done: return .green
        case .demo: return .mint
        case .off: return .secondary
        }
    }
}

private struct Panel: View {
    @ObservedObject var control: Controller
    private var connected: Bool { control.dot?.canDisplay == true }
    private var showingDemo: Bool { control.preview == .demo }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 9) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("PulseBar").font(.system(size: 16, weight: .semibold))
                    Text(control.dot.map { "SidePulse Dot  ·  v" + $0.firmware } ?? "Connect a SidePulse Dot")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: control.rescan) { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help("Reconnect and refresh").accessibilityLabel("Refresh device")
            }
            HStack {
                Circle().fill(connected ? control.state.tint : Color.secondary).frame(width: 9, height: 9)
                Text(!connected ? "Disconnected" : control.problem != nil ? "Check connection" :
                     control.state == .off && !control.paused ? "Ready" : control.state.label)
                    .fontWeight(.medium)
                Spacer()
                Text("Follow Codex").font(.callout)
                Toggle("Follow Codex", isOn: Binding(get: { !control.paused }, set: control.follow))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            if let issue = control.problem {
                Text(issue).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Image(systemName: control.dot?.workMode == true ? "briefcase.fill" : "briefcase")
                    .foregroundStyle(control.dot?.workMode == true ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Work Mode").fontWeight(.medium)
                    Text(control.switching ? "Reconnecting the Dot…" :
                         control.dot?.modeDetail ?? "Connect a Dot to change USB storage")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if control.switching {
                    ProgressView().controlSize(.small)
                } else {
                    Toggle("Work Mode", isOn: Binding(get: { control.dot?.workMode == true }, set: control.setWorkMode))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                        .disabled(control.dot?.canSwitch != true)
                        .help("Turn USB storage off on the Dot and control the LEDs directly.")
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "sun.min")
                Slider(value: $control.brightness, in: 1...100, step: 1, onEditingChanged: { editing in
                    if !editing { control.saveBrightness() }
                }).accessibilityLabel("Brightness")
                Image(systemName: "sun.max")
                Text("\(Int(control.brightness))%").monospacedDigit().frame(width: 39, alignment: .trailing)
            }
            Divider()
            Button {
                if showingDemo { control.stopPreview() } else { control.play(.demo) }
            } label: {
                HStack {
                    Image(systemName: showingDemo ? "stop.fill" : "play.fill")
                    Text(showingDemo ? "Stop light show" : "Northern Lights")
                    Spacer()
                    Text("18s").monospacedDigit().opacity(0.85)
                }
                .padding(.horizontal, 4).padding(.vertical, 4).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).disabled(!connected)
            HStack(spacing: 7) {
                ForEach([Light.working, .waiting, .done], id: \.rawValue) { light in
                    Button {
                        if control.preview == light { control.stopPreview() } else { control.play(light) }
                    } label: {
                        HStack(spacing: 5) {
                            Circle().fill(light.tint).frame(width: 7, height: 7)
                            Text(light.label).font(.system(size: 11, weight: .medium))
                        }.frame(maxWidth: .infinity).padding(.vertical, 3)
                    }
                    .help("Preview \(light.label) for eight seconds").disabled(!connected)
                }
            }
            Divider()
            HStack {
                Button(control.linked ? "Disconnect Codex…" : "Connect Codex…", action: control.configure)
                    .buttonStyle(.link)
                Spacer()
                Button("Lights Off") { control.follow(false) }.controlSize(.small)
                    .disabled(control.paused && control.preview == nil)
            }
            HStack(spacing: 13) {
                Toggle(control.login == .requiresApproval ? "Approve Open at Login" : "Open at Login",
                       isOn: Binding(get: { control.login == .enabled }, set: { _ in control.toggleLogin() }))
                    .toggleStyle(.checkbox).controlSize(.small)
                Spacer()
                Link("Guide", destination: URL(string: "https://sidepulse.io/setup")!)
                Button("Quit", action: { NSApp.terminate(nil) }).buttonStyle(.plain).keyboardShortcut("q")
            }.font(.callout).foregroundStyle(.secondary)
        }
        .disabled(control.switching)
        .padding(16).frame(width: 340).fixedSize(horizontal: false, vertical: true)
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel = NSPopover()
    private let control = Controller()

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let button = item.button else { return }
        let icon = NSImage(size: NSSize(width: 23, height: 16), flipped: false) { _ in
            NSColor.black.set()
            let edge = NSBezierPath(roundedRect: NSRect(x: 1, y: 2, width: 21, height: 12), xRadius: 6, yRadius: 6)
            edge.lineWidth = 1.5
            edge.stroke()
            for x in [5, 13] { NSBezierPath(ovalIn: NSRect(x: x, y: 5, width: 5, height: 6)).fill() }
            return true
        }
        icon.isTemplate = true
        button.image = icon
        button.setAccessibilityLabel("PulseBar")
        button.target = self
        button.action = #selector(toggle)
        panel.behavior = .transient
        panel.animates = false
        panel.contentViewController = NSHostingController(rootView: Panel(control: control))
        control.onChange = { [weak self] in
            guard let self else { return }
            button.toolTip = "PulseBar · " + (self.control.dot == nil ? "Disconnected" : self.control.state.label)
        }
        control.start()
        if !UserDefaults.standard.bool(forKey: "opened") {
            UserDefaults.standard.set(true, forKey: "opened")
            DispatchQueue.main.async { self.toggle() }
        }
    }

    @objc func toggle() {
        if panel.isShown { panel.performClose(nil); return }
        guard let button = item.button else { return }
        control.updateSettings()
        NSApp.activate(ignoringOtherApps: true)
        panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        panel.contentViewController?.view.window?.makeKey()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !panel.isShown { toggle() }
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        control.switching ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) { control.stop() }
}

let app = NSApplication.shared
private let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
