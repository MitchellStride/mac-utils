import Foundation
import Darwin

enum Light: String, CaseIterable {
    case working, waiting, done, demo, off

    var label: String {
        switch self {
        case .working: return "Working"
        case .waiting: return "Needs input"
        case .done: return "Finished"
        case .demo: return "Northern Lights"
        case .off: return "Off"
        }
    }

    // One self-contained program per transition. The Dot handles all animation timing.
    func program(percent: Int) -> String {
        let level = Int((Double(min(100, max(0, percent))) * 255 / 100).rounded())
        guard level > 0, self != .off else { return "off\n" }
        let body: String
        switch self {
        case .working:
            body = "#00D7FF #02153B\nroll 2s\nrepeat"
        case .waiting:
            body = "off\n#FF940D 1600ms pulse\nrepeat"
        case .done:
            // Clear the rolling cyan before fading up so the transition stays pure green.
            body = "off\n#00FF00 400ms ease\n#00FF00 6s none\noff 1600ms ease"
        case .demo:
            body = """
            off
            0:#16C8FF 1s ease; 1:#4C16FF 1s ease 500ms
            roll 2s
            #FF499B #FFA12B 1500ms ease
            roll 2s
            #271477 #052264 1s ease
            0:#18FFD8 2s pulse; 1:#C257FF 2s pulse 500ms
            #25FF99 #1E8FFF 1500ms ease
            roll 2s
            #FFFFB0 #FF4B7A 1s ease
            #23EAAF 1500ms ease
            off 1500ms ease
            """
        case .off: return "off\n"
        }
        return "brightness \(level)\n\(body)\n"
    }
    static let demoSeconds = 18

    static func validate(_ program: String) throws -> [UInt8] {
        let data = Array(program.utf8)
        guard (1...512).contains(data.count), data.allSatisfy({ $0 == 10 || (32...126).contains($0) }),
              data.filter({ $0 == 10 }).count + (data.last == 10 ? 0 : 1) <= 20 else {
            throw DotError("A Dot program must be ASCII, at most 512 bytes and 20 lines.")
        }
        return data
    }
}

struct Dot: Equatable {
    let root: URL
    let firmware: String
    let serial: String

    static func detect() -> Dot? {
        // Read the kernel mount table even when Disk Arbitration is still populating its cache.
        var table: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&table, MNT_NOWAIT)
        guard count > 0, let table else { return nil }
        defer { free(table) }
        for index in 0..<Int(count) {
            let name = withUnsafeBytes(of: table[index].f_mntonname) {
                String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
            }
            guard name.hasPrefix("/Volumes/") else { continue }
            if let dot = inspect(URL(fileURLWithPath: name, isDirectory: true)) { return dot }
        }
        return nil
    }

    static func inspect(_ volume: URL) -> Dot? {
        let label = volume.lastPathComponent.lowercased()
        guard label.range(of: #"^(side)?pulsedot( [0-9]+)?$"#, options: .regularExpression) != nil,
              let file = try? FileHandle(forReadingFrom: volume.appendingPathComponent("STATUS.TXT")) else { return nil }
        defer { try? file.close() }
        guard let bytes = try? file.read(upToCount: 4096) else { return nil }
        let rows = String(decoding: bytes, as: UTF8.self).split(whereSeparator: \.isNewline)
        guard let serial = rows.first(where: { $0.hasPrefix("serial SPD-") })?.split(separator: " ").last,
              rows.contains(where: { $0.hasPrefix("leds_applies ") }),
              let version = rows.first(where: { $0.hasPrefix("app_version ") })?.split(separator: " ").last,
              version.count < 24,
              (try? volume.appendingPathComponent("LEDS.LED").resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]))
                .map({ $0.isRegularFile == true && $0.isSymbolicLink != true }) == true else { return nil }
        return Dot(root: volume, firmware: version.trimmingCharacters(in: .whitespacesAndNewlines), serial: String(serial))
    }

    func send(_ program: String) throws {
        let bytes = try Light.validate(program)
        guard Self.inspect(root) == self else { throw CocoaError(.fileWriteInvalidFileName) }
        // Never create, rename or replace a file on the virtual FAT volume.
        let path = root.appendingPathComponent("LEDS.LED").path
        let fd = open(path, O_WRONLY | O_TRUNC | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try handle.write(contentsOf: Data(bytes))
        try handle.synchronize()
        try handle.close()
    }
}
