import AppKit
import ApplicationServices

/// Read-only. Keep only aggregate flags and counts. Never request AXValue,
/// selected text, contents of text controls, a screenshot or an action.
struct ChatStatus {
    enum Source: String {
        case permission = "Accessibility permission needed"
        case closed = "ChatGPT is closed"
        case noWindow = "No ChatGPT window available"
        case noLabels = "No status controls exposed"
        case visible = "Following ChatGPT controls"
        case limited = "Partial view of ChatGPT"
        case paused = "Paused"
    }
    var source: Source
    var activity: Activity?
    var controls = 0

    private static let structure = [kAXRoleAttribute, kAXChildrenAttribute] as CFArray
    private static let details = [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute,
                                  kAXEnabledAttribute] as CFArray
    private static let placeholder = ["AXPlaceholderValue"] as CFArray
    private static let leaves: Set<String> = [
        "AXStaticText", "AXTextArea", "AXTextField", "AXComboBox", "AXHeading", "AXParagraph",
        "AXMenuBar", "AXMenu", "AXScrollBar", "AXCode", "AXTable", "AXArticle", "AXCell",
        "AXRadioButton", "AXCheckBox", "AXSlider", "AXMenuItem", "AXIncrementor"
    ]
    private static let indicators: Set<String> = [
        "AXButton", "AXPopUpButton", "AXMenuButton", "AXImage", "AXProgressIndicator",
        "AXBusyIndicator", "AXLink", "AXGroup", "AXRow", "AXTab", "AXListItem", "AXStatusItem"
    ]

    private static func attributes(_ node: AXUIElement, _ keys: CFArray) -> [Any]? {
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(node, keys, [], &values) == .success,
              let values = values as? [Any], values.count == CFArrayGetCount(keys) else { return nil }
        return values
    }

    static func read() -> ChatStatus {
        guard AXIsProcessTrusted() else { return ChatStatus(source: .permission) }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex")
        guard let app = apps.first(where: { !$0.isTerminated }) else { return ChatStatus(source: .closed) }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.18)
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &result) == .success,
              let windows = result as? [AXUIElement], !windows.isEmpty else {
            return ChatStatus(source: .noWindow)
        }
        var found = Array(repeating: Activity(), count: min(windows.count, 10))
        var controls = 0
        var visits = 0
        var partial = windows.count > 10
        let clock = ProcessInfo.processInfo
        let deadline = clock.systemUptime + 0.85
        // Walk both edges of each group first. This reaches the sidebar and the
        // composer without descending through a long conversation first.
        struct Node {
            let index: Int
            let element: AXUIElement
            let inDocument: Bool
            let depth: Int
        }
        var stack = windows.prefix(10).enumerated().map { Node(index: $0.offset, element: $0.element, inDocument: false, depth: 0) }
        while let node = stack.popLast() {
            if visits >= 1650 || clock.systemUptime > deadline { partial = true; break }
            visits += 1
            guard node.depth < 60, let pair = attributes(node.element, structure),
                  let role = pair[0] as? String else { continue }
            if role == "AXTextArea" || role == "AXTextField" {
                // Match the built-in placeholder only. Never read entered text.
                if let label = attributes(node.element, placeholder)?.first as? String {
                    found[node.index].observePlaceholder(label)
                }
            }
            if leaves.contains(role) { continue }
            // Ignore embedded documents and previews in the desktop app.
            if role == "AXWebArea" && node.inDocument { continue }
            let inDocument = role == "AXWebArea" || node.inDocument
            let button = role == "AXButton" || role == "AXPopUpButton" || role == "AXMenuButton"
            if indicators.contains(role), let data = attributes(node.element, details) {
                let enabled = data[3] as? Bool ?? true
                var labeled = false
                for value in data.prefix(3) {
                    guard let name = value as? String, !name.isEmpty else { continue }
                    labeled = true
                    found[node.index].observe(name, button: button, enabled: enabled)
                }
                if button && labeled { controls += 1 }
            }
            if button || role == "AXImage" { continue }
            guard let children = pair[1] as? [AXUIElement], !children.isEmpty else { continue }
            let half = (children.count + 1) / 2
            let edge = min(half, 50)
            if half > edge { partial = true }
            for i in (0..<edge).reversed() {
                let j = children.count - i - 1
                if i != j { stack.append(Node(index: node.index, element: children[i], inDocument: inDocument, depth: node.depth+1)) }
                stack.append(Node(index: node.index, element: children[j], inDocument: inDocument, depth: node.depth+1))
            }
        }
        let activity = Activity.combine(found, partial: partial)
        guard controls > 0 || activity.running || activity.needsInput || activity.ready else {
            return ChatStatus(source: .noLabels)
        }
        return ChatStatus(source: partial ? .limited : .visible, activity: activity, controls: controls)
    }
}
