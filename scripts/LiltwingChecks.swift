import Foundation


@main struct LiltwingTests {
    func noWakeNoCloud() {
        var t = LiltwingTurns()
        for phrase in ["", "open Safari", "they said hey Liltwing", "hey wing", "send it", "Hey Jarvis"] {
            precondition(t.evaluate(phrase, now: 1) == .ignore)
        }
    }

    func oneBreath() {
        var t = LiltwingTurns()
        precondition(t.evaluate("Hey Lilt Wing, open Safari.", now: 1) == .transcribe)
        precondition(!t.awake(1))
        precondition(t.evaluate("Open Safari", now: 2, cloud: true) == .ignore)
        precondition(t.evaluate("Hey, Liltwing! Open Safari.", now: 3, cloud: true) == .command("Open Safari."))
    }

    func consecutiveAndExpiry() {
        var t = LiltwingTurns()
        precondition(t.evaluate("Hey Freefall", now: 0) == .wake)
        precondition(t.evaluate("next tab", now: 29) == .transcribe)
        precondition(t.evaluate("Next tab", now: 29, cloud: true) == .command("Next tab"))
        precondition(t.evaluate("Click it", now: 58) == .transcribe)
        precondition(t.evaluate("Click it", now: 59, cloud: true) == .ignore)
    }

    func otherAssistantClosesChat() {
        var t = LiltwingTurns()
        for phrase in ["Hey, Jarvis, check mail", "Jervis", "Hey Google", "Siri", "Hey Liltwing, ask Alexa"] {
            t.extend(0)
            precondition(t.evaluate(phrase, now: 5) == .ignore)
            precondition(!t.awake(5))
        }
    }

    func localStop() {
        var t = LiltwingTurns()
        precondition(t.evaluate("Hey Free Fall, stop!", now: 2) == .stop)
        t.extend(3)
        precondition(t.evaluate("Go to sleep.", now: 4) == .sleep)
        precondition(!t.awake(4))
    }

    let silence = Data(repeating: 0, count: 1920)
    let voice = Data(repeating: 10, count: 1920)
    func clipAndWav() {
        var c = LiltwingClips()
        for _ in 0..<100 { precondition(c.push(silence) == nil) }
        for _ in 0..<10 { precondition(c.push(voice) == nil) }
        for _ in 0..<17 { precondition(c.push(silence) == nil) }
        let pcm = c.push(silence) ?? Data()
        precondition(pcm.count == 33 * 1920)
        let wav = LiltwingAudio.wav(pcm)
        precondition(wav.count == pcm.count + 44)
        precondition(wav.prefix(4) == Data("RIFF".utf8))
        precondition(wav.suffix(pcm.count) == pcm)
    }

    func longUtteranceDiscarded() {
        var c = LiltwingClips()
        for _ in 0..<500 { precondition(c.push(voice) == nil) }
        for _ in 0..<25 { precondition(c.push(silence) == nil) }
    }
func LiltwingGroqUsesFixedHostAndNoKeyInBody() {
    let r = LiltwingUpload.request(Data([0,0]), key: "synthetic-only")
    precondition(r.url?.absoluteString == "https://api.groq.com/openai/v1/audio/transcriptions")
    precondition(r.httpMethod == "POST")
    precondition(r.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-only")
    let body = String(decoding: r.httpBody ?? Data(), as: UTF8.self)
    precondition(body.contains("whisper-large-v3"))
    precondition(!body.contains("synthetic-only"))
}

    func noiseRecovery() {
        var c = LiltwingClips()
        let fan = Data(repeating: 3, count: 1920)
        for _ in 0..<100 { precondition(c.push(fan) == nil) }
        for _ in 0..<10 { precondition(c.push(voice) == nil) }
        for _ in 0..<17 { precondition(c.push(fan) == nil) }
        precondition(c.push(fan) != nil)
    }

    func dictation() {
        var d = LiltwingDraft()
        _ = d.process("Start dictation", front: 1)
        precondition(d.active)
        precondition(d.process("Delete the old files.", front: 1) == .reply("Added."))
        _ = d.process("This part will be undone.", front: 1)
        _ = d.process("Scratch that.", front: 1)
        _ = d.process("Send it", front: 1)
        precondition(d.process("Type draft", front: 1) == .forward("type \"Delete the old files.\""))
        precondition(!d.active)
        _ = d.process("Start dictation", front: 1)
        _ = d.process("Private text", front: 1)
        precondition(d.process("Type draft", front: 2) == .reply("The app changed. Draft discarded."))
        precondition(!d.active)
    }

    static func main() {
        let suite = Self()
        suite.noWakeNoCloud()
        suite.oneBreath()
        suite.consecutiveAndExpiry()
        suite.otherAssistantClosesChat()
        suite.localStop()
        suite.clipAndWav()
        suite.longUtteranceDiscarded()
        suite.LiltwingGroqUsesFixedHostAndNoKeyInBody()
        suite.noiseRecovery()
        suite.dictation()
        print("Passed 10 offline Liltwing checks")
    }
}
