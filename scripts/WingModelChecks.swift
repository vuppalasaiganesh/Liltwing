import CoreImage
import Foundation
import FreefallCore

@main enum Checks {
    static func main() throws {
        let base = URL(fileURLWithPath:CommandLine.arguments[1])
        guard let model = WingLandmarks(root:base.appendingPathComponent("Contents")) else {
            print("Worker failed to load"); exit(1)
        }
        var times = [Double](), failures = 0
        for name in ["portrait","pointing_up","right_hands","empty"] {
            let image: CIImage
            if name == "empty" {
                image = CIImage(color:.black).cropped(to:CGRect(x:0,y:0,width:640,height:360))
            } else {
                guard let sample = CIImage(contentsOf:base.appendingPathComponent(name+".jpg")) else { exit(2) }
                image = sample
            }
            var eyes = 0, hands = 0
            for _ in 0..<20 {
                let start = ProcessInfo.processInfo.systemUptime
                guard let m = model.measure(image) else {
                    print("Worker failed on",name); exit(3)
                }
                times.append((ProcessInfo.processInfo.systemUptime-start)*1000)
                if m.eyes != nil { eyes += 1 }
                if m.ratio != nil { hands += 1 }
            }
            print(name,"eyes",eyes,"hands",hands)
            if name == "portrait" && eyes < 18 { failures += 1 }
            if name == "pointing_up" && hands < 18 { failures += 1 }
            if ["portrait","right_hands","empty"].contains(name) && hands > 0 { failures += 1 }
            if name == "empty" && eyes > 0 { failures += 1 }
        }
        // Deliberately ambiguous and malformed packets cannot create selections.
        precondition(WingLandmarks.decode([]).eyes == nil)
        var packet = [Float](repeating:0,count:1003)
        // A valid face without a learned prediction must never fall back
        // to iris coordinates. Exercise the wire order and radians exactly.
        func face(_ i: Int,_ x: Float,_ y: Float) {
            packet[2+2*i] = x
            packet[3+2*i] = y
        }
        packet[0] = 1
        face(234,0.3,0.5); face(454,0.7,0.5); face(168,0.5,0.5)
        for (i,l,r,t,b,c) in [(Float(0.4),33,133,159,145,468),(Float(0.6),362,263,386,374,473)] {
            face(l,i-0.04,0.5); face(r,i+0.04,0.5)
            face(t,i,0.48); face(b,i,0.52); face(c,i,0.5)
        }
        precondition(WingLandmarks.decode(packet).eyes == nil)
        packet[1000] = 1; packet[1001] = 0.125; packet[1002] = -0.25
        let gaze = WingLandmarks.decode(packet).eyes
        precondition(gaze?.x == 0.125 && gaze?.y == -0.25)
        packet[1002] = 1.6
        precondition(WingLandmarks.decode(packet).eyes == nil)
        packet[1002] = 0; packet[0] = 2
        precondition(WingLandmarks.decode(packet).eyes == nil)
        packet[0] = 0
        packet[1] = 1
        func point(_ i: Int,_ x: Float,_ y: Float) {
            packet[958+2*i] = x
            packet[959+2*i] = y
        }
        point(0,0.5,0.8); point(5,0.4,0.5); point(17,0.6,0.5)
        point(9,0.5,0.5); point(8,0.4,0.25)
        var pinch = WingPinch()
        for (i,x) in [Float(0.65),0.41,0.41,0.41,0.41].enumerated() {
            point(4,x,0.25)
            let detected = pinch.update(WingLandmarks.decode(packet).ratio)
            precondition(detected == (i == 3))
        }
        point(0,0.5,1.1)
        let cropped = WingLandmarks.decode(packet)
        precondition(cropped.ratio != nil && cropped.extensions.isEmpty)
        point(8,0.4,1.1)
        precondition(WingLandmarks.decode(packet).ratio == nil)
        point(0,0.5,0.8); point(8,0.4,0.25)
        packet[1] = 2
        precondition(WingLandmarks.decode(packet).ratio == nil)
        packet[1] = 1; packet[958] = .nan
        precondition(WingLandmarks.decode(packet).ratio == nil)
        model.stop()
        Thread.sleep(forTimeInterval:0.2)
        var usage = rusage()
        getrusage(RUSAGE_CHILDREN,&usage)
        print("Worker peak RSS",usage.ru_maxrss,"bytes")
        getrusage(RUSAGE_SELF,&usage)
        print("Test host peak RSS",usage.ru_maxrss,"bytes")
        times.sort()
        print("80 frames, median",times[40],"ms, p95",times[75],"ms")
        if failures > 0 { exit(4) }
    }
}
