import Foundation
import CoreGraphics

/// Only known navigation controls and calculator keys can receive a local press.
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
