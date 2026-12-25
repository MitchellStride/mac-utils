import Foundation
import CryptoKit

// Only an opaque per-session key, light state and timestamp cross into the menu app.
// The shell helper never opens the USB volume, calls the network or makes a hook decision.
struct Signals {
    static let events: [String: Light] = [
        "UserPromptSubmit": .working, "PermissionRequest": .waiting, "PostToolUse": .working,
        "Stop": .done, "Interrupt": .off, "SessionEnd": .off
    ]

    let directory: URL
    init(directory: URL = FileManager.default.temporaryDirectory.appendingPathComponent("com.mitchellstride.PulseBar")) {
        self.directory = directory
    }

    func prepare() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }

    private struct Event: Decodable {
        let session_id: String
        let hook_event_name: String
    }

    func hook(_ data: Data) {
        guard let event = try? JSONDecoder().decode(Event.self, from: data),
              !event.session_id.isEmpty, let light = Self.events[event.hook_event_name] else { return }
        try? send(light, session: event.session_id, event: event.hook_event_name)
    }

    func send(_ light: Light, session: String, event: String = "manual", now: Date = Date()) throws {
        try prepare()
        let key = SHA256.hash(data: Data(session.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        let file = directory.appendingPathComponent(key + ".light")
        let last = read(file)
        if event == "PostToolUse" {
            // Resume after an approval. A tool finishing after Stop must not resurrect a turn.
            guard let prior = last, prior.state != .done, prior.state != .off, prior.source != "manual" else { return }
            if prior.state == .working && now.timeIntervalSince(prior.date) < 60 { return }
        }
        if event == "Stop", last?.source == "manual", last?.state == .waiting { return }
        if event == "SessionEnd", last?.state == .done { return }
        let payload = "\(light.rawValue) \(now.timeIntervalSince1970) \(event)"
        try Data(payload.utf8).write(to: file, options: .atomic)
    }

    private func read(_ file: URL) -> (state: Light, date: Date, source: String)? {
        guard let data = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let parts = data.split(separator: " ")
        guard parts.count == 3, let light = Light(rawValue: String(parts[0])),
              let time = Double(parts[1]), time.isFinite else { return nil }
        return (light, Date(timeIntervalSince1970: time), String(parts[2]))
    }

    struct Snapshot {
        var state: Light = .off
        var expires: Date?
        var updated = Date.distantPast
    }

    func snapshot(now: Date = Date()) -> Snapshot {
        var result = Snapshot()
        let files = (try? FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        for file in files where file.pathExtension == "light" {
            guard let entry = read(file) else { continue }
            let lifetime: TimeInterval
            switch entry.state {
            case .waiting, .working: lifetime = 3600
            case .done: lifetime = 8
            default: lifetime = 0
            }
            let until = entry.date.addingTimeInterval(lifetime)
            if until <= now {
                // Retain briefly to suppress late PostToolUse. Avoid deleting a concurrent fresh signal.
                if now.timeIntervalSince(entry.date) > 86400, read(file)?.date == entry.date {
                    try? FileManager.default.removeItem(at: file)
                }
                continue
            }
            result.updated = max(result.updated, entry.date)
            result.expires = min(result.expires ?? until, until)
            if entry.state == .waiting || result.state == .off || (entry.state == .working && result.state == .done) {
                result.state = entry.state
            }
        }
        return result
    }
}
