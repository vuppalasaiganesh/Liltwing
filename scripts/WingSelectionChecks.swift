import Foundation
import CoreGraphics

@main enum SelectionChecks {
    static func main() {
        if let file = CommandLine.arguments.dropFirst().first {
            let data = try! Data(contentsOf:URL(fileURLWithPath:file))
            var speech = WingCommandBuffer()
            let first = UUID(), second = UUID()
            var busy = false
            for i in stride(from:0,through:data.count-1920,by:1920) {
                let t = Double(i)/48000
                speech.append(data.subdata(in:i..<(i+1920)),now:t,ticket:{ busy ? second : first })
                if !busy, let clip = speech.next(now:t) {
                    precondition(clip.token == first)
                    busy = true
                }
            }
            let finish = Double(data.count)/48000
            precondition(busy && speech.next(now:finish)?.token == second)
            precondition(speech.next(now:finish) == nil)
            print("Both synthesized clips reached the command queue with their original target IDs")
        }
        let grid = CGRect(x: 0,y: 0,width: 1200,height: 900)
        precondition(WingHit.emptyGroup([WingHit("AXGroup"),WingHit("AXWebArea"),WingHit("AXWindow")]))
        for blocker in [WingHit("AXButton"),WingHit("AXStaticText"),WingHit("AXImage"),
                        WingHit("AXGroup",protected:true),WingHit("AXGroup",pressable:true)] {
            precondition(!WingHit.emptyGroup([WingHit("AXGroup"),blocker,WingHit("AXWindow")]))
        }
        let icon = CGRect(x:300,y:300,width:24,height:24)
        let neighbor = icon.offsetBy(dx:100,dy:0)
        var rawHits = 0, assistedHits = 0
        for d in stride(from:-36,through:36,by:6) {
            let gaze = CGPoint(x:312+d,y:312)
            if icon.contains(gaze) { rawHits += 1 }
            if WingSelection.smallTarget([icon,neighbor],to:gaze,grid:grid) == 0 { assistedHits += 1 }
        }
        precondition(assistedHits == 13 && assistedHits > rawHits)
        print("24pt icon offset sweep: direct",rawHits,"assisted",assistedHits,"of 13")
        for blockers in [[icon,icon],[icon,icon.offsetBy(dx:22,dy:0)],
                         [icon,icon.offsetBy(dx:48,dy:0)],[icon,CGRect.zero],
                         [icon.insetBy(dx:-12,dy:-12)],Array(repeating:icon,count:33)] {
            precondition(WingSelection.smallTarget(blockers,to:CGPoint(x:336,y:312),grid:grid) == nil)
        }
        precondition(WingSelection.smallTarget([icon],to:CGPoint(x:349,y:312),grid:grid) == nil)
        let far = icon.offsetBy(dx:250,dy:0)
        let nearMiss = CGPoint(x:380,y:312)
        precondition(WingSelection.smallTarget([icon,far],to:nearMiss,grid:grid) == 0)
        precondition(WingSelection.smallTarget([icon,far,icon.offsetBy(dx:0,dy:100)],to:nearMiss,grid:grid) == nil)
        precondition(WingSelection.smallTarget([icon,far],to:CGPoint(x:397,y:312),grid:grid) == nil)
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
        // End-to-end replay through the same projection, ranking and dwell
        // rules as the small-icon trial, including delayed speech and pinch.
        for voice in [true,false] {
            var focus = WingFixation(), gate = WingDwell(), gesture = WingPinch()
            let icon = CGRect(x:588,y:438,width:24,height:24)
            let layout = [icon,icon.offsetBy(dx:400,dy:0)]
            var spoken: UUID?
            var fired = 0
            for i in 0...21 {
                let t = Double(i)/8
                let jitter = [0.0,0.002,-0.002,0.001,-0.001][i%5]
                let eye = WingEyes(0.5+jitter,0,0.5,0.5,0.3)
                let position = focus.update(eye,model:model,at:t)
                let choice = position.flatMap { pos in
                    WingSelection.smallTarget(layout,to:CGPoint(x:(pos.x+0.5)*400,y:(pos.y+0.5)*300),grid:grid)
                }
                gate.observe(choice == 0 ? id : nil,now:t)
                if voice {
                    if i == 12 { spoken = gate.speechTicket(now:t) }
                    if i == 20 && WingSelection.voice("click that") && gate.consume(spoken,now:t) { fired += 1 }
                } else if let ticket = gate.ticket {
                    if gesture.update(0.1) && gate.consume(ticket,now:t) { fired += 1 }
                } else { gesture.prepare(choice == nil ? nil : 1) }
            }
            precondition(fired == 1)
        }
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
        // A second utterance arrives while the first request is outstanding.
        var buffer = WingCommandBuffer()
        func phrase(_ token: UUID, _ time: Double) {
            for _ in 0..<8 { buffer.append(Data(repeating:10,count:1920),now:time,ticket:{token}) }
            for _ in 0..<11 { buffer.append(Data(repeating:0,count:1920),now:time,ticket:{UUID()}) }
        }
        let secondToken = UUID()
        phrase(id,1); phrase(secondToken,2)
        precondition(buffer.next(now:2.1)?.token == id)
        precondition(buffer.next(now:2.2)?.token == secondToken)
        precondition(buffer.next(now:2.3) == nil)
        phrase(id,3)
        precondition(buffer.next(now:5.1) == nil)
        phrase(id,6); phrase(secondToken,7); phrase(id,7.9)
        precondition(buffer.next(now:8)?.token == secondToken)
        var clips = LiltwingClips()
        for _ in 0..<4 { _ = clips.push(Data(repeating:10,count:1920)) }
        precondition(clips.collecting)
        for _ in 0..<20 { _ = clips.push(Data(repeating:0,count:1920)) }
        precondition(!clips.collecting)
        print("Selection checks passed: synthetic gaze, targets, voice, pinch, ambiguity, cancellation and duplicate input")
    }
}
