import AppKit
import CoreGraphics
import ServiceManagement

private enum Preset: Int, CaseIterable {
    case standard, moreSpace

    var size: (width: Int, height: Int) {
        switch self {
        case .standard: return (1408, 881)
        case .moreSpace: return (2408, 1506)
        }
    }

    var title: String {
        let name = self == .standard ? "Default" : "More Space"
        return "\(name)  ·  \(size.width) × \(size.height)"
    }

    func matches(_ mode: CGDisplayMode) -> Bool {
        mode.width == size.width && mode.height == size.height
    }
}

private struct Display {
    let id: CGDirectDisplayID
    let current: CGDisplayMode
    let modes: [CGDisplayMode]

    init?() {
        id = CGMainDisplayID()
        guard let mode = CGDisplayCopyDisplayMode(id) else { return nil }
        current = mode
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        modes = CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] ?? []
    }

    func mode(for preset: Preset) -> CGDisplayMode? {
        if preset.matches(current) { return current }
        // Match logical desktop size. Retina backing pixels describe a different size.
        return modes.filter { preset.matches($0) && $0.isUsableForDesktopGUI() }
            .min { lhs, rhs in
                let leftDelta = abs(lhs.refreshRate - current.refreshRate)
                let rightDelta = abs(rhs.refreshRate - current.refreshRate)
                if leftDelta != rightDelta { return leftDelta < rightDelta }
                return lhs.pixelWidth > rhs.pixelWidth
            }
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let service = SMAppService.mainApp
    private let loginConfigured = "didConfigureLogin"

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem.button?.image = NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right",
                                          accessibilityDescription: "PixelShift resolution menu")
        statusItem.button?.toolTip = "PixelShift"
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu

        // Make the initial request once. Respect later changes made in System Settings.
        if !UserDefaults.standard.bool(forKey: loginConfigured) {
            UserDefaults.standard.set(true, forKey: loginConfigured)
            if service.status == .notRegistered { setLogin(enabled: true) }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let display = Display()
        let current = display.map { "Current  ·  \($0.current.width) × \($0.current.height)" }
        menu.addItem(withTitle: current ?? "Main display unavailable", action: nil, keyEquivalent: "").isEnabled = false
        for preset in Preset.allCases {
            let item = menu.addItem(withTitle: preset.title, action: #selector(selectPreset(_:)), keyEquivalent: "")
            item.target = self
            item.tag = preset.rawValue
            item.state = display.map { preset.matches($0.current) } == true ? .on : .off
            item.isEnabled = display?.mode(for: preset) != nil
            item.representedObject = display.map { NSNumber(value: $0.id) }
            if !item.isEnabled { item.toolTip = "macOS does not offer this desktop size on the main display." }
        }
        menu.addItem(.separator())
        let pending = service.status == .requiresApproval
        let login = menu.addItem(withTitle: pending ? "Approve Open at Login…" : "Open at Login",
                                 action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = pending ? .mixed : (service.status == .enabled ? .on : .off)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit PixelShift", action: #selector(NSApplication.terminate(_:)),
                     keyEquivalent: "q").target = NSApp
    }

    @objc private func selectPreset(_ sender: NSMenuItem) {
        guard let preset = Preset(rawValue: sender.tag), let display = Display(),
              (sender.representedObject as? NSNumber)?.uint32Value == display.id,
              let mode = display.mode(for: preset) else {
            showError("The display configuration changed. Reopen the menu to see the available sizes.")
            return
        }
        guard !preset.matches(display.current) else { return }
        let result = CGDisplaySetDisplayMode(display.id, mode, nil)
        if result != .success {
            showError("macOS could not switch to \(preset.size.width) × \(preset.size.height) (error \(result.rawValue)).")
        }
    }

    @objc private func toggleLogin() {
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        else { setLogin(enabled: service.status != .enabled) }
    }

    private func setLogin(enabled: Bool) {
        do {
            if enabled { try service.register() }
            else { try service.unregister() }
        } catch {
            showError("Open at Login could not be updated. \(error.localizedDescription)")
        }
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "PixelShift"
        alert.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

let app = NSApplication.shared
private let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
