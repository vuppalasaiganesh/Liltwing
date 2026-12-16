import Foundation

/// Eye coordinates relative to each eye, plus face position and apparent size.
public struct WingEyes {
    public let x, y, cx, cy, scale: Double
    public init(_ x: Double, _ y: Double, _ cx: Double, _ cy: Double, _ scale: Double) {
        self.x = x; self.y = y; self.cx = cx; self.cy = cy; self.scale = scale
    }
    public func near(_ other: Self) -> Bool {
        hypot(cx - other.cx, cy - other.cy) < 0.045 && abs(scale / other.scale - 1) < 0.15
    }
    public static func median(_ samples: [Self]) -> Self? {
        guard !samples.isEmpty else { return nil }
        func mid(_ key: KeyPath<Self, Double>) -> Double {
            samples.map { $0[keyPath: key] }.sorted()[samples.count / 2]
        }
        return Self(mid(\.x), mid(\.y), mid(\.cx), mid(\.cy), mid(\.scale))
    }
}

/// Fit a two-axis linear gaze map from nine row-major targets using least squares.
/// Reject degenerate fits, off-screen predictions and ambiguous boundaries.
public struct WingGaze {
    private let center: WingEyes
    private let horizontal, vertical: CGPoint
    public init?(_ samples: [WingEyes]) {
        guard samples.count == 9, let root = WingEyes.median(samples),
              samples.allSatisfy({ $0.near(root) }) else { return nil }
        center = root
        func axis(_ coordinate: (Int) -> Int) -> CGPoint {
            var dx = 0.0, dy = 0.0
            for i in 0..<9 {
                dx += Double(coordinate(i) - 1) * samples[i].x
                dy += Double(coordinate(i) - 1) * samples[i].y
            }
            return CGPoint(x: dx / 6, y: dy / 6)
        }
        let h = axis { $0 % 3 }, v = axis { $0 / 3 }
        let det = h.x * v.y - h.y * v.x
        guard abs(det) > 0.00003, abs(det) > 0.3 * hypot(h.x,h.y) * hypot(v.x,v.y) else { return nil }
        horizontal = CGPoint(x: v.y / det, y: -v.x / det)
        vertical = CGPoint(x: -h.y / det, y: h.x / det)
        guard samples.indices.filter({ region(samples[$0]) == $0 }).count >= 7 else { return nil }
    }
    public func region(_ sample: WingEyes) -> Int? {
        guard let point = position(sample),
              abs(abs(point.x - 1) - 0.5) > 0.08, abs(abs(point.y - 1) - 0.5) > 0.08 else { return nil }
        return 3 * Int(point.y.rounded()) + Int(point.x.rounded())
    }
    /// Fractional tile coordinates. Centers run from zero to two.
    public func position(_ sample: WingEyes) -> CGPoint? {
        guard sample.near(center) else { return nil }
        func index(_ axis: CGPoint) -> Double? {
            let value = axis.x * (sample.x - center.x) + axis.y * (sample.y - center.y)
            guard abs(value) < 1.5 else { return nil }
            return value + 1
        }
        guard let col = index(horizontal), let row = index(vertical) else { return nil }
        return CGPoint(x: col, y: row)
    }
}

public struct WingPinch {
    private var armed = false
    private var count = 0
    public init() {}
    /// Require a visible spread first. Tracking loss disarms until a new spread.
    public mutating func update(_ ratio: Double?, model: WingPinchModel? = nil) -> Bool {
        guard let ratio, ratio.isFinite, ratio >= 0 else { self = Self(); return false }
        let pose = model?.predict(ratio) ?? (ratio > 0.65 ? .spread : (ratio < 0.30 ? .closed : .uncertain))
        if pose == .spread { armed = true }
        count = armed && pose == .closed ? count + 1 : 0
        guard count >= 3 else { return false }
        self = Self()
        return true
    }
}

/// Finger extension is measured relative to the wrist-to-middle-joint distance.
public struct WingPalm {
    private var count = 0
    public init() {}
    public mutating func update(spread: Double?, extensions: [Double]) -> Bool {
        guard let spread, spread > 0.9, extensions.count == 4,
              extensions.allSatisfy({ $0.isFinite && $0 > 1.18 }) else { count = 0; return false }
        count = min(count + 1, 9)
        return count == 8
    }
}

/// Session-only two-class nearest-centroid classifier. Learn from ten labelled
/// hand poses per class, keeping the last two in each group for a sanity check.
public struct WingPinchModel {
    public enum Pose { case spread, closed, uncertain }
    private let wide, narrow: Double
    public init?(spread: [Double], closed: [Double]) {
        guard spread.count == 10, closed.count == 10,
              (spread + closed).allSatisfy({ $0.isFinite && (0...4).contains($0) }) else { return nil }
        wide = spread.prefix(8).reduce(0,+) / 8
        narrow = closed.prefix(8).reduce(0,+) / 8
        guard wide >= 0.55, narrow <= 0.40, wide - narrow >= 0.35,
              spread.allSatisfy({ predict($0) == .spread }),
              closed.allSatisfy({ predict($0) == .closed }) else { return nil }
    }
    public func predict(_ ratio: Double) -> Pose {
        guard ratio.isFinite && ratio >= 0 else { return .uncertain }
        let margin = (abs(ratio - narrow) - abs(ratio - wide)) / (wide - narrow)
        if margin >= 0.35 && ratio >= 0.5 { return .spread }
        if margin <= -0.35 && ratio <= 0.44 { return .closed }
        return .uncertain
    }
}
