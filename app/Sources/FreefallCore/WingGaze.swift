import Foundation

/// Eye coordinates relative to each eye, plus face position and apparent size.
public struct WingEyes {
    public let x, y, cx, cy, scale: Double
    let opening, lidFraction: Double
    public init(_ x: Double, _ y: Double, _ cx: Double, _ cy: Double, _ scale: Double, opening: Double = 0, lidFraction: Double = -1) {
        self.lidFraction = lidFraction
        self.opening = opening
        self.x = x; self.y = y; self.cx = cx; self.cy = cy; self.scale = scale
    }
    public func near(_ other: Self) -> Bool {
        hypot(cx - other.cx, cy - other.cy) < 0.045 && abs(scale / other.scale - 1) < 0.15
    }
    public func poseHint(relativeTo reference: Self) -> String {
        if scale > reference.scale * 1.15 { return "Lean back slightly" }
        if scale < reference.scale * 0.85 { return "Lean closer" }
        return near(reference) ? "" : "Face forward • move eyes only"
    }
    public static func median(_ samples: [Self]) -> Self? {
        guard !samples.isEmpty else { return nil }
        func mid(_ key: KeyPath<Self, Double>) -> Double {
            samples.map { $0[keyPath: key] }.sorted()[samples.count / 2]
        }
        return Self(mid(\.x), mid(\.y), mid(\.cx), mid(\.cy), mid(\.scale),opening:mid(\.opening),lidFraction:mid(\.lidFraction))
    }
}

/// Fit a two-axis linear gaze map from nine row-major targets using least squares.
/// Reject degenerate fits, off-screen predictions and ambiguous boundaries.
public struct WingGaze {
    private let center: WingEyes
    private let horizontal, vertical: CGPoint
    private enum Height: CaseIterable {
        case pupil, relativeToLids, aperture, irisInLids
        func available(_ eye: WingEyes) -> Bool {
            if self == .pupil { return true }
            return eye.opening > 0.08 && (self != .irisInLids || (0...1).contains(eye.lidFraction))
        }
        func value(_ eye: WingEyes) -> Double {
            switch self {
            case .pupil: return eye.y
            case .relativeToLids: return eye.y - 0.5 * eye.opening
            case .aperture: return eye.opening
            case .irisInLids: return eye.lidFraction
            }
        }
    }
    /// Identify suspect training dots only. No validation data enters this step.
    private static func axisMisses(_ samples: [WingEyes]) -> (columns: [Int], rows: [Int]) {
        func misses(_ values: [Double], group: (Int) -> Int) -> [Int] {
            let centers = (0..<3).map { g in
                values.indices.filter { group($0) == g }.map { values[$0] }.sorted()[1]
            }
            return values.indices.filter { i in
                let distance = abs(values[i] - centers[group(i)])
                return centers.indices.contains { $0 != group(i) && abs(values[i] - centers[$0]) <= distance }
            }
        }
        let rows = Height.allCases.filter { samples.allSatisfy($0.available) }.map { signal in
            misses(samples.map(signal.value),group:{ $0 / 3 })
        }
        return (misses(samples.map(\.x),group:{ $0 % 3 }),rows.min { $0.count < $1.count } ?? Array(samples.indices))
    }
    public static func axisScores(_ samples: [WingEyes]) -> (columns: Int, rows: Int) {
        guard samples.count == 9 else { return (0,0) }
        let mistakes = axisMisses(samples)
        return (9 - mistakes.columns.count,9 - mistakes.rows.count)
    }
    /// Retry each dot at most once. A widespread failure needs a new session.
    public static func retryTarget(_ samples: [WingEyes], attempted: Set<Int>) -> Int? {
        guard samples.count == 9, attempted.count < 5, let center = WingEyes.median(samples) else { return nil }
        let shifted = samples.indices.filter { !samples[$0].near(center) }
        guard shifted.count <= 4 else { return nil }
        if let next = shifted.first(where:{ !attempted.contains($0) }) { return next }
        let misses = axisMisses(samples)
        let suspect = Set(misses.columns + misses.rows)
        guard suspect.count <= 4 else { return nil }
        return suspect.subtracting(attempted).min()
    }
    // Some users have less vertical travel below the central target.
    // Fit two slopes only when all three projected rows are compact and ordered.
    private struct Rows {
        let middle, upperGap, lowerGap: Double
        init?(_ projected: [Double]) {
            guard projected.count == 9 else { return nil }
            let rows = [0,3,6].map { projected[$0...($0+2)].sorted() }
            middle = rows[1][1]
            upperGap = middle - rows[0][1]
            lowerGap = rows[2][1] - middle
            let gap = min(upperGap,lowerGap)
            guard gap >= 0.30, abs(upperGap-lowerGap) >= 0.25,
                  rows.allSatisfy({ $0[2]-$0[0] < gap*0.6 }) else { return nil }
        }
        func adjust(_ value: Double) -> Double {
            (value-middle) / (value < middle ? upperGap : lowerGap)
        }
    }
    private var rows: Rows?
    private let height: Height
    public init?(_ samples: [WingEyes]) {
        // Rank eligible fits using only the training dots. Freeze this choice
        // before the independent validation sequence starts.
        var best: WingGaze?
        var loss = Double.infinity
        for signal in Height.allCases {
            guard samples.allSatisfy(signal.available),
                  let fit = Self(samples,height:signal) else { continue }
            var error = 0.0
            for i in samples.indices {
                guard let position = fit.position(samples[i]) else { error += 2; continue }
                error += min(2,hypot(position.x-Double(i%3),position.y-Double(i/3)))
            }
            if error + 0.01 < loss { best = fit; loss = error }
        }
        guard let best else { return nil }
        self = best
    }
    private init?(_ samples: [WingEyes], height: Height) {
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
                let vertical = height.value(s)
                hx += col*s.x; hy += col*vertical; vx += row*s.x; vy += row*vertical
                mx += s.x; my += vertical
            }
            let d = xx*yy - xy*xy
            let h = CGPoint(x:(yy*hx-xy*vx)/d,y:(yy*hy-xy*vy)/d)
            let v = CGPoint(x:(xx*vx-xy*hx)/d,y:(xx*vy-xy*hy)/d)
            let det = h.x*v.y - h.y*v.x
            guard abs(det) > 0.00003, abs(det) > 0.3*hypot(h.x,h.y)*hypot(v.x,v.y) else { continue }
            let origin = WingEyes(mx/n-x*h.x-y*v.x,my/n-x*h.y-y*v.y,root.cx,root.cy,root.scale)
            var fit = Self(center:origin,horizontal:CGPoint(x:v.y/det,y:-v.x/det),
                           vertical:CGPoint(x:-h.y/det,y:h.x/det),height:height)
            if omitted == -1 {
                let projected = samples.map { fit.project($0,axis:fit.vertical) }
                if let rows = Rows(projected) {
                    var candidate = fit
                    candidate.rows = rows
                    if ids.allSatisfy({ candidate.region(samples[$0]) == $0 }) { fit = candidate }
                }
            }
            let correct = ids.filter { fit.region(samples[$0]) == $0 }.count
            if correct >= (omitted == -1 ? 7 : 8) { self = fit; return }
        }
        return nil
    }
    private init(center: WingEyes, horizontal: CGPoint, vertical: CGPoint, height: Height) {
        self.height = height
        self.center = center; self.horizontal = horizontal; self.vertical = vertical
    }
    public func region(_ sample: WingEyes) -> Int? {
        guard let point = position(sample),
              abs(abs(point.x - 1) - 0.5) > 0.08, abs(abs(point.y - 1) - 0.5) > 0.08 else { return nil }
        return 3 * Int(point.y.rounded()) + Int(point.x.rounded())
    }
    fileprivate func usable(_ eye: WingEyes) -> Bool {
        eye.x.isFinite && eye.y.isFinite && eye.near(center) &&
            height.available(eye) && height.value(eye).isFinite
    }
    /// Fractional tile coordinates. Centers run from zero to two.
    public func position(_ sample: WingEyes) -> CGPoint? {
        guard sample.near(center), height.available(sample) else { return nil }
        let x = project(sample,axis:horizontal)
        let raw = project(sample,axis:vertical)
        let y = rows?.adjust(raw) ?? raw
        guard abs(x) < 1.5, abs(raw) < 1.5, abs(y) < 1.5 else { return nil }
        return CGPoint(x:x+1,y:y+1)
    }
    private func project(_ sample: WingEyes, axis: CGPoint) -> Double {
        axis.x * (sample.x - center.x) + axis.y * (height.value(sample) - center.y)
    }
}

/// Match calibration by first taking the median of fresh eye measurements.
/// A second, shorter window detects a change of fixation. Never carry a
/// position across a blink, head movement or camera gap.
public struct WingFixation {
    private var history: [(Double,WingEyes)] = []
    public init() {}
    public mutating func update(_ eye: WingEyes?, model: WingGaze, at time: Double) -> CGPoint? {
        guard let eye, time.isFinite, model.usable(eye) else { history = []; return nil }
        if let last = history.last?.0, time <= last || time-last >= 0.45 { history = [] }
        history.removeAll { time-$0.0 > 1.25 }
        history.append((time,eye))
        if history.count > 9 { history.removeFirst() }
        guard history.count >= 5,
              let sample = WingEyes.median(history.map { $0.1 }),
              let point = model.position(sample),
              let recent = WingEyes.median(history.suffix(3).map { $0.1 }),
              let current = model.position(recent) else { return nil }
        if hypot(current.x-point.x,current.y-point.y) >= 0.45 {
            history = Array(history.suffix(3))
            return nil
        }
        // A sudden long jump must cancel the existing highlight immediately.
        guard let raw = model.position(eye),
              hypot(raw.x-point.x,raw.y-point.y) < 0.75 else { return nil }
        return point
    }
}

public struct WingPinch {
    private var armed = false
    public var isArmed: Bool { armed }

    /// During dwell only remember an open hand. Never accumulate closed
    /// frames before the highlight is ready or across a change of target.
    public mutating func prepare(_ ratio: Double?, model: WingPinchModel? = nil) {
        self = Self()
        _ = update(ratio,model:model)
    }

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
