import Foundation

/// The mounted drive remains the compatibility path. Only a verified single Dot may switch modes.
struct DotConnection: Equatable {
    let volume: Dot?
    let usb: DotUSB?
    let info: DotInfo?
    let storage: StorageStatus?
    let note: String?

    var firmware: String { info?.firmware ?? volume?.firmware ?? "unknown" }
    var workMode: Bool { storage?.active == false }
    var canSwitch: Bool { usb != nil && info != nil && storage?.ready == true }
    var canDisplay: Bool { volume != nil || (usb != nil && info != nil) }
    var modeDetail: String {
        if let note { return note }
        guard let flags = storage else { return "Storage control unavailable" }
        if !flags.ready { return "Dot is saving a setting. Refresh shortly." }
        if flags.saved != flags.active { return "Saved mode differs. Reconnect the Dot." }
        if !flags.active { return "Direct USB · drive disabled on all devices" }
        return volume == nil ? "Storage on · waiting for drive" : "Drive enabled · compatible with iPhone"
    }

    static func scan() -> DotConnection? {
        let ports = DotUSB.all()
        let drive = Dot.detect()
        if ports.count != 1 {
            if let drive {
                return DotConnection(volume: drive, usb: nil, info: nil, storage: nil,
                                     note: ports.isEmpty ? "Drive only · no USB control" : "Connect just one Dot to switch modes.")
            }
            if ports.isEmpty { return nil }
            return DotConnection(volume: nil, usb: nil, info: nil, storage: nil, note: "Connect just one Dot to switch modes.")
        }
        let port = ports[0]
        do {
            let info = try port.device.info()
            let flags = try port.device.status()
            guard drive == nil || drive?.serial == info.serial else {
                throw DotError("Drive identity mismatch. Reconnect one Dot.")
            }
            return DotConnection(volume: flags.active ? drive : nil, usb: port, info: info, storage: flags, note: nil)
        } catch {
            return DotConnection(volume: drive, usb: nil, info: nil, storage: nil, note: error.localizedDescription)
        }
    }

    func send(_ command: String) throws {
        if let volume { try volume.send(command); return }
        guard let usb, let info, try usb.device.info().serial == info.serial else {
            throw DotError("Direct LED control unavailable. Check the Dot and refresh.")
        }
        try usb.device.light(command)
    }

    func switching(workMode: Bool) throws -> DotConnection {
        guard let usb, let info, let storage, canSwitch, DotUSB.all() == [usb],
              try usb.device.info() == info, try usb.device.status() == storage else {
            throw DotError("The connection changed. Refresh and check the Dot.")
        }
        let enabled = !workMode
        // Before disabling the drive, verify the direct LED control endpoint responds.
        if workMode { _ = try usb.device.checkLEDs() }
        try usb.device.setStorage(enabled, serial: info.serial, eject: usb.eject)
        let limit = ProcessInfo.processInfo.systemUptime + 12
        if storage.active != enabled { Thread.sleep(forTimeInterval: 2.1) }
        var verified: DotConnection?
        repeat {
            let ports = DotUSB.all()
            if ports.count == 1, let port = ports.first,
               let identity = try? port.device.info(), identity.serial == info.serial,
               identity.saved == enabled, identity.storage == enabled,
               let result = try? port.device.status(), result.confirmed(enabled) {
                let drive = enabled ? Dot.detect() : nil
                if drive == nil || drive?.serial == identity.serial {
                    verified = DotConnection(volume: drive, usb: port, info: identity, storage: result, note: nil)
                    if !enabled || drive != nil { return verified! }
                }
            }
            Thread.sleep(forTimeInterval: 0.2)
        } while ProcessInfo.processInfo.systemUptime < limit
        if let verified { return verified }
        throw DotError("Couldn’t verify the new mode. Unplug and reconnect the same Dot, then refresh.")
    }
}
