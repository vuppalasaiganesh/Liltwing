import AppKit
import FreefallCore
import Testing
@testable import FreefallClient

@Suite struct WingVisualDeliveryTests {
    @Test func occlusionAndIdentity() {
        let point = CGPoint(x:300,y:180)
        func row(_ pid: pid_t, _ id: CGWindowID, layer: Int = 0) -> [String:Any] {
            [kCGWindowOwnerPID as String:pid,kCGWindowNumber as String:id,kCGWindowLayer as String:layer,
             kCGWindowBounds as String:["X":CGFloat(20),"Y":CGFloat(100),"Width":CGFloat(600),"Height":CGFloat(320)]]
        }
        let front = row(48,16), alert = row(88,17,layer:5), other = row(48,18)
        func identify(_ rows:[[String:Any]], ignore:CGWindowID? = nil) -> WingVisualTarget.Surface? {
            WingVisualTarget.visible(rows,at:point,pid:48,bundle:"example",ignoring:ignore)
        }
        #expect(identify([front])?.window == 16)
        #expect(identify([alert,front]) == nil)
        #expect(identify([alert,front],ignore:17) == identify([front]))
        #expect(identify([other,front]) != identify([front]))
        #expect(identify([row(48,19,layer:3)]) == nil)
        #expect(identify([]) == nil)
        #expect(WingVisualTarget.visible([front],at:CGPoint(x:300,y:110),pid:48,bundle:"example",ignoring:nil) == nil)
    }

    @Test func scopedClick() {
        let poster = RecordingPoster()
        let frame = CGRect(x:100,y:200,width:90,height:44)
        #expect(!WingVisualTarget.post(frame,pid:0,poster:poster))
        #expect(!WingVisualTarget.post(.zero,pid:77,poster:poster))
        #expect(poster.log.isEmpty)
        #expect(WingVisualTarget.post(frame,pid:77,poster:poster))
        #expect(poster.log.map { $0.0.kind } == [.mouseDown,.mouseUp])
        #expect(poster.log.allSatisfy { $0.1 == .process(77) && $0.0.x == 145 && $0.0.y == 222 })
    }
}
