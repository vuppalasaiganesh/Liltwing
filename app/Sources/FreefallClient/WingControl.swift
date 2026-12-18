import AppKit
import FreefallCore

/// Bound to the front window and a specific AX element, never a coordinate click.
public struct WingControl {
    public private(set) var id = UUID()
    public let frame: CGRect
    public let name: String
    private let window, button: AXNode
    private let match: WingHit.Match?
    private let web: AXNode?
    public var repeatRequired: Bool { match?.repeatRequired ?? false }
    private func sameDocument(_ other: WingControl) -> Bool {
        if let web, let rhs = other.web { return CFEqual(web.element,rhs.element) }
        return web == nil && other.web == nil
    }
    private let pid: pid_t

    public func continuing(_ previous: WingControl) -> WingControl? {
        guard previous.same(self) else { return nil }
        var copy = self
        copy.id = previous.id
        return copy
    }

    public func same(_ other: WingControl) -> Bool {
        match == other.match && sameDocument(other) && pid == other.pid && WingMotion.follows(frame,other.frame) && name == other.name &&
        CFEqual(window.element,other.window.element) && CFEqual(button.element,other.button.element)
    }

    private func visible() -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let focused = AXNode.application(pid: pid).node(kAXFocusedWindowAttribute),
              CFEqual(focused.element,window.element),
              var hit = AXNode.systemWide.element(at: CGPoint(x: frame.midX,y: frame.midY)) else { return false }
        for _ in 0..<12 {
            if CFEqual(hit.element,button.element) { return true }
            guard let parent = hit.parent else { break }
            hit = parent
        }
        return false
    }

    public static func resolve(gaze: CGPoint, grid: CGRect) -> Self? {
        resolve(gaze:gaze,grid:grid,directOnly:false)
    }

    private static func resolve(gaze: CGPoint, grid: CGRect, directOnly: Bool) -> Self? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication,
              let bundle = app.bundleIdentifier, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        let pid = app.processIdentifier
        let root = AXNode.application(pid: pid)
        AXUIElementSetMessagingTimeout(root.element, 0.06)
        guard let window = root.node(kAXFocusedWindowAttribute), window.subrole == "AXStandardWindow",
              window.attr(kAXModalAttribute) as? Bool != true,
              let rect = window.frame, rect.contains(gaze) else { return nil }
        // Use the system hit test, including browser accessibility trees. Reading
        // only the ancestor path avoids enumerating an entire page or document.
        let system = AXNode.systemWide
        guard var current = system.element(at: gaze), current.pid == pid else { return nil }
        var nodes: [AXNode] = [], path: [WingHit] = []
        var web: AXNode?
        let limit = ProcessInfo.processInfo.systemUptime + 0.16
        for _ in 0..<36 {
            guard current.pid == pid, ProcessInfo.processInfo.systemUptime < limit else { return nil }
            AXUIElementSetMessagingTimeout(current.element, 0.06)
            let role = current.role
            guard !role.isEmpty else { return nil }
            nodes.append(current)
            if role == "AXWindow" {
                guard CFEqual(current.element,window.element) else { return nil }
                path.append(WingHit(role))
                break
            }
            let subrole = current.subrole
            if ["AXTextField","AXTextArea","AXSecureTextField"].contains(role) || subrole == "AXSecureTextField" ||
                current.attr("AXProtectedContent") as? Bool == true { return nil }
            if role == "AXWebArea" { web = current }
            let pressable = current.actions.contains(kAXPressAction)
            let named = pressable || role == "AXStaticText" || role == "AXImage"
            var labels = named ? [current.title,current.label] : []
            if role == "AXStaticText" { labels.append(current.value ?? "") }
            let url = (pressable || role == "AXWebArea") ? current.attr(kAXURLAttribute) : nil
            path.append(WingHit(role, subrole: subrole, names: labels,
                                url: (url as? URL)?.absoluteString ?? (url as? String),
                                enabled: (current.attr(kAXEnabledAttribute) as? Bool) ?? (role == "AXLink"),
                                pressable: pressable))
            guard let parent = current.parent else { return nil }
            current = parent
        }
        guard path.last?.role == "AXWindow" else { return nil }
        if let hit = WingHit.match(path,app: bundle) {
            let node = nodes[hit.index]
            guard let frame = node.frame, !frame.isEmpty, frame.contains(gaze),
                  rect.contains(frame), grid.contains(frame), frame.width * frame.height <= grid.width * grid.height * 0.45
            else { return nil }
            let control = Self(frame: frame,name: hit.name,window: window,button: node,match: hit,web: web,pid: pid)
            return control.visible() ? control : nil
        }
        guard !directOnly else { return nil }
        // Only empty group space may acquire a small sibling. Never redirect
        // text, images, blocked controls or an unknown hit. Re-hit the center
        // through the full direct path, including label and URL checks.
        if let group = nodes.first, group.role == "AXGroup", bundle != "com.apple.calculator",
           WingHit.emptyGroup(path),
           WingHit.permitsApp(bundle) {
            var count: CFIndex = 0
            guard AXUIElementGetAttributeValueCount(group.element,kAXChildrenAttribute as CFString,&count) == .success,
                  count > 0, count <= 32 else { return nil }
            let children = group.children
            guard children.count == count else { return nil }
            var frames: [CGRect] = []
            for child in children {
                guard ProcessInfo.processInfo.systemUptime < limit, let frame = child.frame else { return nil }
                frames.append(frame)
            }
            guard let i = WingSelection.smallTarget(frames,to:gaze,grid:grid),
                  ["AXButton","AXLink"].contains(children[i].role),
                  ProcessInfo.processInfo.systemUptime < limit else { return nil }
            let r = frames[i]
            guard let hit = resolve(gaze:CGPoint(x:r.midX,y:r.midY),grid:grid,directOnly:true),
                  !hit.repeatRequired, hit.pid == pid, hit.frame == r,
                  CFEqual(hit.window.element,window.element), CFEqual(hit.button.element,children[i].element),
                  (web == nil && hit.web == nil) || (web != nil && hit.web != nil && CFEqual(web?.element,hit.web?.element))
            else { return nil }
            return hit
        }
        // Existing restricted toolbar and calculator fallback.
        let calc = bundle == "com.apple.calculator"
        guard WingSelection.apps.contains(bundle), web == nil,
              calc || path.contains(where: { $0.role == "AXToolbar" }),
              path.allSatisfy({ ["AXGroup","AXWindow","AXToolbar","AXSplitGroup"].contains($0.role) }),
              !nodes.contains(where: { $0.actions.contains(kAXPressAction) }) else { return nil }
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
                        allowed = Self(frame: frame, name: name, window: window, button: node, match: nil, web: nil, pid: pid)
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
