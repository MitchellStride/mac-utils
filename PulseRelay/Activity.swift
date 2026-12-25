import Foundation

enum RelayLight: String {
    case idle, running, attention, done

    var label: String {
        switch self {
        case .idle: return "Idle"
        case .running: return "Working"
        case .attention: return "Needs input"
        case .done: return "Finished"
        }
    }
}

/// A snapshot across all exposed windows. Never keep the label, title or a session identifier.
struct Activity {
    var running = false
    var question = false
    var ready = false
    var hasComposer = false
    private var allow = false
    private var deny = false
    private var skip = false
    private var submit = false
    private var other = false
    private var questionField = false
    private var badges = false
    private var responseButton = false
    private var stop = false
    private var inputSignal: String?
    private var numbered = Set<Int>()

    var needsInput: Bool {
        question || questionField || (allow && deny) || (skip && (running || submit || hasComposer || other))
            || (other && (submit || numbered.isSuperset(of: [1, 2])))
            || (responseButton && running)
    }

    // Evaluate generic combinations within one window before merging status flags.
    static func combine(_ windows: [Activity], partial: Bool) -> Activity {
        var result = Activity()
        for a in windows {
            if a.needsInput {
                result.question = true
                result.inputSignal = a.signal
            }
            result.badges = result.badges || a.badges
            result.stop = result.stop || a.stop
            result.running = result.running || a.running
            result.ready = result.ready || a.ready
            if !partial && a.hasComposer { result.hasComposer = true }
        }
        return result
    }

    // All explanations are fixed strings. No UI text is retained.
    var signal: String {
        if let inputSignal { return inputSignal }
        if questionField { return "Answer field" }
        if question { return "Question or approval" }
        if allow && deny { return "Approval controls" }
        if needsInput && skip { return "Skip control" }
        if needsInput { return "Answer controls" }
        if badges { return "Running badge" }
        if stop { return "Stop control" }
        if ready { return "Ready badge" }
        if hasComposer { return "Idle composer" }
        return "No status badge"
    }

    mutating func observePlaceholder(_ label: String) {
        guard label.utf8.count <= 100 else { return }
        let key = label.lowercased().trimmingCharacters(in: Self.hints)
        switch key {
        case "type your answer", "enter your answer", "type an answer", "your answer",
             "add your answer", "write your own answer", "type your own answer", "answer here",
             "other", "other (specify)", "something else", "write your own", "type a custom answer",
             "type a different answer", "add a note or answer", "type another answer",
             "tell chatgpt what to do instead", "tell codex what to do instead":
            questionField = true
        case "ask anything", "ask a follow-up", "ask chatgpt", "message chatgpt", "ask codex anything":
            hasComposer = true
        default: break
        }
    }

    // An individual button might have a label as well as a help description.
    // Only match entire control labels and delimited status badges in lists.
    mutating func observe(_ label: String, button: Bool = false, enabled: Bool = true) {
        guard !label.isEmpty, label.utf8.count <= 300 else { return }
        let s = label.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        let fields = s.components(separatedBy: Self.separators)
        for field in fields {
            let part = field.trimmingCharacters(in: .whitespacesAndNewlines)
            switch part {
            case "needs input", "needs your input", "waiting for input", "waiting for your input",
                 "waiting for a response", "waiting for your response", "waiting for you",
                 "waiting for approval", "waiting for your approval", "needs approval", "approval required", "approval requested",
                 "needs your approval", "awaiting approval", "awaiting input", "input required",
                 "waiting for permission", "permission requested", "action required",
                 "question for you", "needs an answer", "needs attention", "blocked":
                question = true
            case "running", "working", "in progress", "thinking", "generating", "working…",
                 "thinking…", "working...", "thinking...", "task running", "chat running":
                running = true
                badges = true
            case "ready", "task completed", "turn completed", "finished", "completed", "response ready":
                ready = true
            default:
                if let first = part.first, first.isNumber {
                    let rest = part.drop(while: { $0.isNumber })
                    if let count = Int(part.prefix(part.count - rest.count)), count > 0 {
                        switch rest {
                        case " need input", " needs input", " chat needs input", " chats need input",
                             " tasks need input", " task needs input", " pending questions",
                             " pending question", " pending approvals", " pending approval",
                             " need your input", " waiting for input", " waiting for approval",
                             " chat needs your input", " chats need your input", " awaiting input",
                             " waiting", " needs your input", " needs approval", " need approval":
                            question = true
                        case " running", " chat running", " chats running", " tasks running", " task running",
                             " working", " in progress", " chats in progress", " chat in progress":
                            running = true
                            badges = true
                        case " ready", " chat ready", " chats ready": ready = true
                        default: break
                        }
                    }
                }
            }
        }
        guard button else { return }
        var action = s.trimmingCharacters(in: Self.hints)
        for suffix in [" (esc)", " (enter)", " (return)", " (tab)", " esc", " enter", " return", " tab"] {
            if action.hasSuffix(suffix) { action.removeLast(suffix.count); break }
        }
        // Keyboard-navigable cards may put a number in the option label.
        if let first = action.first?.wholeNumberValue, (1...9).contains(first),
           action.dropFirst().first.map({ " .)\n".contains($0) }) == true {
            numbered.insert(first)
            action = String(action.dropFirst()).trimmingCharacters(in: Self.optionPrefix)
        }
        switch action {
        case "send", "send message", "send prompt", "send now", "send a message", "start dictation",
             "start voice mode", "voice mode", "dictate", "start voice chat":
            hasComposer = true
        case "stop", "stop response", "stop responding", "stop generating", "stop streaming",
             "stop generation", "stop working", "stop task", "stop turn", "stop agent",
             "stop thinking", "stop running", "stop current turn", "stop (esc)", "stop generating (esc)":
            running = true
            stop = true
            hasComposer = true
        case "submit answers", "submit answer", "send answers", "send answer", "answer question",
             "answer questions", "review request", "review approval", "approve command",
             "respond to question", "allow this time", "allow for this session", "approve once",
             "approve for this session", "allow once":
            question = true
        case "allow", "approve", "yes, proceed", "yes": if enabled { allow = true }
        case "deny", "decline", "reject", "no, cancel": if enabled { deny = true }
        case "skip question", "skip questions", "skip this question", "skip all questions",
             "dismiss question", "answer later", "next question", "previous question",
             "submit response", "send response", "answer now", "review questions":
            question = true
        case "skip", "skip all", "skip for now": if enabled { skip = true }
        case "other", "something else", "write my own", "custom answer", "type an answer": other = true
        case "submit", "answer", "respond":
            submit = true
            if enabled { responseButton = true }
        case "continue", "confirm", "next": submit = true
        default: break
        }
    }
    private static let hints = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "↵⏎␣⎋↩⌘⇧⏭⇥↑→…."))
    private static let optionPrefix = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".)"))
    private static let separators = CharacterSet(charactersIn: ",•·\n|—")
}

/// Use monotonic time. Never interpret a lost window or missing permission as completion.
struct RelayState {
    private(set) var light = RelayLight.idle
    private var lastSeen: TimeInterval = -.infinity
    private var readySeen: Bool?
    private var fadeUntil: TimeInterval = -.infinity

    mutating func sample(_ observation: Activity?, at now: TimeInterval) -> RelayLight {
        guard let a = observation else {
            if now - lastSeen >= 6 || (light == .done && now >= fadeUntil) { self = Self() }
            return light
        }
        let freshReady = readySeen == false && a.ready
        readySeen = a.ready
        if a.needsInput {
            light = .attention
            lastSeen = now
        } else if light == .attention && now - lastSeen < 2 && !freshReady {
            // Ignore a short accessibility-tree rebuild while a user picks an answer.
        } else if a.running {
            light = .running
            lastSeen = now
        } else if freshReady || ((light == .running || light == .attention) && now - lastSeen >= 2) {
            if freshReady || a.hasComposer {
                light = .done
                fadeUntil = now + 8
                lastSeen = now
            } else if now - lastSeen >= 6 {
                light = .idle
            }
        } else if light == .done && now >= fadeUntil {
            light = .idle
        }
        return light
    }
}
