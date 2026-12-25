import Foundation

let fm = FileManager.default
let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try fm.createDirectory(at: temp, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: temp) }

let volume = temp.appendingPathComponent("PulseDot")
try fm.createDirectory(at: volume, withIntermediateDirectories: false)
let file = volume.appendingPathComponent("LEDS.LED")
let status = volume.appendingPathComponent("STATUS.TXT")
try Data("off\n".utf8).write(to: file)
assert(Dot.inspect(volume) == nil)
try Data("serial SPD-123456\r\nleds_applies 1\r\napp_version 1.1.17\r\n".utf8).write(to: status)
let dot = Dot.inspect(volume)!
assert(dot.firmware == "1.1.17")
for light in Light.allCases {
    for level in [1, 35, 100] {
        let program = light.program(percent: level)
        assert(program.utf8.count <= 512 && program.split(separator: "\n").count <= 20)
        assert(light == .off || program.hasPrefix("brightness "))
        try dot.send(program)
        let result = try String(contentsOf: file, encoding: .utf8)
        assert(result == program)
    }
}
assert(Light.working.program(percent: 35).hasPrefix("brightness 89\n"))
assert(Light.working.program(percent: 35).contains("#00D7FF #02153B\nroll 2s"))
assert(Light.done.program(percent: 35) ==
       "brightness 89\noff\n#00FF00 400ms ease\n#00FF00 6s none\noff 1600ms ease\n")
assert(!Light.demo.program(percent: 20).contains("repeat"))
func reject(_ fn: () throws -> Void) { do { try fn(); fatalError("Should have failed") } catch {} }
reject { try dot.send(String(repeating: "x", count: 513)) }
reject { try dot.send(String(repeating: "off\n", count: 21)) }
try fm.removeItem(at: file)
reject { try dot.send("off\n") }
assert(!fm.fileExists(atPath: file.path))
try fm.createSymbolicLink(at: file, withDestinationURL: status)
reject { try dot.send("off\n") }

let box = Signals(directory: temp.appendingPathComponent("mail"))
let now = Date()
try box.send(.working, session: "a", now: now)
try box.send(.waiting, session: "b", now: now)
assert(box.snapshot().state == .waiting)
try box.send(.done, session: "b", now: now)
assert(box.snapshot().state == .working)
try box.send(.off, session: "a", now: now)
assert(box.snapshot().state == .done)
assert(box.snapshot(now: now.addingTimeInterval(10)).state == .off)
try box.send(.off, session: "b")
func fire(_ name: String) {
    box.hook(Data(#"{"hook_event_name":"\#(name)","session_id":"c","prompt":"PRIVATE"}"#.utf8))
}
fire("UserPromptSubmit")
assert(box.snapshot().state == .working)
fire("PermissionRequest")
assert(box.snapshot().state == .waiting)
fire("PostToolUse")
assert(box.snapshot().state == .working)
fire("Stop")
fire("PostToolUse")
assert(box.snapshot().state == .done)
fire("Interrupt")
assert(box.snapshot().state == .off)
for signal in try fm.contentsOfDirectory(at: box.directory, includingPropertiesForKeys: nil) {
    let content = try String(contentsOf: signal, encoding: .utf8)
    assert(!content.contains("PRIVATE"))
}

let codex = Codex(home: temp, binary: "/Applications/PulseBar.app/Contents/MacOS/PulseBar")
let userGuide = "An existing rule.\n"
let hooks = #"{"description":"existing","hooks":{"Stop":[{"hooks":[{"type":"command","command":"other"}]}]}}"#
try Data(userGuide.utf8).write(to: codex.guide)
try Data(hooks.utf8).write(to: codex.hooks)
try codex.configure(true)
assert(codex.configured)
let first = try Data(contentsOf: codex.hooks)
try codex.configure(true)
let second = try Data(contentsOf: codex.hooks)
assert(first == second)
try codex.configure(false)
let restored = try String(contentsOf: codex.guide, encoding: .utf8)
let other = try JSONSerialization.jsonObject(with: Data(contentsOf: codex.hooks)) as! NSDictionary
let expected = try JSONSerialization.jsonObject(with: Data(hooks.utf8)) as! NSDictionary
assert(restored == userGuide && other.isEqual(expected) && !codex.configured)
try Data("bad json".utf8).write(to: codex.hooks)
reject { try codex.configure(true) }
let untouched = try String(contentsOf: codex.guide, encoding: .utf8)
assert(untouched == userGuide)
try checkDotProtocol()
print("All PulseBar checks passed.")
if CommandLine.arguments.contains("--detect") {
    let connection = DotConnection.scan()
    print("Read-only device check:", connection?.firmware ?? "not detected", connection?.modeDetail ?? "")
}
