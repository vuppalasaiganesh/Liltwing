import Foundation
import CoreGraphics

// Synthetic frames only. No access to the display or input devices.
@main struct WingTrackerBench {
    static let crop = CGRect(x:0,y:0,width:192,height:160)
    static func draw(_ x: Int, phase: Int, cover: Bool) -> CGImage {
        let ctx = CGContext(data:nil,width:192,height:160,bitsPerComponent:8,bytesPerRow:768,
                            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        for i in stride(from:0,to:192,by:8) {
            ctx.setFillColor(red:CGFloat(100+(i+phase*11)%150)/255,green:0.85,blue:0.8,alpha:1)
            ctx.fill(CGRect(x:i,y:0,width:8,height:160))
        }
        ctx.setFillColor(gray:0,alpha:1)
        ctx.addEllipse(in:CGRect(x:x-27,y:53,width:54,height:54))
        ctx.addEllipse(in:CGRect(x:x-14,y:66,width:28,height:28))
        ctx.drawPath(using:.eoFill)
        if cover {
            ctx.setFillColor(red:1,green:0,blue:0,alpha:1)
            ctx.fillEllipse(in:CGRect(x:x+10,y:70,width:20,height:20))
        }
        return ctx.makeImage()!
    }

    static func main() {
        let first = CGRect(x:9,y:53,width:54,height:54)
        let tracker = WingTracker(draw(36,phase:0,cover:false),crop:crop,frame:first,
                                  point:CGPoint(x:56.5,y:80.5),clearance:6)!
        var times: [Double] = []
        var good = 0, blocked = 0
        for run in 0..<80 {
            var motion = WingTrajectory()
            motion.add(first,time:0)
            for step in 1...3 {
                let x = 36 + step*(34+run%9)
                let t = Double(step)/8, covered = step == 2
                let image = draw(x,phase:run*3+step,cover:covered)
                let start = ProcessInfo.processInfo.systemUptime
                guard let (expected,radius) = motion.search(time:t),
                      let result = tracker.locate(image,crop:crop,gaze:CGPoint(x:x,y:80),
                                                  expected:expected,radius:radius) else { fatalError("lost \(run)/\(step)") }
                motion.add(result.frame,time:t)
                times.append((ProcessInfo.processInfo.systemUptime-start)*1000)
                precondition(abs(result.frame.midX-CGFloat(x)) <= 1 && abs(result.frame.midY-80) <= 1)
                precondition(result.ready != covered)
                if covered { blocked += 1 } else { good += 1 }
            }
        }
        times.sort()
        print("Clear \(good), covered and withheld \(blocked), median \(times[120]) ms, p95 \(times[227]) ms")
    }
}
