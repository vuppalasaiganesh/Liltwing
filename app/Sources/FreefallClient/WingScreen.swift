import Foundation

/// How much of the screen Wing shows the model each step (Settings > General).
/// Freefall sends one screenshot per step; Wing sends the last two by default,
/// so the model can see what just changed (a page loading, a menu opening),
/// and up to four. The newest one is always the one it clicks on.
public enum WingScreen {
    public static let framesKey = "framesPerStep"
    public static let detailKey = "screenDetail"
    public static let frameChoices = [1, 2, 3, 4]
    /// Long edge of each screenshot in pixels. Sharper reads small text better
    /// but costs more tokens per step.
    public static let detailChoices = [(1280, "Standard"), (1600, "Sharp"), (1920, "Sharpest")]

    public static func frames(_ d: UserDefaults, memory: UInt64) -> Int {
        let picked = d.integer(forKey: framesKey)
        if frameChoices.contains(picked) { return picked }
        return memory <= 8 << 30 ? 1 : 2  // an 8 GB Mac keeps Liltwing's light default
    }

    public static func environment(_ d: UserDefaults, memory: UInt64) -> [String: String] {
        let n = frames(d, memory: memory)
        let light = memory <= 8 << 30 && !frameChoices.contains(d.integer(forKey: framesKey))
        var env = [
            "FREEFALL_FRAMES_PER_TURN": String(n),
            // The ring holds the frames a turn picks from, plus history for replies.
            "FREEFALL_RING_SIZE": String(light ? 4 : max(8, n * 4)),
        ]
        let edge = d.integer(forKey: detailKey)
        if detailChoices.contains(where: { $0.0 == edge }) { env["FREEFALL_MAX_EDGE"] = String(edge) }
        return env
    }
}
