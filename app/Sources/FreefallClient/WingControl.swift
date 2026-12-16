import AppKit
import FreefallCore

/// Bound to the front window and a specific AX element, never a coordinate click.
public struct WingControl {
    public let id = UUID()
    public let frame: CGRect
    public let name: String
    private let window, button: AXNode
    private let pid: pid_t

    public func same(_ other: WingControl) -> Bool {
        pid == other.pid && frame == other.frame && name == other.name &&
        CFEqual(window.element,other.window.element) && CFEqual(button.element,other.button.element)
    }

    private func visible() -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let focused = AXNode.application(pid: pid).node(kAXFocusedWindowAttribute),
              CFEqual(focused.element,window.element),
              var hit = AXNode.systemWide.element(at: CGPoint(x: frame.midX,y: frame.midY)) else { return false }
        for _ in 0..<4 {
            if CFEqual(hit.element,button.element) { return true }
            guard let parent = hit.parent else { break }
            hit = parent
        }
        return false
    }

    public static func resolve(gaze: CGPoint, grid: CGRect) -> Self? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication,
              let bundle = app.bundleIdentifier, WingSelection.apps.contains(bundle) else { return nil }
        let pid = app.processIdentifier
        let root = AXNode.application(pid: pid)
        AXUIElementSetMessagingTimeout(root.element, 0.06)
        guard let window = root.node(kAXFocusedWindowAttribute), window.subrole == "AXStandardWindow",
              window.attr(kAXModalAttribute) as? Bool != true,
              let rect = window.frame, rect.contains(gaze) else { return nil }
        let calc = bundle == "com.apple.calculator"
        let deadline = ProcessInfo.processInfo.systemUptime + 0.12
        var stack = [(window,false,0)], frames: [CGRect] = [], options: [Self?] = []
        var visited = 0
        while let (node,toolbar,depth) = stack.popLast() {
            visited += 1
            guard visited <= 240, ProcessInfo.processInfo.systemUptime < deadline else { return nil }
            let role = node.role
            if ["AXSheet","AXDialog"].contains(role) { return nil }
            if ["AXWebArea","AXScrollArea","AXTable","AXOutline","AXList"].contains(role) { continue }
            if ["AXButton","AXMenuButton","AXPopUpButton","AXCheckBox","AXRadioButton","AXTextField","AXComboBox"].contains(role) {
                guard let frame = node.frame, !frame.isEmpty, rect.intersects(frame) else { continue }
                frames.append(frame)
                var allowed: Self?
                if role == "AXButton", (calc || toolbar), rect.contains(frame), grid.contains(frame),
                   node.pid == pid, node.attr(kAXEnabledAttribute) as? Bool == true,
                   node.actions.contains(kAXPressAction) {
                    let names = [node.title,node.label].filter { !$0.isEmpty }
                    if let name = names.first, names.allSatisfy({ WingSelection.permits(app: bundle, name: $0, toolbar: toolbar) }) {
                        allowed = Self(frame: frame, name: name, window: window, button: node, pid: pid)
                    }
                }
                options.append(allowed)
            } else if depth < 10 && (calc || toolbar || depth == 0 || ["AXToolbar","AXGroup","AXSplitGroup"].contains(role)) {
                for child in node.children { stack.append((child,toolbar || role == "AXToolbar",depth+1)) }
            }
        }
        guard let i = WingSelection.nearest(frames,to: gaze,grid: grid),
              let control = options[i], control.visible() else { return nil }
        return control
    }

    public func press(gaze: CGPoint, grid: CGRect, stillAllowed: () -> Bool) -> Bool {
        WingSelection.press(resolve: { Self.resolve(gaze: gaze,grid: grid) },
                            matches: same, visible: { $0.visible() }, allowed: stillAllowed,
                            perform: { $0.button.perform(kAXPressAction) })
    }
}
