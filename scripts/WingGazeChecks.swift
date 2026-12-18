import Foundation
@main enum Checks {
    static func main() {
        func eye(_ col: Double, _ row: Double, _ head: Double = 0.5) -> WingEyes {
            WingEyes(0.5 - col * 0.05 + row * 0.01, 0.2 + row * 0.02, head, 0.5, 0.3)
        }
        var points: [WingEyes] = []
        for row in -1...1 { for col in -1...1 { points.append(eye(Double(col), Double(row))) } }
        precondition(WingGaze.axisScores(points) == (9,9))
        precondition(WingGaze.axisScores(Array(repeating:points[0],count:9)) == (0,0))
        precondition(WingGaze.axisScores(points.map { WingEyes($0.x,0,0.5,0.5,0.3) }) == (9,0))
        precondition(eye(0,0).poseHint(relativeTo:points[4]).isEmpty)
        precondition(!eye(0,0,0.6).poseHint(relativeTo:points[4]).isEmpty)
        precondition(WingEyes(0,0,0.5,0.5,0.4).poseHint(relativeTo:points[4]) == "Lean back slightly")
        precondition(WingEyes(0,0,0.5,0.5,0.2).poseHint(relativeTo:points[4]) == "Lean closer")
        var drift = points
        drift[1] = eye(0,-1,0.7)
        drift[7] = eye(0,1,0.7)
        precondition(WingGaze(drift) == nil)
        precondition(WingGaze.retryTarget(drift,attempted:[]) == 1)
        precondition(WingGaze.retryTarget(drift,attempted:[1]) == 7)
        precondition(WingGaze.retryTarget(drift,attempted:[1,7]) == nil)
        drift[1] = points[1]; drift[7] = points[7]
        precondition(WingGaze(drift) != nil && WingGaze.retryTarget(drift,attempted:[]) == nil)
        drift[0] = points[3]
        precondition(WingGaze.retryTarget(drift,attempted:[]) == 0)
        precondition(WingGaze.retryTarget(drift,attempted:[1,2,3,4,5]) == nil)
        precondition(WingGaze.retryTarget(Array(repeating:points[0],count:9),attempted:[]) == nil)
        let fit = WingGaze(points)!
        for i in 0..<9 {
            precondition(fit.region(eye(Double(i % 3 - 1) + 0.1, Double(i / 3 - 1) - 0.1)) == i)
        }
        precondition(fit.region(eye(0.5, 0)) == nil && fit.region(eye(2, 0)) == nil)
        precondition(fit.region(eye(0, 0, 0.7)) == nil)
        precondition(WingGaze(Array(repeating: points[0], count: 9)) == nil)
        precondition(WingGaze(Array(points.prefix(8))) == nil)
        precondition(WingEyes.median([points[0], points[4], points[8]])?.x == points[4].x)
        for i in points.indices {
            var noisy = points
            noisy[i] = eye(3,3,0.7)
            let recovered = WingGaze(noisy)!
            precondition(points.indices.allSatisfy { recovered.region(points[$0]) == $0 })
            noisy[(i+1)%9] = eye(2,2,0.8)
            precondition(WingGaze(noisy) == nil)
        }
        let flat = points.map { WingEyes($0.x,0,0.5,0.5,0.3,opening:$0.y) }
        let lidFit = WingGaze(flat)!
        precondition(flat.indices.allSatisfy { lidFit.region(flat[$0]) == $0 })
        precondition(lidFit.region(WingEyes(0.5,0,0.5,0.5,0.3)) == nil)
        // Upper and lower eyelids can move with the pupil. Only training
        // measurements may select the signal used on fresh samples.
        let lids = points.enumerated().map { i,point in
            let width = i.isMultiple(of:2) ? 0.18 : 0.32
            return WingEyes(point.x,point.y + width/2,0.5,0.5,0.3,opening:width)
        }
        let adjusted = WingGaze(lids)!
        for (i,point) in points.enumerated() {
            let fresh = WingEyes(point.x,point.y + 0.12,0.5,0.5,0.3,opening:0.24)
            precondition(adjusted.region(fresh) == i)
        }
        let iris = points.map { WingEyes($0.x,0.1,0.5,0.5,0.3,opening:0.22,lidFraction:2*$0.y) }
        let irisFit = WingGaze(iris)!
        for i in iris.indices {
            let sample = WingEyes.median([iris[i],iris[i],iris[4]])!
            precondition(irisFit.region(sample) == i)
        }
        precondition(irisFit.region(WingEyes(0.5,0.1,0.5,0.5,0.3,opening:0.22)) == nil)
        // Unequal row spacing can look perfect during training but fail
        // with a small shift in pupil height during independent validation.
        for direction in [-1.0,1.0] {
            func asymmetric(_ i: Int, _ noise: Double) -> WingEyes {
                let y = [-0.035,0,0.009][i/3] * direction
                return WingEyes(0.5 - Double(i%3-1)*0.05,0.2+y+noise,0.5,0.5,0.3)
            }
            let unequal = WingGaze((0..<9).map { asymmetric($0,0) })!
            for i in 0..<9 {
                precondition(unequal.region(asymmetric(i,0.001)) == i)
                precondition(unequal.region(asymmetric(i,-0.001)) == i)
            }
            precondition(unequal.region(asymmetric(4,0.0045*direction)) == nil)
            precondition(unequal.position(asymmetric(7,0.01*direction)) == nil)
        }
        var focus = WingFixation()
        let center = points[4], right = points[5]
        for i in 0..<4 { precondition(focus.update(center,model:fit,at:Double(i)*0.12) == nil) }
        precondition(focus.update(center,model:fit,at:0.48) != nil)
        // A transient spike must cancel the current frame but not poison
        // the next median. Sustained movements must acquire a new target.
        precondition(focus.update(right,model:fit,at:0.60) == nil)
        precondition(focus.update(center,model:fit,at:0.72) != nil)
        precondition(focus.update(right,model:fit,at:0.84) == nil)
        precondition(focus.update(right,model:fit,at:0.96) == nil)
        _ = focus.update(right,model:fit,at:1.08)
        precondition((focus.update(right,model:fit,at:1.20)?.x ?? 0) > 1.9)
        precondition(focus.update(right,model:fit,at:1.80) == nil)
        precondition(focus.update(nil,model:fit,at:1.90) == nil)
        precondition(focus.update(eye(0,0,0.7),model:fit,at:2) == nil)
        precondition(focus.update(eye(0,0),model:fit,at:.nan) == nil)
        var stable = WingFixation()
        for i in 0..<20 {
            let jitter = [0.0,0.37,-0.37,0,0][i%5]
            let guess = stable.update(eye(jitter,0),model:fit,at:Double(i)*0.125)
            if i >= 4 { precondition(abs((guess?.x ?? 0)-1) < 0.01) }
        }
        var gesture = WingPinch()
        precondition(!gesture.update(1) && gesture.isArmed)
        precondition(!gesture.update(nil) && !gesture.isArmed)
        gesture.prepare(1)
        precondition(gesture.isArmed)
        precondition(!gesture.update(0.1) && !gesture.update(0.1) && gesture.update(0.1))
        gesture.prepare(1)
        gesture.prepare(0.1)
        precondition(!gesture.isArmed && !gesture.update(0.1))
        gesture.prepare(nil)
        precondition(!gesture.isArmed)
        var pinch = WingPinch()
        let sequence: [Double?] = [0,0,0,1,0,0,nil,0,0,0,1,0,0,0,0,0,0,1,0,0,0]
        precondition(sequence.indices.filter { pinch.update(sequence[$0]) } == [13,20])
        precondition(fit.position(eye(0.5, 0)) != nil)
        let spread = [0.82,0.87,0.88,0.84,0.87,0.83,0.82,0.81,0.9,0.83]
        let closed = [0.31,0.32,0.33,0.31,0.32,0.35,0.31,0.33,0.34,0.31]
        let model = WingPinchModel(spread: spread, closed: closed)!
        precondition(model.predict(0.32) == .closed && model.predict(0.55) == .uncertain)
        precondition(model.predict(0.95) == .spread)
        precondition(WingPinchModel(spread: spread, closed: spread) == nil)
        precondition(WingPinchModel(spread: spread, closed: Array(closed.prefix(9)) + [0.88]) == nil)
        precondition(WingPinchModel(spread: [], closed: closed) == nil)
        var personalized = WingPinch()
        let trial = [0.9,0.32,0.32,0.32,0.32]
        precondition(trial.indices.filter { personalized.update(trial[$0],model:model) } == [3])
        var palm = WingPalm()
        let open = [1.3, 1.4, 1.3, 1.25]
        for _ in 0..<10 { precondition(!palm.update(spread: 1, extensions: [1.3,1.3,1.3])) }
        for _ in 0..<10 { precondition(!palm.update(spread: 0.2, extensions: open)) }
        precondition((1...12).filter { _ in palm.update(spread: 1.2, extensions: open) } == [8])
        print("Synthetic gaze geometry, rejection, pinch and open palm checks passed")
    }
}
