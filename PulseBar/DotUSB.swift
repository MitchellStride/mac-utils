import Foundation
import IOKit

struct DotUSB: Equatable {
    let id: UInt64

    static func all() -> [DotUSB] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"),
                                           &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var ports: [DotUSB] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func property(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(service, key as CFString, nil, 0)?.takeRetainedValue()
            }
            var id: UInt64 = 0
            guard property("idVendor") as? Int == 0x1a86, property("idProduct") as? Int == 0xfe10,
                  (property("USB Product Name") ?? property("kUSBProductString")) as? String == "SidePulseDot",
                  IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS else { continue }
            ports.append(DotUSB(id: id))
        }
        return ports.sorted { $0.id < $1.id }
    }

    private func transfer(_ type: UInt8, _ request: UInt8, _ value: UInt16, _ data: inout [UInt8]) throws {
        var actual: UInt16 = 0
        let code = data.withUnsafeMutableBytes { buffer in
            PBTransfer(id, type, request, value, 0x5350, buffer.isEmpty ? nil : buffer.baseAddress,
                       UInt16(buffer.count), &actual)
        }
        guard code == 0, Int(actual) == data.count else {
            throw DotError(String(format: "USB request 0x%02x failed (0x%08x).", request, code))
        }
    }

    var device: DotProtocol {
        DotProtocol(read: { request, count in
            var result = [UInt8](repeating: 0, count: count)
            try transfer(0xc0, request, 0, &result)
            return result
        }, write: { request, value, data in
            var bytes = data
            try transfer(0x40, request, value, &bytes)
        })
    }

    /// Resolve the whole removable disk strictly below this one USB registry entry.
    func disk() throws -> String {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(id))
        guard root != 0 else { throw DotError("The Dot disconnected.") }
        defer { IOObjectRelease(root) }
        var iter: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively),
                                            &iter) == KERN_SUCCESS else { throw DotError("Cannot locate the Dot drive.") }
        defer { IOObjectRelease(iter) }
        var names: Set<String> = []
        while case let node = IOIteratorNext(iter), node != 0 {
            defer { IOObjectRelease(node) }
            guard IOObjectConformsTo(node, "IOMedia") != 0,
                  IORegistryEntryCreateCFProperty(node, "Whole" as CFString, nil, 0)?.takeRetainedValue() as? Bool == true,
                  let name = IORegistryEntryCreateCFProperty(node, "BSD Name" as CFString, nil, 0)?.takeRetainedValue() as? String,
                  name.range(of: #"^disk[0-9]+$"#, options: .regularExpression) != nil else { continue }
            names.insert(name)
        }
        guard names.count == 1, let name = names.first else {
            throw DotError("Cannot verify the Dot drive. Reconnect it before switching.")
        }
        return "/dev/" + name
    }

    func eject() throws {
        let path = try disk()
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        task.arguments = ["eject", path]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        let completed = DispatchSemaphore(value: 0)
        task.terminationHandler = { _ in completed.signal() }
        try task.run()
        guard completed.wait(timeout: .now() + 15) == .success else {
            if task.isRunning { task.terminate() }
            throw DotError("Ejection timed out. Close any open Dot files and refresh.")
        }
        guard task.terminationStatus == 0 else {
            throw DotError("Couldn’t eject the Dot. Close open files and try again. Storage is unchanged.")
        }
    }
}
