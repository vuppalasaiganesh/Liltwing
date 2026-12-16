import Foundation
import CoreGraphics

@main enum SelectionChecks {
    static func main() {
        let grid = CGRect(x: 0,y: 0,width: 1200,height: 900)
        let first = CGRect(x: 480,y: 420,width: 60,height: 60)
        let second = first.offsetBy(dx: 100,dy: 0)
        func pick(_ x: Double, _ y: Double = 450) -> Int? {
            WingSelection.nearest([first,second],to: CGPoint(x:x,y:y),grid:grid)
        }
        precondition(pick(500) == 0 && pick(600) == 1)
        precondition(pick(560) == nil && pick(562) == nil)
        precondition(pick(100) == nil && pick(500, -1) == nil)
        precondition(WingSelection.nearest([first,first],to: CGPoint(x:500,y:450),grid:grid) == nil)
        precondition(WingSelection.permits(app:"com.apple.Safari",name:"New Tab",toolbar:true))
        precondition(!WingSelection.permits(app:"com.apple.Safari",name:"New Tab",toolbar:false))
        precondition(!WingSelection.permits(app:"other",name:"Back",toolbar:true))
        for name in ["Send", "Delete", "Allow", "Buy", "Back then buy", ""] {
            for app in WingSelection.apps {
                precondition(!WingSelection.permits(app:app,name:name,toolbar:true))
            }
        }
        for text in ["Jarvis click that","don't click that","click that and send","click","unclick that",""] {
            precondition(!WingSelection.voice(text))
        }
        let id = UUID()
        func ready() -> WingDwell {
            var gate = WingDwell()
            gate.observe(id,now:0)
            gate.observe(id,now:0.3)
            precondition(gate.ticket == nil)
            gate.observe(id,now:0.6)
            precondition(gate.ticket != nil)
            return gate
        }
        for newID in [UUID(),nil] {
            var gate = ready()
            let old = gate.ticket
            gate.observe(newID,now:0.8)
            precondition(!gate.consume(old,now:0.81))
        }
        var delayed = ready()
        precondition(delayed.speechTicket(now:0.7) == nil)
        precondition(delayed.speechTicket(now:0.8) != nil)
        let oldVoice = delayed.speechTicket(now:0.8)
        delayed.observe(id,now:1.15)
        precondition(delayed.ticket == nil && !delayed.consume(oldVoice,now:1.16))
        precondition(pick(390) == nil)
        var expired = ready()
        let previous = expired.ticket
        precondition(!expired.consume(previous,now:1.11))
        expired.observe(id,now:1.5)
        precondition(expired.ticket == nil)
        // Calibrated eyes -> geometry -> allowed control -> stable highlight -> either input.
        var training: [WingEyes] = []
        for y in -1...1 { for x in -1...1 {
            training.append(WingEyes(0.5 + Double(x)*0.05, Double(y)*0.02,0.5,0.5,0.3))
        }}
        let model = WingGaze(training)!
        let position = model.position(training[4])!
        let target = CGPoint(x:(position.x+0.5)*400,y:(position.y+0.5)*300)
        precondition(WingSelection.nearest([first,second],to:target,grid:grid) == 1)
        precondition(WingSelection.permits(app:"com.apple.calculator",name:"7",toolbar:false))
        for voiceFirst in [true,false] {
            var gate = ready(), pinch = WingPinch()
            let recorded = gate.ticket
            let fired = [1.0,0.2,0.2,0.2].map { pinch.update($0) }
            precondition(fired == [false,false,false,true])
            var presses = 0
            for voice in [voiceFirst,!voiceFirst] {
                if (voice ? WingSelection.voice("Click that!") : fired.last!),
                   gate.consume(recorded,now:0.9) { presses += 1 }
            }
            precondition(presses == 1)
            gate.observe(id,now:1.0); gate.observe(id,now:1.6)
            precondition(gate.ticket == nil)
        }
        // Exercise the same final dispatch as WingControl without AX access.
        enum Situation: CaseIterable { case valid, missing, moved, covered, stopped, stoppedDuringCheck, failed }
        for situation in Situation.allCases {
            var allowed = situation != .stopped
            var attempts = 0
            let result = WingSelection.press(resolve: { () -> Int? in
                precondition(allowed)
                if situation == .missing { return nil }
                return situation == .moved ? 8 : 7
            }, matches: { $0 == 7 }, visible: { _ in
                if situation == .stoppedDuringCheck { allowed = false }
                return situation != .covered
            }, allowed: { allowed }, perform: { key in
                precondition(key == 7)
                attempts += 1
                return situation != .failed
            })
            precondition(result == (situation == .valid))
            precondition(attempts == ([.valid, .failed].contains(situation) ? 1 : 0))
        }
        var clips = LiltwingClips()
        for _ in 0..<4 { _ = clips.push(Data(repeating:10,count:1920)) }
        precondition(clips.collecting)
        for _ in 0..<20 { _ = clips.push(Data(repeating:0,count:1920)) }
        precondition(!clips.collecting)
        print("Selection checks passed: synthetic gaze, targets, voice, pinch, ambiguity, cancellation and duplicate input")
    }
}
