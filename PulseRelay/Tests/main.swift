import Foundation

// Only synthetic control labels and monotonic timestamps. No Accessibility or daemon access.
var checks = 0
var failures = 0
func expect(_ ok: Bool, _ message: String, line: Int = #line) {
    checks += 1
    if !ok {
        failures += 1
        print("Failure on line \(line) — \(message)")
    }
}

func scan(_ badges: [String] = [], buttons: [String] = []) -> Activity {
    var result = Activity()
    for label in badges { result.observe(label) }
    for label in buttons { result.observe(label, button: true) }
    return result
}

func sequence(_ name: String, _ steps: [(TimeInterval, Activity?, RelayLight)]) {
    var state = RelayState()
    for (time, snapshot, expected) in steps {
        let actual = state.sample(snapshot, at: time)
        expect(actual == expected, "\(name) at \(time)s expected \(expected), saw \(actual)")
    }
}

let running = scan(buttons: ["Stop generating"])
let asking = scan(["Needs input"])
let composer = scan(buttons: ["Send message"])
let ready = scan(["Ready"])
let blank = Activity()

sequence("Question interrupts unrelated work", [
    (0, composer, .idle),
    (1, running, .running),
    (2, scan(["Running", "Needs input", "Ready"]), .attention),
    (3, scan(["2 tasks need input", "Running"]), .attention),
    (4, scan(["1 chat needs input", "Running"]), .attention),
    (5, running, .attention), // Hold through a short redraw of the question.
    (6, running, .running),
    (7, composer, .running),
    (8, composer, .done),
    (15.9, composer, .done),
    (16, composer, .idle)
])
sequence("Only new completions light the Dot", [
    (0, ready, .idle), (1, ready, .idle), (2, blank, .idle),
    (3, ready, .done), (10, ready, .done), (11, ready, .idle), (12, ready, .idle),
    (13, blank, .idle), (14, ready, .done), (15, running, .running)
])
sequence("Old Ready badge survives loss of a running window", [
    (0, scan(["Ready", "Running"]), .running), (2, ready, .running), (6, ready, .idle)
])
sequence("Unavailable window or permission", [
    (0, nil, .idle), (1, running, .running), (2, nil, .running),
    (7, nil, .idle), (8, ready, .idle), (9, asking, .attention),
    (14.9, nil, .attention), (15, nil, .idle)
])
sequence("Window without controls", [
    (0, running, .running), (2, blank, .running), (6, blank, .idle)
])
sequence("Amber preempts a fade", [
    (0, blank, .idle), (1, ready, .done), (2, asking, .attention),
    (4, composer, .done), (9, composer, .done), (12, nil, .idle)
])

sequence("Question and immediate Ready", [
    (0, asking, .attention), (1, ready, .done), (9, ready, .idle)
])
sequence("Skip available before selection", [
    (0, running, .running),
    (1, scan(buttons: ["Stop", "Skip"]), .attention),
    (2, scan(buttons: ["Stop", "Skip ↵"]), .attention),
    (4, running, .running)
])
expect(scan(buttons: ["Stop", "Submit ⏎"]).needsInput, "Submission shortcut")
expect(scan(buttons: ["1. Option A", "2. Option B", "3. Other"]).needsInput, "Numbered choices")
expect(scan(buttons: ["Stop", "Skip (Esc)"]).signal == "Skip control", "Fixed diagnostic key")
expect(!scan(buttons: ["Skip"]).needsInput, "Isolated skip")
expect(!scan(buttons: ["Submit"]).needsInput, "Isolated submit")
expect(!scan(buttons: ["Stop", "Continue"]).needsInput, "Continue on its own")
expect(scan(["3 chats need your input"]).needsInput, "Activity count")
expect(scan(["1 chat in progress"]).running, "Active chat count")
var custom = running
custom.observePlaceholder("Type your own answer…")
expect(custom.needsInput && custom.signal == "Answer field", "Custom answer field")
let merged = Activity.combine([running, scan(buttons: ["Skip"])], partial: false)
expect(merged.running && !merged.needsInput, "No button pairs across windows")
let overlapping = Activity.combine([running, asking], partial: false)
expect(overlapping.needsInput && overlapping.running, "Question in another window")
let clipped = Activity.combine([composer], partial: true)
sequence("Partial scan cannot imply success", [(0, running, .running), (2, clipped, .running), (6, clipped, .idle)])
var disabledSkip = running
disabledSkip.observe("Skip", button: true, enabled: false)
expect(!disabledSkip.needsInput, "Disabled Skip")
let aggregate = scan(["  3 chats running • 2 pending questions | 1 chat ready\n"])
expect(aggregate.running && aggregate.needsInput && aggregate.ready, "Badge counts")
expect(scan(["Task — Waiting for YOUR approval"]).needsInput, "Permission badge")
expect(scan(["Blocked"]).needsInput, "Blocked task")
expect(scan(buttons: ["Allow once"]).needsInput, "Single approval action")
expect(scan(buttons: ["Deny", "Allow"]).needsInput, "Approval pair")
expect(scan(buttons: ["Submit answers"]).needsInput, "Question action")
expect(scan(buttons: ["Skip question", "Continue"]).needsInput, "Question pair")
expect(running.hasComposer && composer.hasComposer, "Recognized composer controls")
expect(!scan(buttons: ["Approve"]).needsInput, "Isolated generic action")
var disabled = scan(buttons: ["Deny"])
disabled.observe("Allow", button: true, enabled: false)
expect(!disabled.needsInput, "Disabled approval button")
for text in ["0 chats running", "0 pending approvals", "0 ready", "Not ready yet", "Running shoes",
             "The task needs input tomorrow", "Stop generating", "Allow once", "Submit answers",
             String(repeating: "x", count: 301) + " • Running"] {
    let a = scan([text])
    expect(!a.needsInput && !a.running && !a.ready && !a.hasComposer, "Unrelated label")
}

// Exact argument lists also prevent titles, prompt text or session IDs entering the child process.
let prefix = ["report", "--scope", "chatgpt-mac", "--app", "ChatGPT", "--state"]
expect(SidePulseOutput.arguments(.idle) == prefix + ["clear"], "Clear only our scope")
expect(SidePulseOutput.arguments(.running) == prefix + ["working"], "Working report")
expect(SidePulseOutput.arguments(.attention) == prefix + ["blocked", "--kind", "question"], "Question report")
expect(SidePulseOutput.arguments(.done) == prefix + ["done"], "Completion report")
print("PulseRelay passed \(checks - failures) of \(checks) checks")
if failures > 0 { exit(1) }
