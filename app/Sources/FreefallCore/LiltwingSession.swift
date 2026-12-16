import Foundation

/// Context is short lived and bound to a foreground process. Only a user-supplied
/// label can become a follow-up target. Screen content never becomes an instruction.
public struct WingContext {
    private var label: String?
    private var pid: Int32?
    private var expires = 0.0
    public init() {}

    public enum Route: Equatable {
        case request(String), clarify, remember(String), preferences, showHelp
    }

    public mutating func route(_ input: String, pid: Int32, now: Double) -> Route {
        let key = LiltwingTurns.words(input)
        let target = self.pid == pid && now < expires ? label : nil
        self = Self()
        if ["what can i say", "voice help"].contains(key) { return .showHelp }
        if ["open a new chat in codex", "start a new chat in codex", "new chat in codex",
            "open a new chat in code x"].contains(key) {
            return .request("Open Codex, choose New Chat, then focus its empty composer. Stop before typing or sending.")
        }
        if key == "what are my preferences" { return .preferences }
        if key.hasPrefix("remember that ") { return .remember(input) }
        if ["click it","click that","click that button","press it","please click it"].contains(key) {
            guard let target else { return .clarify }
            return .request("Click the " + target + " button")
        }
        for prefix in ["where is the ", "show me the ", "point to the "] where key.hasPrefix(prefix) && key.hasSuffix(" button") {
            let name = String(key.dropFirst(prefix.count).dropLast(7))
            let forbidden = Set(["send","submit","pay","confirm","allow","delete","install","buy","and","then","or"])
            if !name.isEmpty, name.count < 45, forbidden.isDisjoint(with: name.split(separator: " ").map(String.init)) {
                self.pid = pid
                label = name
                expires = now + 30
            }
        }
        return .request(input)
    }
}

/// A small, explicit allowlist for cross-app navigation. Complex workflows
/// continue to use Freefall's planner and its normal approval gate.
public struct WingNavigation {
    public let bundle: String
    public let first: String
    public let next: String
    public let deadline: Double
    private var id: String?
    public private(set) var completed = false

    public init?(_ text: String, now: Double) {
        let key = LiltwingTurns.words(text)
        let browsers = ["safari":"com.apple.Safari", "google chrome":"com.google.Chrome", "chrome":"com.google.Chrome"]
        guard let app = browsers.keys.first(where: { key == "open " + $0 + " and open a new tab" ||
            key == "open " + $0 + " then open a new tab" || key == "open " + $0 + " and open a tab" }) else { return nil }
        bundle = browsers[app]!
        first = app == "safari" ? "open Safari" : "open Google Chrome"
        next = "new tab"
        deadline = now + 15
    }

    public mutating func event(id: String, title: String, status: String) {
        guard title == first else { return }
        if self.id == nil && status == "active" { self.id = id }
        if self.id == id && status == "done" { completed = true }
    }

    public func ready(bundleID: String?, busy: Bool, now: Double) -> Bool {
        completed && !busy && now < deadline && bundleID == bundle
    }
}

/// A receipt is single-use. A stale, edited or ambiguous target cannot be retried.
public struct WingReceipt {
    private var text: String?
    private var deadline = 0.0
    public init() {}
    public mutating func issue(_ value: String, now: Double) {
        text = value.isEmpty ? nil : value
        deadline = now + 30
    }
    public mutating func consume(local: String, remote: String, current: String?, sameEditor: Bool,
                                 buttons: Int, now: Double) -> Bool {
        defer { self = Self() }
        return text != nil && current == text && now < deadline && sameEditor && buttons == 1 &&
            LiltwingTurns.words(local) == "send it" && LiltwingTurns.words(remote) == "send it"
    }
}

public struct WingUsage {
    public private(set) var timestamps: [Double]
    public init(_ saved: [Double] = []) { timestamps = saved }
    public mutating func reserve(at now: Double) -> Bool {
        timestamps.removeAll { now - $0 >= 86400 }
        guard timestamps.count < 95, timestamps.filter({ now - $0 < 60 }).count < 9 else { return false }
        timestamps.append(now)
        return true
    }
}

extension WingContext {
    public static func interrupt(_ text: String) -> Bool {
        let words = LiltwingTurns.words(text)
        return !LiltwingTurns.addressedElsewhere(text) &&
            (words == "liltwing stop" || words.hasSuffix(" liltwing stop") ||
             words == "lilt wing stop" || words.hasSuffix(" lilt wing stop"))
    }
}
