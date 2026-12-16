import Foundation

/// Eye coordinates relative to each eye, plus face position and apparent size.
public struct WingEyes {
    public let x, y, cx, cy, scale: Double
    let opening: Double
    public init(_ x: Double, _ y: Double, _ cx: Double, _ cy: Double, _ scale: Double, opening: Double = 0) {
        self.opening = opening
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
        return Self(mid(\.x), mid(\.y), mid(\.cx), mid(\.cy), mid(\.scale),opening:mid(\.opening))
    }
}

/// Fit a two-axis linear gaze map from nine row-major targets using least squares.
/// Reject degenerate fits, off-screen predictions and ambiguous boundaries.
public struct WingGaze {
    private let center: WingEyes
    private let horizontal, vertical: CGPoint
    private let useOpening: Bool
    public init?(_ samples: [WingEyes]) {
        // Pupil height can be nearly constant when the lid moves with the eye.
        // Only use lid aperture if pupil calibration failed. Validate on fresh dots.
        if let fit = Self(samples,aperture:false) { self = fit; return }
        guard samples.allSatisfy({ $0.opening > 0.08 }),
              let fit = Self(samples,aperture:true) else { return nil }
        self = fit
    }
    private init?(_ samples: [WingEyes], aperture: Bool) {
        guard samples.count == 9, let root = WingEyes.median(samples) else { return nil }
        // Try the complete grid first. A blink or a head shift on one dot
        // should not bias both axes. Keep the independent nine-dot check.
        for omitted in -1..<9 {
            let ids = samples.indices.filter { $0 != omitted }
            guard ids.allSatisfy({ samples[$0].near(root) }) else { continue }
            let n = Double(ids.count)
            let x = ids.reduce(0.0) { $0 + Double($1 % 3 - 1) } / n
            let y = ids.reduce(0.0) { $0 + Double($1 / 3 - 1) } / n
            var xx = 0.0, yy = 0.0, xy = 0.0
            var hx = 0.0, hy = 0.0, vx = 0.0, vy = 0.0
            var mx = 0.0, my = 0.0
            for i in ids {
                let col = Double(i % 3 - 1) - x, row = Double(i / 3 - 1) - y
                let s = samples[i]
                xx += col*col; yy += row*row; xy += col*row
                let height = aperture ? s.opening : s.y
                hx += col*s.x; hy += col*height; vx += row*s.x; vy += row*height
                mx += s.x; my += height
            }
            let d = xx*yy - xy*xy
            let h = CGPoint(x:(yy*hx-xy*vx)/d,y:(yy*hy-xy*vy)/d)
            let v = CGPoint(x:(xx*vx-xy*hx)/d,y:(xx*vy-xy*hy)/d)
            let det = h.x*v.y - h.y*v.x
            guard abs(det) > 0.00003, abs(det) > 0.3*hypot(h.x,h.y)*hypot(v.x,v.y) else { continue }
            let origin = WingEyes(mx/n-x*h.x-y*v.x,my/n-x*h.y-y*v.y,root.cx,root.cy,root.scale)
            let fit = Self(center:origin,horizontal:CGPoint(x:v.y/det,y:-v.x/det),
                           vertical:CGPoint(x:-h.y/det,y:h.x/det),useOpening:aperture)
            let correct = ids.filter { fit.region(samples[$0]) == $0 }.count
            if correct >= (omitted == -1 ? 7 : 8) { self = fit; return }
        }
        return nil
    }
    private init(center: WingEyes, horizontal: CGPoint, vertical: CGPoint, useOpening: Bool) {
        self.useOpening = useOpening
        self.center = center; self.horizontal = horizontal; self.vertical = vertical
    }
    public func region(_ sample: WingEyes) -> Int? {
        guard let point = position(sample),
              abs(abs(point.x - 1) - 0.5) > 0.08, abs(abs(point.y - 1) - 0.5) > 0.08 else { return nil }
        return 3 * Int(point.y.rounded()) + Int(point.x.rounded())
    }
    /// Fractional tile coordinates. Centers run from zero to two.
    public func position(_ sample: WingEyes) -> CGPoint? {
        guard sample.near(center), !useOpening || sample.opening > 0.08 else { return nil }
        func index(_ axis: CGPoint) -> Double? {
            let value = axis.x * (sample.x - center.x) + axis.y * ((useOpening ? sample.opening : sample.y) - center.y)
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
