import Foundation
@main enum Checks {
    static func main() {
        func eye(_ col: Double, _ row: Double, _ head: Double = 0.5) -> WingEyes {
            WingEyes(0.5 - col * 0.05 + row * 0.01, 0.2 + row * 0.02, head, 0.5, 0.3)
        }
        var points: [WingEyes] = []
        for row in -1...1 { for col in -1...1 { points.append(eye(Double(col), Double(row))) } }
        let fit = WingGaze(points)!
        for i in 0..<9 {
            precondition(fit.region(eye(Double(i % 3 - 1) + 0.1, Double(i / 3 - 1) - 0.1)) == i)
        }
        precondition(fit.region(eye(0.5, 0)) == nil && fit.region(eye(2, 0)) == nil)
        precondition(fit.region(eye(0, 0, 0.7)) == nil)
        precondition(WingGaze(Array(repeating: points[0], count: 9)) == nil)
        precondition(WingGaze(Array(points.prefix(8))) == nil)
        precondition(WingEyes.median([points[0], points[4], points[8]])?.x == points[4].x)
        var pinch = WingPinch()
        let sequence: [Double?] = [0,0,0,1,0,0,nil,0,0,0,1,0,0,0,0,0,0,1,0,0,0]
        precondition(sequence.indices.filter { pinch.update(sequence[$0]) } == [13,20])
        var palm = WingPalm()
        let open = [1.3, 1.4, 1.3, 1.25]
        for _ in 0..<10 { precondition(!palm.update(spread: 1, extensions: [1.3,1.3,1.3])) }
        for _ in 0..<10 { precondition(!palm.update(spread: 0.2, extensions: open)) }
        precondition((1...12).filter { _ in palm.update(spread: 1.2, extensions: open) } == [8])
        print("Synthetic gaze geometry, rejection, pinch and open palm checks passed")
    }
}
