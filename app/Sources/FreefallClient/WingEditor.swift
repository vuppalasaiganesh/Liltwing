import AppKit
import ApplicationServices
import FreefallCore

/// Exact AX identity, never a screen coordinate or a simulated Return key.
public struct WingEditor {
    private let app: AXNode
    private let window: AXNode
    private let field: AXNode
    private let pid: pid_t

    public init?() {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        let app = AXNode.application(pid: pid)
        AXUIElementSetMessagingTimeout(app.element, 0.3)
        guard let window = app.node(kAXFocusedWindowAttribute), let field = app.focused,
              field.pid == pid, field.isSettable(kAXValueAttribute) else { return nil }
        self.app = app
        self.window = window
        self.field = field
        self.pid = pid
        guard matches("") else { return nil }
    }

    public func matches(_ value: String) -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let w = app.node(kAXFocusedWindowAttribute), CFEqual(w.element, window.element),
              let f = app.focused, CFEqual(f.element, field.element),
              ["AXTextArea", "AXTextField"].contains(f.role), f.enabled,
              f.subrole != "AXSecureTextField", (f.attr("AXProtectedContent") as? Bool) != true,
              f.value == value else { return false }
        return true
    }

    func insert(_ value: String, backend: Executor) -> Bool {
        guard backend.targetPID(at: nil) == pid, matches("") else { return false }
        return field.set(kAXValueAttribute, value as CFString)
    }

    public var isCodex: Bool {
        NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.openai.codex" && field.role == "AXTextArea"
    }

    /// Stop at a web or window boundary. An ambiguous composer is never submitted.
    public func sendButton() -> AXNode? {
        guard isCodex else { return nil }
        var node = field
        for _ in 0..<7 {
            guard let parent = node.parent, !["AXWindow","AXWebArea","AXApplication"].contains(parent.role) else { break }
            node = parent
            var pending = [parent], candidates: [AXNode] = []
            var count = 0
            while let item = pending.popLast() {
                count += 1
                if count > 90 { return nil }
                if item.role == "AXButton" {
                    if item.pid == pid && item.enabled && item.actions.contains(kAXPressAction) &&
                        [item.title,item.label].contains(where: { ["send","send message","send prompt"].contains($0.lowercased()) }) {
                        candidates.append(item)
                    }
                } else if !["AXTextArea","AXTextField","AXWebArea"].contains(item.role) {
                    pending.append(contentsOf: item.children)
                }
            }
            if !candidates.isEmpty { return candidates.count == 1 ? candidates.first : nil }
        }
        return nil
    }
}
