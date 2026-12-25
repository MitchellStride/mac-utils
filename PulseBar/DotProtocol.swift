import Foundation

// Wire formats documented by InteliWEAR in sidepulse/src/sidepulse/usb_control.py.
// No USB configuration, interface claim or kernel driver is required.
struct DotError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

private extension Array where Element == UInt8 {
    func word(_ offset: Int) -> UInt16 { UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8) }
}

struct DotInfo: Equatable {
    let serial: String
    let firmware: String
    let storage: Bool
    let saved: Bool
    init(_ data: [UInt8]) throws {
        guard data.count == 48, data.starts(with: "SPI1".utf8), data[4] == 1,
              [1,2,3,5].contains(data[5]), data[6] == 2, data[7] & 0xf8 == 0,
              data[43...].allSatisfy({ $0 == 0 }) else { throw DotError("Unsupported Dot identity.") }
        let number = UInt32(data.word(8)) | (UInt32(data.word(10)) << 16)
        let printable = data[12..<44].prefix(while: { $0 != 0 })
        guard number > 0, !printable.isEmpty, printable.allSatisfy({ (33...126).contains($0) }) else {
            throw DotError("A Dot with a production serial number is required.")
        }
        serial = String(format: "SPD-%06u", number)
        firmware = String(decoding: printable, as: UTF8.self)
        storage = data[7] & 1 != 0
        saved = data[7] & 2 != 0
    }
}

struct StorageStatus: Equatable {
    let saved: Bool
    let active: Bool
    let ready: Bool

    init(_ data: [UInt8]) throws {
        guard data.count == 8, data.starts(with: "SPS1".utf8), data[4] < 2, data[5] < 2,
              data[6] <= 2, data[7] == 0 else { throw DotError("Invalid storage status.") }
        guard data[6] != 2 else { throw DotError("The Dot reported a storage error. Reconnect it and check the mode.") }
        saved = data[4] == 1
        active = data[5] == 1
        ready = data[6] == 0
    }

    func confirmed(_ enabled: Bool) -> Bool { ready && active == enabled && saved == enabled }
}

struct DotProtocol {
    typealias Bytes = [UInt8]
    let read: (UInt8, Int) throws -> Bytes
    let write: (UInt8, UInt16, Bytes) throws -> Void

    func info() throws -> DotInfo { try DotInfo(read(0x54, 48)) }
    func status() throws -> StorageStatus { try StorageStatus(read(0x53, 8)) }

    func checkLEDs() throws -> Bytes {
        let data = try read(0x51, 16)
        guard data.count == 16, data.starts(with: "SPC2".utf8), data[6] <= 5, data[7] == 0,
              data.word(8) <= 512, data.word(10) <= data.word(8) else {
            throw DotError("Invalid LED status.")
        }
        return data
    }

    func light(_ program: String) throws {
        let payload = try Light.validate(program)
        let before = try checkLEDs()
        guard before[6] != 1 && before[6] != 2 else { throw DotError("Dot is busy with another LED program.") }
        var tag = UInt16.random(in: 1...UInt16.max)
        if tag == before.word(4) { tag = tag == .max ? 1 : tag + 1 }
        // A transfer can succeed on the Dot even when the host sees an error. Reconcile once, never replay.
        try? write(0x50, tag, payload)
        let limit = ProcessInfo.processInfo.systemUptime + 2
        repeat {
            let current = try checkLEDs()
            if current.word(4) == tag, current[6] != 1, current[6] != 2 {
                guard current[6] == 3, current.word(8) == payload.count, current.word(10) == payload.count,
                      current.word(12) == before.word(12) &+ 1 else {
                    throw DotError("The Dot did not confirm the full LED program.")
                }
                return
            }
            Thread.sleep(forTimeInterval: 0.005)
        } while ProcessInfo.processInfo.systemUptime < limit
        throw DotError("USB acknowledgement timed out. Check the Dot and refresh.")
    }

    // Serialized by the controller. Only a confirmed user action may call this method.
    func setStorage(_ enabled: Bool, serial: String, eject: () throws -> Void) throws {
        let original = try info()
        let initial = try status()
        guard original.serial == serial, initial.ready, initial.active == original.storage,
              initial.saved == original.saved else { throw DotError("The Dot changed or is busy. Refresh and try again.") }
        if initial.confirmed(enabled) { return }
        if initial.active && !enabled {
            try eject()
            guard try info().serial == serial, try status() == initial else {
                throw DotError("The USB connection changed during ejection. Reconnect the Dot.")
            }
        }
        if initial.saved != enabled {
            do { try write(0x52, enabled ? 1 : 0, []) }
            catch { throw DotError("Storage write unconfirmed. Reconnect and check the mode before retrying.") }
            let deadline = ProcessInfo.processInfo.systemUptime + 5
            while true {
                let result = try status()
                if result.ready && result.saved == enabled { break }
                guard ProcessInfo.processInfo.systemUptime < deadline else {
                    throw DotError("The Dot did not confirm the saved mode. Check it after reconnecting.")
                }
                Thread.sleep(forTimeInterval: 0.02)
            }
        }
        if initial.active != enabled {
            // The USB device may disappear before the host receives the completion response.
            // The caller must verify both flags on the same serial after re-enumeration.
            try? write(0x55, 0, [])
        }
    }
}
