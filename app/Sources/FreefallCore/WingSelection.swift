import Foundation
import CoreGraphics

/// Whitelist for proximity snapping. Direct hits use WingHit instead.
public enum WingSelection {
    public static let apps = ["com.apple.Safari", "com.apple.finder", "com.apple.Preview", "com.apple.calculator"]
    public static func permits(app: String, name: String, toolbar: Bool) -> Bool {
        let key = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard apps.contains(app) else { return false }
        if app == "com.apple.calculator" {
            return ["0","1","2","3","4","5","6","7","8","9",".","+","−","×","÷","=",
                    "plus","minus","multiply","divide","equals","decimal point"].contains(key)
        }
        return toolbar && ["back","forward","go back","go forward","new tab","search","show sidebar",
                           "hide sidebar","zoom in","zoom out","next page","previous page"].contains(key)
    }

    public static func voice(_ text: String) -> Bool {
        ["click that", "click it", "select that", "hey liltwing click that",
         "hey lilt wing click that"].contains(LiltwingTurns.words(text))
    }

    /// Re-read the target after confirmation, then check cancellation after
    /// any potentially slow platform queries. A failed action is never retried.
    public static func press<T>(resolve: () -> T?, matches: (T) -> Bool,
                                visible: (T) -> Bool, allowed: () -> Bool,
                                perform: (T) -> Bool) -> Bool {
        guard allowed(), let fresh = resolve(), matches(fresh), visible(fresh),
              allowed() else { return false }
        return perform(fresh)
    }

    /// Local assist for 12–44 point controls. Rank every sibling, even
    /// disabled or blocked ones. A tie, overlap or incomplete layout abstains.
    public static func smallTarget(_ frames: [CGRect], to gaze: CGPoint, grid: CGRect) -> Int? {
        guard frames.count <= 32, frames.allSatisfy({ !$0.isEmpty && !$0.isInfinite && !$0.isNull }),
              let i = nearest(frames,to:gaze,grid:grid) else { return nil }
        let r = frames[i]
        guard grid.contains(r), (12...44).contains(r.width), (12...44).contains(r.height),
              !frames.indices.contains(where:{ $0 != i && frames[$0].intersects(r) }) else { return nil }
        let dx = max(0,r.minX-gaze.x,gaze.x-r.maxX)
        let dy = max(0,r.minY-gaze.y,gaze.y-r.maxY)
        if hypot(dx,dy) <= 24 { return i }
        // A wider capture area is reserved for sparse groups. Keep the
        // display-relative cap in nearest, and leave a full guard band
        // around every other sibling, including unavailable actions.
        guard frames.count > 1, hypot(dx,dy) <= 72,
              !frames.indices.contains(where: {
                  $0 != i && r.insetBy(dx:-160,dy:-160).intersects(frames[$0])
              }) else { return nil }
        return i
    }

    /// Distances in display points. Include blocked controls in ranking so that
    /// looking at one cannot redirect the action to a more distant allowed one.
    public static func nearest(_ frames: [CGRect], to gaze: CGPoint, grid: CGRect) -> Int? {
        guard grid.contains(gaze), grid.width > 0, grid.height > 0 else { return nil }
        let radius = min(80, min(grid.width,grid.height) * 0.09)
        var best = Double.infinity, second = Double.infinity
        var index: Int?
        for (i,r) in frames.enumerated() where !r.isEmpty {
            let dx = max(0, r.minX - gaze.x, gaze.x - r.maxX)
            let dy = max(0, r.minY - gaze.y, gaze.y - r.maxY)
            let distance = hypot(dx,dy)
            if distance < best { second = best; best = distance; index = i }
            else { second = min(distance,second) }
        }
        guard best <= radius, second - best >= 14 else { return nil }
        return index
    }
}

/// A single token represents one uninterrupted highlight. Inputs from different
/// sensors compete for the same token. Successful consumption invalidates both.
public struct WingDwell {
    public init() {}
    private var identity: UUID?
    private var since = 0.0, last = 0.0, cooldown = 0.0, issued = 0.0
    public private(set) var ticket: UUID?
    public mutating func observe(_ id: UUID?, now: Double) {
        if id == nil || id != identity || now < last || now - last >= 0.5 || now < cooldown {
            ticket = nil
            identity = id
            since = now
        } else if now - since >= 0.55 && ticket == nil { ticket = UUID(); issued = now }
        last = now
    }
    /// The level detector waits for three 40 ms chunks. Require the same
    /// highlight to have been present before the first chunk arrived.
    public func speechTicket(now: Double) -> UUID? {
        guard now - issued >= 0.16, now >= last, now - last < 0.5 else { return nil }
        return ticket
    }
    public mutating func consume(_ token: UUID?, now: Double) -> Bool {
        guard let token, ticket == token, now >= last, now - last < 0.5 else { return false }
        ticket = nil; identity = nil; cooldown = now + 1.2
        return true
    }
}

/// Process the path from the frontmost hit point up to its focused window.
/// A child label or icon can belong to a link. Never jump past another control.
public struct WingHit {
    public let role: String
    let subrole: String
    let names: [String]
    let url: String?
    let enabled, pressable, protected: Bool

    public init(_ role: String, subrole: String = "", names: [String] = [], url: String? = nil,
                enabled: Bool = true, pressable: Bool = false, protected: Bool = false) {
        self.role = role; self.subrole = subrole
        self.names = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        self.url = url; self.enabled = enabled; self.pressable = pressable; self.protected = protected
    }

    public struct Match: Equatable {
        public let index: Int
        public let name: String
        public let repeatRequired: Bool
        public let document: String?
        public let destination: String?
        let labels: [String]
        let role, subrole: String
    }

    private static let actions: Set<String> = [
        "AXButton","AXLink","AXCheckBox","AXRadioButton","AXTab","AXMenuButton",
        "AXPopUpButton","AXDisclosureTriangle","AXSwitch","AXMenuItem","AXCell","AXRow"
    ]
    private static let excluded: Set<String> = [
        "AXSheet","AXDialog","AXTextField","AXTextArea","AXSecureTextField","AXComboBox",
        "AXPasswordField","AXAlert","AXSystemDialog","AXCloseButton","AXMinimizeButton",
        "AXFullScreenButton","AXZoomButton","AXToolbarButton","AXSlider","AXScrollBar"
    ]
    private static let sensitive = Set("""
        send submit delete remove trash erase destroy discard pay buy purchase checkout order subscribe
        transfer wire withdraw accept agree approve authorize allow grant consent confirm sign login logout
        password passkey unlock install download upload share publish post invite join execute run reset
        save apply redeem donate cancel disconnect disable enable block report unsubscribe update quit close
        """.split(whereSeparator: { $0.isWhitespace }).map(String.init))
    private static let navigation: Set<String> = [
        "home","back","forward","go back","go forward","next","previous","next page","previous page",
        "search","new tab","show sidebar","hide sidebar","zoom in","zoom out","help","about","learn more",
        "read more","show more","show less","expand","collapse","play","pause","mute","unmute","refresh",
        "reload","overview","documentation","details","contents","menu","library","history"
    ]
    public static func safeURL(_ raw: String) -> Bool {
        guard let u = URLComponents(string: raw), let scheme = u.scheme?.lowercased(),
              ["https","http"].contains(scheme), u.host?.isEmpty == false,
              u.user == nil, u.password == nil else { return false }
        return sensitive.isDisjoint(with: LiltwingTurns.words(u.path + " " + (u.query ?? "") + " " + (u.fragment ?? "")).split(separator:" ").map(String.init))
    }
    public static func emptyGroup(_ path: [Self]) -> Bool {
        path.first?.role == "AXGroup" && path.last?.role == "AXWindow" &&
        path.allSatisfy { !$0.pressable && !$0.protected && !excluded.contains($0.subrole) &&
            ["AXGroup","AXWebArea","AXScrollArea","AXSplitGroup","AXWindow"].contains($0.role) }
    }
    public static func permitsApp(_ app: String) -> Bool {
        !app.isEmpty && !["dev.liltwing.mac","com.apple.systempreferences","com.apple.SecurityAgent",
                          "com.apple.Passwords","com.apple.keychainaccess","com.apple.loginwindow"].contains(app)
    }
    public static func match(_ path: [Self], app: String) -> Match? {
        guard permitsApp(app),
              path.count <= 36, path.last?.role == "AXWindow",
              !path.contains(where: { $0.protected || excluded.contains($0.role) || excluded.contains($0.subrole) })
        else { return nil }
        let web = path.filter { $0.role == "AXWebArea" }
        // Browsers may mirror a parent link's press action onto its text or image.
        // Skip that duplicate only when we can still validate the parent itself.
        guard web.count <= 1, let index = path.firstIndex(where: {
            actions.contains($0.role) || ($0.pressable && !["AXStaticText","AXImage"].contains($0.role))
        }) else { return nil }
        let node = path[index]
        guard actions.contains(node.role), node.pressable, node.enabled,
              !path.dropFirst(index+1).contains(where: { actions.contains($0.role) && $0.pressable }) else { return nil }
        let labels = node.names + path.prefix(index).flatMap(\.names)
        guard let name = labels.first, labels.allSatisfy({ label in
            let words = LiltwingTurns.words(label.precomposedStringWithCompatibilityMapping)
            return label.count <= 120 && !label.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
                && sensitive.isDisjoint(with: words.split(separator:" ").map(String.init))
        }) else { return nil }
        if path.prefix(index).contains(where: { $0.url != nil && $0.url != node.url }) { return nil }
        if let url = node.url, !safeURL(url) { return nil }
        if node.role == "AXLink" && node.url == nil { return nil }
        if let doc = web.first?.url, !safeURL(doc) { return nil }
        let key = LiltwingTurns.words(name)
        let known = (["AXButton","AXLink","AXTab"].contains(node.role) && navigation.contains(key)) ||
            (web.isEmpty && WingSelection.permits(app: app, name: name, toolbar: path.contains { $0.role == "AXToolbar" }))
        guard !key.isEmpty || known else { return nil }
        let ordinaryLink = node.role == "AXLink" && node.url != nil && !key.isEmpty
        return Match(index: index, name: name, repeatRequired: !(known || ordinaryLink),
                     document: web.first?.url, destination: node.url, labels: labels, role: node.role, subrole: node.subrole)
    }
}

/// Confirmation belongs to one uninterrupted highlight. A second independent
/// pinch (release required) or fresh utterance is needed for unfamiliar controls.
public struct WingIntent {
    public enum Input { case voice, pinch }
    private var source: Input?
    private var pending: UUID?
    private var deadline = 0.0
    public init() {}
    public mutating func confirm(_ ticket: UUID, via: Input, repeatRequired: Bool, now: Double) -> Bool {
        if repeatRequired && (pending != ticket || now >= deadline) {
            source = via; pending = ticket; deadline = now + 5
            return false
        }
        guard !repeatRequired || source == via else { return false }
        self = Self()
        return true
    }
    public func waiting(_ ticket: UUID, now: Double) -> Bool { pending == ticket && now < deadline }
}

/// Keep listening while Apple Speech finalizes the previous short command.
/// Each clip retains its original highlight. Never rebind it to a new target.
public struct WingCommandBuffer {
    public struct Clip {
        public let pcm: Data
        public let token: UUID?
        public let finished: Double
    }
    private var clips = LiltwingClips(shortCommands:true)
    private var token: UUID?
    private var queued: [Clip] = []
    public init() {}
    public mutating func append(_ data: Data, now: Double, ticket: () -> UUID?) {
        let wasCollecting = clips.collecting
        let pcm = clips.push(data)
        if !wasCollecting && clips.collecting { token = ticket() }
        guard let pcm else { return }
        defer { token = nil }
        guard pcm.count <= 4*48000 else { return }
        if queued.count >= 2 { queued.removeFirst() }
        queued.append(Clip(pcm:pcm,token:token,finished:now))
    }
    public mutating func next(now: Double) -> Clip? {
        while !queued.isEmpty {
            let clip = queued.removeFirst()
            if (0...2).contains(now-clip.finished) { return clip }
        }
        return nil
    }
}
