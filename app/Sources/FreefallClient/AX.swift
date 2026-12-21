import AppKit
import ApplicationServices

/// Thin, fail-soft wrapper over the Accessibility API. Every call returns nil
/// or false instead of throwing, so the executor can fall back to events.
public struct AXNode: CustomStringConvertible {
    public let element: AXUIElement

    public init(_ element: AXUIElement) { self.element = element }

    public static func application(pid: pid_t) -> AXNode { AXNode(AXUIElementCreateApplication(pid)) }
    public static var systemWide: AXNode { AXNode(AXUIElementCreateSystemWide()) }

    public func attr(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return err == .success ? value : nil
    }

    public func string(_ name: String) -> String? {
        guard let v = attr(name) else { return nil }
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return nil
    }

    public var role: String { string(kAXRoleAttribute) ?? "" }
    public var subrole: String { string(kAXSubroleAttribute) ?? "" }
    public var title: String { string(kAXTitleAttribute) ?? "" }
    public var identifier: String { string(kAXIdentifierAttribute) ?? "" }
    public var label: String { string(kAXDescriptionAttribute) ?? "" }
    public var value: String? { string(kAXValueAttribute) }
    public var enabled: Bool { (attr(kAXEnabledAttribute) as? Bool) ?? true }
    public var pid: pid_t {
        var p: pid_t = 0
        AXUIElementGetPid(element, &p)
        return p
    }

    public var children: [AXNode] {
        guard let arr = attr(kAXChildrenAttribute) as? [AXUIElement] else { return [] }
        return arr.map(AXNode.init)
    }

    public var parent: AXNode? {
        guard let v = attr(kAXParentAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return AXNode(v as! AXUIElement)
    }

    public var focused: AXNode? {
        guard let v = attr(kAXFocusedUIElementAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return AXNode(v as! AXUIElement)
    }

    public var windows: [AXNode] {
        guard let arr = attr(kAXWindowsAttribute) as? [AXUIElement] else { return [] }
        return arr.map(AXNode.init)
    }

    func node(_ name: String) -> AXNode? {
        guard let v = attr(name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return AXNode(v as! AXUIElement)
    }

    /// Every window we can reach. `AXWindows` can come back empty (for example
    /// while the app's windows sit on another Space), so also try the main and
    /// focused window, the focused element's window, and window children.
    public var allWindows: [AXNode] {
        var out = windows
        let extra = [node(kAXMainWindowAttribute), node(kAXFocusedWindowAttribute), focused?.node(kAXWindowAttribute),
                     focused.flatMap { $0.role == "AXWindow" ? $0 : nil }]
        for case let w? in extra where !out.contains(where: { CFEqual($0.element, w.element) }) { out.append(w) }
        for c in children where c.role == "AXWindow" && !out.contains(where: { CFEqual($0.element, c.element) }) { out.append(c) }
        return out
    }

    /// Frame in Quartz global points (top-left origin).
    public var frame: CGRect? {
        guard let p = attr(kAXPositionAttribute), let s = attr(kAXSizeAttribute) else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        AXValueGetValue(p as! AXValue, .cgPoint, &point)
        AXValueGetValue(s as! AXValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }

    public var actions: [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success, let arr = names as? [String] else { return [] }
        return arr
    }

    public func isSettable(_ name: String) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, name as CFString, &settable) == .success && settable.boolValue
    }

    @discardableResult
    public func perform(_ action: String) -> Bool {
        AXUIElementPerformAction(element, action as CFString) == .success
    }

    @discardableResult
    public func set(_ name: String, _ value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(element, name as CFString, value) == .success
    }

    /// A parameterized attribute (AXRangeForPosition and the like); nil when
    /// the element does not answer it.
    public func attr(_ name: String, _ parameter: CFTypeRef) -> CFTypeRef? {
        var value: CFTypeRef?
        let err = AXUIElementCopyParameterizedAttributeValue(element, name as CFString, parameter, &value)
        return err == .success ? value : nil
    }

    /// Puts the text insertion point where a click at `p` (global points)
    /// would: before the character under it, or after it when `p` is on its
    /// right half (not after a line break: a click right of a line's end
    /// stays on that line); below the last line, at the end of the text;
    /// above the first, at its start. Background clicks only focus a text
    /// element, so without this, words typed after `click` at the end of a
    /// line went in wherever the insertion point was (a document just
    /// opened: its start). False when the element cannot say or set it.
    @discardableResult
    public func placeInsertionPoint(at p: CGPoint) -> Bool {
        guard isSettable(kAXSelectedTextRangeAttribute) else { return false }
        let count = characterCount
        if let count, let edge = edgeIndex(at: p, count: count) { return select(CFRange(location: edge, length: 0)) }
        guard let hit = character(at: p) else { return false }
        if let count, hit.location >= count { return select(CFRange(location: count, length: 0)) }
        var one = CFRange(location: hit.location, length: max(1, hit.length))
        let index = Self.insertionIndex(hit: hit.location, length: one.length, bounds: bounds(of: one),
                                        text: string(for: &one), x: p.x)
        return select(CFRange(location: index, length: 0))
    }

    /// Selects what a double click (a word) or a triple click (a paragraph,
    /// with its line break) at `p` would: background double clicks reached
    /// a text view as events it ignores when not in front, so `type` after
    /// one went in at the insertion point instead of over the word. A click
    /// past the text only moves the insertion point. False when the element
    /// cannot say or set it.
    @discardableResult
    public func selectUnit(at p: CGPoint, clicks: Int) -> Bool {
        guard isSettable(kAXSelectedTextRangeAttribute), let count = characterCount, count > 0 else { return false }
        if edgeIndex(at: p, count: count) != nil { return placeInsertionPoint(at: p) }
        guard let hit = character(at: p) else { return false }
        let index = min(hit.location, count - 1)
        let start = max(0, index - Self.unitWindow)
        var window = CFRange(location: start, length: min(count, index + Self.unitWindow) - start)
        guard let text = string(for: &window),
              let unit = Self.unitRange(in: text, at: index - start, clicks: clicks) else { return false }
        return select(CFRange(location: start + unit.location, length: unit.length))
    }

    /// How far either side of a click `selectUnit` reads to find its word or paragraph.
    static let unitWindow = 4096

    /// The word (`clicks` 2) or paragraph (3) around UTF-16 offset `at` of
    /// `text`, as a text view selects it: off a word, the run of spaces or
    /// the one character there.
    static func unitRange(in text: String, at offset: Int, clicks: Int) -> NSRange? {
        let s = text as NSString
        guard offset >= 0, offset < s.length else { return nil }
        if clicks >= 3 { return s.paragraphRange(for: NSRange(location: offset, length: 0)) }
        var word: NSRange?
        s.enumerateSubstrings(in: NSRange(location: 0, length: s.length), options: [.byWords, .substringNotRequired]) {
            _, r, _, stop in
            if NSLocationInRange(offset, r) { word = r; stop.pointee = true }
            if r.location > offset { stop.pointee = true }
        }
        if let word { return word }
        let blank: (unichar) -> Bool = { $0 == 0x20 || $0 == 0x09 }
        guard blank(s.character(at: offset)) else { return s.rangeOfComposedCharacterSequence(at: offset) }
        var lo = offset, hi = offset + 1
        while lo > 0, blank(s.character(at: lo - 1)) { lo -= 1 }
        while hi < s.length, blank(s.character(at: hi)) { hi += 1 }
        return NSRange(location: lo, length: hi - lo)
    }

    var characterCount: Int? { (attr(kAXNumberOfCharactersAttribute) as? NSNumber)?.intValue }

    /// The character a point lands on, as the element answers AXRangeForPosition.
    func character(at p: CGPoint) -> CFRange? {
        var point = p
        guard let pv = AXValueCreate(.cgPoint, &point),
              let raw = attr(kAXRangeForPositionParameterizedAttribute, pv), CFGetTypeID(raw) == AXValueGetTypeID()
        else { return nil }
        var hit = CFRange()
        guard AXValueGetValue(raw as! AXValue, .cfRange, &hit), hit.location >= 0 else { return nil }
        return hit
    }

    /// For a point below the text's last line, its end; above the first
    /// line, its start; else nil. Asked before AXRangeForPosition, which
    /// TextEdit answers with the first character for the empty page below
    /// the text.
    func edgeIndex(at p: CGPoint, count: Int) -> Int? {
        guard count > 0 else { return 0 }
        if let last = bounds(of: CFRange(location: count - 1, length: 1)), last.height > 0, p.y > last.maxY { return count }
        if let first = bounds(of: CFRange(location: 0, length: 1)), first.height > 0, p.y < first.minY { return 0 }
        return nil
    }

    func string(for range: inout CFRange) -> String? {
        guard let rv = AXValueCreate(.cfRange, &range) else { return nil }
        return attr(kAXStringForRangeParameterizedAttribute, rv) as? String
    }

    func select(_ range: CFRange) -> Bool {
        var r = range
        guard let rv = AXValueCreate(.cfRange, &r) else { return false }
        return set(kAXSelectedTextRangeAttribute, rv)
    }

    /// Where the characters in `range` are drawn (global points), if the element says.
    func bounds(of range: CFRange) -> CGRect? {
        var r = range
        guard let rv = AXValueCreate(.cfRange, &r), let b = attr(kAXBoundsForRangeParameterizedAttribute, rv),
              CFGetTypeID(b) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        return AXValueGetValue(b as! AXValue, .cgRect, &rect) ? rect : nil
    }

    /// Where the insertion point goes for a click at `x` on the character(s)
    /// at `hit` (`length` long, drawn in `bounds`, reading `text`).
    static func insertionIndex(hit: Int, length: Int, bounds: CGRect?, text: String?, x: CGFloat) -> Int {
        if let text, text.contains(where: \.isNewline) { return hit }  // right of a line's end: that line
        guard let b = bounds, b.width > 0, x > b.midX else { return hit }
        return hit + max(1, length)
    }

    /// Hit test. On an application element the app itself answers, so this
    /// works even when other windows cover the point.
    public func element(at point: CGPoint) -> AXNode? {
        var out: AXUIElement?
        guard AXUIElementCopyElementAtPosition(element, Float(point.x), Float(point.y), &out) == .success, let e = out else {
            return nil
        }
        return AXNode(e)
    }

    /// Hit test with a fallback: when the app does not answer the hit test
    /// (seen right after launch), walk its windows for the smallest element
    /// whose frame holds the point.
    public func elementOrDeepest(at p: CGPoint) -> AXNode? {
        // Inactive apps can answer with an element that does not hold the point
        // (often their menu bar); ignore such hits.
        let hit = element(at: p).flatMap { h -> AXNode? in
            guard h.role != "AXApplication" else { return h }
            return (h.frame?.contains(p) ?? false) ? h : nil
        }
        // A hit on a leaf is final; a hit on a container (window, group) is
        // refined by walking down, because some apps answer coarse hit tests
        // when their window is not on the current Space.
        let containers: Set<String> = ["AXApplication", "AXWindow", "AXGroup", "AXScrollArea", "AXSplitGroup", "AXLayoutArea"]
        if let h = hit, !containers.contains(h.role) { return h }
        var best: (AXNode, CGFloat)?
        let roots = hit.map { $0.role == "AXApplication" ? allWindows : [$0] } ?? allWindows
        var stack = roots.filter { $0.frame?.contains(p) ?? false }
        var seen = 0
        while let n = stack.popLast(), seen < 3000 {
            seen += 1
            guard let f = n.frame, f.contains(p) else { continue }
            let area = f.width * f.height
            if best == nil || area <= best!.1 { best = (n, area) }
            stack.append(contentsOf: n.children)
        }
        return best?.0
    }

    /// Depth-first search, bounded so a huge tree cannot stall the executor.
    public func first(maxNodes: Int = 4000, where match: (AXNode) -> Bool) -> AXNode? {
        var stack = [self]
        var seen = 0
        while let n = stack.popLast(), seen < maxNodes {
            seen += 1
            if match(n) { return n }
            stack.append(contentsOf: n.children.reversed())
        }
        return nil
    }

    public static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox"]
    public static let pressRoles: Set<String> = [
        "AXButton", "AXCheckBox", "AXRadioButton", "AXMenuItem", "AXMenuButton", "AXPopUpButton",
        "AXLink", "AXDisclosureTriangle", "AXMenuBarItem", "AXTab",
    ]

    public var isText: Bool { Self.textRoles.contains(role) }
    public var isPressable: Bool { Self.pressRoles.contains(role) || actions.contains(kAXPressAction) && role != "AXWindow" }

    /// A password field (NSSecureTextField reports role AXTextField with
    /// subrole AXSecureTextField). Its value is never read back or reported.
    public var isSecure: Bool { AXSearch.isSecure(role: role, subrole: subrole) }

    public var summary: [String: String] {
        var d = ["role": role]
        if !title.isEmpty { d["title"] = title }
        if !identifier.isEmpty { d["id"] = identifier }
        if !label.isEmpty { d["label"] = label }
        if !isSecure, let v = value, !v.isEmpty { d["value"] = String(v.prefix(200)) }
        return d
    }

    public var description: String {
        let name = [title, label, identifier].first(where: { !$0.isEmpty }) ?? ""
        return "\(role)\(name.isEmpty ? "" : " '\(name)'")\(value.map { " value='\($0.prefix(60))'" } ?? "")"
    }
}

public enum AXPermission {
    public static var trusted: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt only when `prompt` is true.
    public static func check(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }
}

/// Finding running apps by name or bundle id.
public enum Apps {
    public static func find(_ nameOrBundle: String) -> NSRunningApplication? {
        let q = nameOrBundle.lowercased()
        let apps = NSWorkspace.shared.runningApplications
        return apps.first { $0.bundleIdentifier?.lowercased() == q }
            ?? apps.first { $0.localizedName?.lowercased() == q }
            ?? apps.first { $0.executableURL?.lastPathComponent.lowercased() == q }
    }

    public static var frontmost: NSRunningApplication? { NSWorkspace.shared.frontmostApplication }

    /// The app that owns the on-screen window under a global point.
    public static func pidAt(_ p: CGPoint, excluding: Set<pid_t> = []) -> pid_t? {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for w in info {
            guard let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
                let pid = w[kCGWindowOwnerPID as String] as? pid_t, !excluding.contains(pid),
                let b = w[kCGWindowBounds as String] as? [String: CGFloat]
            else { continue }
            let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
            if r.contains(p) { return pid }
        }
        return nil
    }
}
