import Darwin
import Foundation

struct SidePulseOutput {
    private static let executable = URL(fileURLWithPath: "/Applications/SidePulse.app/Contents/MacOS/SidePulse")
    private static let socket = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".local/state/sidepulse/agent-monitor/program-status.sock")

    static var installed: Bool {
        FileManager.default.isExecutableFile(atPath: executable.path)
    }

    // A new daemon starts empty. Detect replacement even at the same socket path.
    static var serviceID: String? {
        var info = stat()
        guard lstat(socket.path, &info) == 0, info.st_mode & S_IFMT == S_IFSOCK else { return nil }
        let birth = info.st_birthtimespec
        return "\(info.st_ino)-\(birth.tv_sec)-\(birth.tv_nsec)"
    }

    static func arguments(_ light: RelayLight) -> [String] {
        let prefix = ["report", "--scope", "chatgpt-mac", "--app", "ChatGPT", "--state"]
        switch light {
        case .idle: return prefix + ["clear"]
        case .running: return prefix + ["working"]
        case .attention: return prefix + ["blocked", "--kind", "question"]
        case .done: return prefix + ["done"]
        }
    }

    // Run on the relay's serial worker. Only fixed status arguments leave this process.
    static func send(_ light: RelayLight) -> Bool {
        guard installed, serviceID != nil else { return false }
        let child = Process()
        child.executableURL = executable
        child.arguments = arguments(light)
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        let exited = DispatchSemaphore(value: 0)
        child.terminationHandler = { _ in exited.signal() }
        do { try child.run() } catch { return false }
        guard exited.wait(timeout: .now() + 3) == .success else {
            if child.isRunning { child.terminate() }
            return false
        }
        return child.terminationReason == .exit && child.terminationStatus == 0
    }
}
