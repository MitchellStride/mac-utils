import Foundation

/// Opt-in, user-scoped integration. Nothing edits config.toml, notify or Codex trust.
struct Codex {
    typealias JSON = [String: Any]
    let home: URL
    let binary: String
    var hooks: URL { home.appendingPathComponent("hooks.json") }
    var guide: URL {
        let override = home.appendingPathComponent("AGENTS.override.md")
        if let contents = try? String(contentsOf: override, encoding: .utf8),
           !contents.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return override }
        return home.appendingPathComponent("AGENTS.md")
    }

    static var local: Codex {
        let files = FileManager.default
        let home = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? files.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        return Codex(home: home, binary: Bundle.main.executableURL!.path)
    }

    var command: String {
        "'" + binary.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    var instructions: String {
        """
        <!-- PulseBar for macOS -->
        Use the SidePulse Dot on every local Codex turn when available. PulseBar's trusted hooks handle status automatically. When hooks are unavailable or unconfirmed, run \u{60}\(command) --signal working\u{60} at the start of work, and the same command with \u{60}done\u{60} just before finishing. Signal \u{60}waiting\u{60} when you need my input and \u{60}working\u{60} when resuming. Only send the status word. Skip silently if unavailable or restricted, never seek extra access just for the light, and respect manual mode. Leave the startup pattern and firmware alone unless explicitly requested.
        <!-- /PulseBar for macOS -->
        """
    }

    private func group(_ event: String) -> JSON {
        ["hooks": [["type": "command", "command": command + " --hook", "timeout": 2] as JSON]]
    }

    private func original(_ url: URL) throws -> Data? {
        if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
            throw CocoaError(.fileWriteNoPermission)
        }
        if !FileManager.default.fileExists(atPath: url.path) { return nil }
        return try Data(contentsOf: url)
    }

    var configured: Bool {
        guard let content = try? String(contentsOf: guide, encoding: .utf8), content.contains(instructions),
              let data = try? Data(contentsOf: hooks),
              let json = try? JSONSerialization.jsonObject(with: data) as? JSON,
              let map = json["hooks"] as? JSON else { return false }
        return Signals.events.keys.allSatisfy { event in
            (map[event] as? [JSON])?.contains { NSDictionary(dictionary: $0).isEqual(to: group(event)) } == true
        }
    }

    func configure(_ enable: Bool) throws {
        let files = FileManager.default
        if enable { try files.createDirectory(at: home, withIntermediateDirectories: true) }
        let doc = guide
        let oldText = try original(doc)
        let oldJSON = try original(hooks)
        let invalid = CocoaError(.fileReadCorruptFile)
        guard var text = String(data: oldText ?? Data(), encoding: .utf8),
              var config = try JSONSerialization.jsonObject(with: oldJSON ?? Data("{}".utf8)) as? JSON,
              var map = (config["hooks"] ?? JSON()) as? JSON else { throw invalid }

        if text.contains("<!-- PulseBar for macOS -->") && !text.contains(instructions) { throw invalid }
        if enable && !text.contains(instructions) {
            text += (text.isEmpty ? "" : "\n\n") + instructions + "\n"
        } else if !enable {
            text = text.replacingOccurrences(of: "\n\n" + instructions + "\n", with: "")
                .replacingOccurrences(of: instructions + "\n", with: "")
                .replacingOccurrences(of: instructions, with: "")
        }

        for event in Signals.events.keys {
            guard var groups = (map[event] ?? [JSON]()) as? [JSON] else { throw invalid }
            let own = group(event)
            let matches = { (value: JSON) in NSDictionary(dictionary: value).isEqual(to: own) }
            if enable && !groups.contains(where: matches) {
                groups.append(own)
                map[event] = groups
            } else if !enable && groups.contains(where: matches) {
                groups.removeAll(where: matches)
                if groups.isEmpty { map.removeValue(forKey: event) } else { map[event] = groups }
            }
        }
        config["hooks"] = map
        let updatedJSON = try JSONSerialization.data(withJSONObject: config,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) + Data([10])
        let updatedText = Data(text.utf8)
        func write(_ new: Data, _ old: Data?, to url: URL) throws {
            if new == old { return }
            guard try original(url) == old else { throw CocoaError(.fileWriteFileExists) }
            if let previous = old, !previous.isEmpty {
                let backup = url.appendingPathExtension("pulsebar-\(UUID().uuidString).bak")
                try previous.write(to: backup, options: .withoutOverwriting)
                try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
            }
            try new.write(to: url, options: .atomic)
        }
        try write(updatedText, oldText, to: doc)
        do { try write(updatedJSON, oldJSON, to: hooks) }
        catch {
            if oldText != updatedText, try original(doc) == updatedText {
                if let old = oldText { try old.write(to: doc, options: .atomic) }
                else { try files.removeItem(at: doc) }
            }
            throw error
        }
    }
}
