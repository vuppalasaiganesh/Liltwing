import CoreGraphics
import Foundation

/// Translation only. A jump, resize, long gap or low overlap requires a new
/// acquisition, even when an identical item is visible elsewhere.
enum WingMotion {
    static func follows(_ a: CGRect, _ b: CGRect) -> Bool {
        guard !a.isEmpty, a.size == b.size else { return false }
        let dx = abs(a.midX - b.midX), dy = abs(a.midY - b.midY)
        return dx <= a.width * 0.4 && dy <= a.height * 0.4 && hypot(dx,dy) <= 32
    }

    /// Don't extrapolate into a future position. Refuse a visual click if
    /// motion during capture and recognition could carry the icon past the hit.
    static func canPost(from a: CGRect, to b: CGRect, elapsed: Double,
                        latency: Double, clearance: Double) -> Bool {
        guard follows(a,b), elapsed > 0, elapsed < 1, latency >= 0, latency < 0.8 else { return false }
        let speed = hypot(a.midX-b.midX,a.midY-b.midY)/elapsed
        return speed * (latency + 0.05) < clearance * 0.75
    }
}
