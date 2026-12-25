import Foundation

private typealias Packet = [UInt8]

// A strict transcript catches reordered operations, unexpected writes and retries.
private enum Step {
    case read(UInt8, Packet)
    case save(UInt16, fails: Bool = false)
    case reconnect(fails: Bool = false)
    case eject(fails: Bool = false)
    case program(Packet, fails: Bool = false)
    case acknowledgement(Packet)
    case lostAcknowledgement
}

private func scenario(_ steps: [Step], fails: Bool = false, line: UInt = #line,
                      run: (DotProtocol, () throws -> Void) throws -> Void) {
    var pending = steps[...]
    var tag: UInt16 = 0
    let lost = DotError("Simulated transport failure")
    let mock = DotProtocol(read: { request, length in
        switch pending.popFirst() {
        case .read(let expected, let data):
            precondition(request == expected && length == data.count, "Unexpected read at case \(line)")
            return data
        case .acknowledgement(var data):
            precondition(request == 0x51 && length == 16 && tag != 0)
            data[4] = UInt8(truncatingIfNeeded: tag)
            data[5] = UInt8(tag >> 8)
            return data
        case .lostAcknowledgement:
            precondition(request == 0x51 && length == 16 && tag != 0)
            throw lost
        default: fatalError("Unexpected USB IN at case \(line)")
        }
    }, write: { request, value, data in
        switch pending.popFirst() {
        case .save(let expected, let fail):
            precondition(request == 0x52 && value == expected && data.isEmpty)
            if fail { throw lost }
        case .reconnect(let fail):
            precondition(request == 0x55 && value == 0 && data.isEmpty)
            if fail { throw lost }
        case .program(let expected, let fail):
            precondition(request == 0x50 && value != 0 && value != 0x1234 && data == expected)
            tag = value
            if fail { throw lost }
        default: fatalError("Unexpected USB OUT at case \(line)")
        }
    })
    do {
        try run(mock) {
            guard case .eject(let fail) = pending.popFirst() else { fatalError("Unexpected eject at case \(line)") }
            if fail { throw lost }
        }
        precondition(!fails, "Expected rejection at case \(line)")
    } catch { precondition(fails, "Unexpected failure at case \(line): \(error)") }
    precondition(pending.isEmpty, "Incomplete USB transcript at case \(line)")
}

private func identity(_ flags: UInt8, serial: UInt8 = 42) -> Packet {
    var packet = Packet("SPI1".utf8) + [1, 2, 2, flags, serial, 0, 0, 0]
    packet += "1.1.17".utf8
    return packet + Packet(repeating: 0, count: 48 - packet.count)
}

private func mode(_ saved: UInt8, _ active: UInt8, _ state: UInt8 = 0) -> Packet {
    Packet("SPS1".utf8) + [saved, active, state, 0]
}

private func led(_ state: UInt8, length: UInt8 = 4, received: UInt8 = 4, count: UInt16 = 0) -> Packet {
    Packet("SPC2".utf8) + [0x34, 0x12, state, 0, length, 0, received, 0,
                          UInt8(truncatingIfNeeded: count), UInt8(count >> 8), 0, 0]
}

func checkDotProtocol() throws {
    let id = try DotInfo(identity(3))
    assert(id.serial == "SPD-000042" && id.firmware == "1.1.17" && id.storage && id.saved)
    let ready = try StorageStatus(mode(0, 0))
    let pending = try StorageStatus(mode(0, 1))
    let busy = try StorageStatus(mode(0, 0, 1))
    assert(ready.confirmed(false) && !ready.confirmed(true))
    assert(!pending.confirmed(false) && !pending.confirmed(true) && !busy.confirmed(false))
    for (offset, bad): (Int, UInt8) in [(0, 0), (4, 2), (5, 0), (6, 7), (7, 8), (8, 0), (12, 0), (43, 1)] {
        var bytes = identity(3)
        bytes[offset] = bad
        scenario([.read(0x54, bytes)], fails: true) { bus, _ in _ = try bus.info() }
    }
    for bytes in [mode(2, 0), mode(1, 2), mode(1, 1, 2), mode(1, 1, 3), Packet(repeating: 0, count: 8)] {
        scenario([.read(0x53, bytes)], fails: true) { bus, _ in _ = try bus.status() }
    }

    let on: [Step] = [.read(0x54, identity(3)), .read(0x53, mode(1, 1))]
    let off: [Step] = [.read(0x54, identity(0)), .read(0x53, mode(0, 0))]
    let ejected = on + [.eject()] + on
    func change(_ enabled: Bool, _ steps: [Step], fails: Bool = false, line: UInt = #line) {
        scenario(steps, fails: fails, line: line) { bus, eject in
            try bus.setStorage(enabled, serial: id.serial, eject: eject)
        }
    }
    change(true, on)
    change(false, off)
    change(false, ejected + [.save(0), .read(0x53, mode(1, 1, 1)), .read(0x53, mode(0, 1)), .reconnect()])
    change(true, off + [.save(1), .read(0x53, mode(1, 0)), .reconnect(fails: true)])
    // A saved setting only needs reconnect. A pending change can also be canceled without one.
    change(true, [.read(0x54, identity(2)), .read(0x53, mode(1, 0)), .reconnect()])
    change(true, [.read(0x54, identity(1)), .read(0x53, mode(0, 1)), .save(1), .read(0x53, mode(1, 1))])
    change(false, [.read(0x54, identity(3)), .read(0x53, mode(1, 1, 1))], fails: true)
    change(false, [.read(0x54, identity(3)), .read(0x53, mode(0, 1))], fails: true)
    change(false, [.read(0x54, identity(3, serial: 43)), on[1]], fails: true)
    change(false, on + [.eject(fails: true)], fails: true)
    change(false, on + [.eject(), .read(0x54, identity(3, serial: 43))], fails: true)
    change(false, on + [.eject(), on[0], .read(0x53, mode(1, 0))], fails: true)
    change(false, ejected + [.save(0, fails: true)], fails: true)
    change(true, off + [.save(1), .read(0x53, mode(0, 0, 2))], fails: true)

    let program = "off\n"
    let bytes = Packet(program.utf8)
    let before = Step.read(0x51, led(3, count: .max))
    let send = Step.program(bytes)
    let ack = Step.acknowledgement(led(3))
    func light(_ steps: [Step], fails: Bool = false, line: UInt = #line) {
        scenario(steps, fails: fails, line: line) { bus, _ in try bus.light(program) }
    }
    // Stale tag, receiving, busy, then applied with the 16-bit counter wrapping to zero.
    light([before, send, before, .acknowledgement(led(1)), .acknowledgement(led(2)), ack])
    light([before, .program(bytes, fails: true), ack])
    light([before, .program(bytes, fails: true), .lostAcknowledgement], fails: true)
    light([before, send, .lostAcknowledgement], fails: true)
    for bad in [led(1), led(2), led(6), led(3, received: 5), Packet(repeating: 0, count: 16)] {
        light([.read(0x51, bad)], fails: true)
    }
    for bad in [led(4), led(5), led(3, received: 3), led(3, length: 5), led(3, count: 1)] {
        light([before, send, .acknowledgement(bad)], fails: true)
    }
    for invalid in ["", "💡", String(repeating: "x", count: 513), String(repeating: "off\n", count: 21)] {
        scenario([], fails: true) { bus, _ in try bus.light(invalid) }
    }
}
