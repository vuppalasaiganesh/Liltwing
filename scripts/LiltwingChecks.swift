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
        precondition(body.contains("name=\"prompt\"\r\n\r\nHey Liltwing.\r\n"))
        precondition(!body.contains("synthetic-only"))
    }

    func wakeSpellings() {
        for phrase in ["Hey Lil Twing", "Hey, little wing.", "Hey lil wing", "Hey Lit Wing", "Hi Liltwing",
                       "Okay, hey Liltwing", "Hay lil twin", "Hey Free Fall"] {
            var t = LiltwingTurns()
            precondition(t.evaluate(phrase, now: 0) == .wake, phrase)
        }
        for phrase in ["Hey wing", "Hey lil", "Hey little one", "Hey listen", "Hey there", "Hey lily, open Safari",
                       "They said hey Liltwing", "Hey light"] {
            var t = LiltwingTurns()
            precondition(t.evaluate(phrase, now: 0) == .ignore, phrase)
        }
        // One breath: each recognizer may spell the name differently, but both must hear it.
        var t = LiltwingTurns()
        precondition(t.evaluate("Hey lil twing open Safari", now: 1) == .transcribe)
        precondition(t.evaluate("Hey Little Wing, open Safari.", now: 2, cloud: true) == .command("open Safari."))
        var u = LiltwingTurns()
        precondition(u.evaluate("Hey lil twing open Safari", now: 1) == .transcribe)
        precondition(u.evaluate("Open Safari.", now: 2, cloud: true) == .ignore)
        precondition(LiltwingTurns.distance("kitten", "sitting") == 3)
        precondition(LiltwingTurns.distance("", "abc") == 3 && LiltwingTurns.distance("abc", "") == 3)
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
        precondition(d.active && d.validateFocus(true))
        precondition(d.process("Delete the old files.", front: 1) == .reply("Added."))
        _ = d.process("This part will be undone.", front: 1)
        _ = d.process("Scratch that.", front: 1)
        _ = d.process("Send it", front: 1)
        precondition(d.process("Type draft", front: 1) == .insert("Delete the old files."))
        precondition(!d.active)
        _ = d.process("Start dictation", front: 1)
        _ = d.process("Private text", front: 1)
        precondition(d.process("Type draft", front: 2) == .reply("The app changed. Draft discarded."))
        precondition(!d.active)
    }

    func references() {
        var context = WingContext()
        let question = "Where is the Settings button?"
        _ = context.route(question, pid: 1, now: 0)
        precondition(context.route("Click it.", pid: 1, now: 2) == .request("Click the settings button"))
        precondition(context.route("Click it", pid: 1, now: 3) == .clarify)
        for (pid, time) in [(Int32(2), 1.0), (1, 30)] {
            _ = context.route(question, pid: 1, now: 0)
            precondition(context.route("press it", pid: pid, now: time) == .clarify)
        }
        _ = context.route("Where's the Send button?", pid: 1, now: 1)
        precondition(context.route("Please click that", pid: 1, now: 2) == .clarify)
        _ = context.route("Where is Search?", pid: 1, now: 1)
        precondition(context.route("Please click that", pid: 1, now: 31) == .clarify)
        _ = context.route("Show me the delete button", pid: 1, now: 1)
        precondition(context.route("click it", pid: 1, now: 2) == .clarify)
        precondition(context.route("Remember that I like dark mode", pid: 1, now: 2) == .remember("Remember that I like dark mode"))
    }

    func navigation() {
        var plan = WingNavigation("Open Safari, then open a new tab.", now: 0)!
        let safari = "com.apple.Safari"
        plan.event(id: "1", title: plan.first, status: "active")
        plan.event(id: "2", title: plan.first, status: "done")
        precondition(!plan.ready(bundleID: safari, busy: false, now: 1))
        plan.event(id: "1", title: plan.first, status: "done")
        precondition(!plan.ready(bundleID: "other", busy: false, now: 2))
        precondition(!plan.ready(bundleID: safari, busy: true, now: 3))
        precondition(plan.ready(bundleID: safari, busy: false, now: 4))
        precondition(!plan.ready(bundleID: safari, busy: false, now: 16))
        precondition(WingNavigation("Open Safari and create a new tab then pay", now: 0) == nil)
        precondition(WingNavigation("Open Safari then delete my tabs", now: 0) == nil)
    }

    func receipt() {
        var proof = WingReceipt()
        for variant in 0...6 {
            proof.issue("hello", now: 0)
            let ok = proof.consume(local: variant == 1 ? "don't send it" : "Send it.",
                                   remote: variant == 2 ? "send something" : "Send it",
                                   current: variant == 3 ? "edit" : "hello", sameEditor: variant != 4,
                                   buttons: variant == 5 ? 2 : 1, now: variant == 6 ? 31 : 2)
            precondition(ok == (variant == 0))
            precondition(!proof.consume(local: "send it", remote: "send it", current: "hello",
                                        sameEditor: true, buttons: 1, now: 3))
        }
    }

    func quotaAndInterrupt() {
        var usage = WingUsage()
        for _ in 0..<9 { precondition(usage.reserve(at: 0)) }
        precondition(!usage.reserve(at: 59))
        precondition(usage.reserve(at: 61))
        usage = WingUsage(Array(repeating: 1, count: 95))
        precondition(!usage.reserve(at: 4000))
        precondition(usage.reserve(at: 86401))
        precondition(WingContext.interrupt("Hey Lilt Wing, stop."))
        precondition(!WingContext.interrupt("Jarvis, Liltwing stop"))
        precondition(!WingContext.interrupt("Liltwing stop the music"))
        for n in 0..<100 {
            var turns = LiltwingTurns()
            turns.extend(1)
            precondition(turns.evaluate("Hey Jarvis, note number " + String(n), now: 3) == .ignore)
            precondition(!turns.awake(4))
        }
    }

    func codexChat() {
        var context = WingContext()
        for phrase in ["Open a new chat in Codex.", "new chat in codex", "Open a new chat in Code X"] {
            precondition(context.route(phrase, pid: 1, now: 2) ==
                .request("Open Codex, choose New Chat, then focus its empty composer. Stop before typing or sending."))
        }
        let negative = "Don't open a new chat in Codex."
        precondition(context.route(negative, pid: 1, now: 3) == .request(negative))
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
        suite.wakeSpellings()
        suite.noiseRecovery()
        suite.dictation()
        suite.references()
        suite.navigation()
        suite.receipt()
        suite.quotaAndInterrupt()
        suite.codexChat()
        print("Passed 16 offline Liltwing checks")
    }
}
