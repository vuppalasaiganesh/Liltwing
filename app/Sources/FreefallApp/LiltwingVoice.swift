import AppKit
import AVFoundation
import FreefallClient
import FreefallCore
import Speech

private final class DirectOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum LiltwingGroq {
    enum Failure: Error, Equatable { case quota, key, provider, empty }
    /// Kept for keys saved by Liltwing and Lit.
    static let account = "LILTWING_GROQ_FREE"
    /// One session for the whole run, so requests reuse an open connection
    /// instead of paying for a new secure handshake each time. Ephemeral: no
    /// cookies or cache on disk; redirects are still refused.
    private static let client: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpMaximumConnectionsPerHost = 2
        c.urlCache = nil
        return URLSession(configuration: c, delegate: DirectOnly(), delegateQueue: nil)
    }()

    /// Opens the connection while the user is still saying the command.
    static func warmUp(_ provider: WingTranscriber) {
        guard let r = LiltwingUpload.warmUp(provider) else { return }
        client.dataTask(with: r).resume()
    }

    static func transcribe(_ pcm: Data, key: String, via provider: WingTranscriber = .groq) async throws -> String {
        let (data, response) = try await client.data(for: LiltwingUpload.request(pcm, key: key, via: provider))
        return try decode(data, status: (response as? HTTPURLResponse)?.statusCode)
    }

    static func decode(_ data: Data, status: Int?) throws -> String {
        switch status {
        case 200: break
        case 400 where String(decoding: data, as: UTF8.self).contains("API_KEY"): throw Failure.key
        case 401, 403: throw Failure.key
        case 429: throw Failure.quota
        default: throw Failure.provider
        }
        guard let text = LiltwingUpload.text(from: data) else { throw Failure.provider }
        guard !LiltwingTurns.words(text).isEmpty else { throw Failure.empty }
        return text
    }
}

/// Main-queue owner. A generation invalidates permission, recognition and network callbacks on stop.
final class LiltwingVoice {
    private weak var state: AppState?
    private let mic = MicStreamer()
    private var recognizer: SFSpeechRecognizer?
    private var recognition: SFSpeechRecognitionTask?
    private var upload: Task<Void, Never>?
    private var clips = LiltwingClips()
    private var turns = LiltwingTurns()
    private var draft = LiltwingDraft()
    private var context = WingContext()
    private var navigation: WingNavigation?
    private var activated: pid_t?
    private var navigationOrigin: pid_t?
    private var editor: WingEditor?
    private var inserted: String?
    private var receipt = WingReceipt()
    private var pendingButton: AXNode?
    private var sendDeadline = 0.0
    private var verification: UUID?
    private var interruptRequest: SFSpeechAudioBufferRecognitionRequest?
    private var interruptTask: SFSpeechRecognitionTask?
    private var interruptFrames = 0
    private var sleepObserver: NSObjectProtocol?
    private var working: Bool {
        guard let s = state else { return true }
        return s.session?.busy != false || [.thinking, .working, .waiting, .paused].contains(s.label)
    }
    private var generation = UUID()
    private var blockedUntil = 0.0
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var key = ""
    private var transcriber: WingTranscriber = .device
    private var owner: ObjectIdentifier?
    private var mode: InputMode?
    private var pending = false
    private var wasBusy = false
    private var foreground: pid_t? { NSWorkspace.shared.frontmostApplication?.processIdentifier }

    init(_ state: AppState) {
        self.state = state
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.disable("Paused for sleep. Restart hands-free when ready.") }
    }

    deinit {
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
    }

    private func eligible(_ s: AppState) -> Bool {
        s.status == .connected && s.disclosureAccepted && s.confirmRisky && !s.live && !s.listening &&
        s.forcedMode == nil &&
        s.brainURL == Freefall.defaultBrainURL && s.session?.stopped == false && s.mode != .drive
    }

    func enable() {
        guard let s = state, eligible(s), let client = s.session else {
            state?.wingMessage = "Connect Wing to its brain with any model, keep confirmations on, and leave Live, push-to-talk and Drive off."
            return
        }
        let choice = s.wingSpeech
        transcriber = WingTranscriber.resolve(choice, modelProvider: s.provider + " " + s.model, keepLocal: s.voiceKeptLocal,
                                              hasKey: { KeychainStore.read(account: $0)?.isEmpty == false })
        let secret = transcriber.accounts.lazy.compactMap { KeychainStore.read(account: $0) }.first { !$0.isEmpty } ?? ""
        if choice != .auto && choice != transcriber {
            s.wingMessage = "No \(choice.label) key saved. Using \(transcriber.label)."
        }
        guard let local = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), local.supportsOnDeviceRecognition else {
            s.wingMessage = "English on-device speech recognition is unavailable."
            return
        }
        recognizer = local
        key = secret
        s.wingTranscriberLabel = transcriber.label
        s.wingCount = (s.defaults.array(forKey: "liltwingGroqRequests") as? [Double] ?? [])
            .filter { Date().timeIntervalSince1970 - $0 < 86400 }.count
        owner = ObjectIdentifier(client)
        mode = s.mode
        s.wingActive = true
        s.wingMessage = "Checking speech permissions…"
        let token = generation
        SFSpeechRecognizer.requestAuthorization { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.generation == token else { return }
                guard result == .authorized else { self.disable("Speech permission required."); return }
                AVCaptureDevice.requestAccess(for: .audio) { [weak self] ok in
                    DispatchQueue.main.async {
                        guard let self, self.generation == token else { return }
                        guard ok else { self.disable("Microphone permission required."); return }
                        self.start(token)
                    }
                }
            }
        }
    }

    func disable(_ reason: String = "Off") {
        generation = UUID()
        if verification != nil { state?.session?.userStop() }
        mic.onChunk = nil
        mic.stop()
        recognition?.cancel()
        recognition = nil
        upload?.cancel()
        upload = nil
        clips = LiltwingClips()
        queued.removeAll()
        clearConversation()
        endInterrupt()
        pending = false
        wasBusy = false
        key = ""
        state?.wingActive = false
        state?.wingMessage = reason
    }

    private func valid() -> Bool {
        guard let s = state, let client = s.session, ObjectIdentifier(client) == owner, s.mode == mode, eligible(s) else {
            disable("Session changed. Start hands-free again.")
            return false
        }
        return true
    }

    private func start(_ token: UUID) {
        guard valid() else { return }
        mic.deviceID = state?.chosenMicrophone
        mic.onChunk = { [weak self] data in
            DispatchQueue.main.async {
                guard let self, self.generation == token else { return }
                self.receive(data)
            }
        }
        do { try mic.start(); state?.wingMessage = "Say “Hey Wing”" }
        catch { disable("Could not open microphone.") }
    }

    private func receive(_ data: Data) {
        guard valid(), let s = state, let client = s.session else { return }
        let speaking = (client.speaker as? SystemSpeech)?.isSpeaking == true
        if speaking { blockedUntil = now + 0.85 }
        if speaking || working { wasBusy = true }
        if wasBusy && !working && now >= blockedUntil {
            if turns.awake(now) { turns.extend(now) }
            wasBusy = false
        }
        if speaking || upload != nil {
            // Spoken replies would echo into the microphone, and a second command
            // must not race an upload: only an explicit local interrupt counts.
            clips = LiltwingClips()
            queued.removeAll()
            listenForStop(data)
            return
        }
        endInterrupt()
        guard now >= blockedUntil else { clips = LiltwingClips(); queued.removeAll(); return }
        // While the previous clip is still being recognized on device, keep
        // segmenting instead of discarding speech, so "Hey Wing … open Safari"
        // with a pause keeps its second half. Finished clips wait (at most two).
        let idle = !pending
        if idle {
            if !turns.awake(now) && (editor != nil || navigation != nil) { clearConversation() }
            if sendDeadline > 0 && now >= sendDeadline {
                clearConversation()
                s.wingMessage = "Send confirmation expired. Nothing sent."
            }
            advanceNavigation()
            if !turns.awake(now) { draft.reset() }
            if !turns.awake(now) && s.wingMessage == "Listening for a follow-up" { s.wingMessage = "Say “Hey Wing”" }
        }
        if let pcm = clips.push(data), queued.count < 2 {
            queued.append(Clip(pcm: pcm, front: foreground, busy: working))
        }
        guard idle, !queued.isEmpty else { return }
        recognize(queued.removeFirst())
    }

    private struct Clip { let pcm: Data; let front: pid_t?; let busy: Bool }

    private func recognize(_ clip: Clip) {
        let pcm = clip.pcm
        guard let recognizer,
              let buffer = AVAudioPCMBuffer(pcmFormat: PCMConverter.outputFormat, frameCapacity: AVAudioFrameCount(pcm.count / 2)),
              let dst = buffer.int16ChannelData?[0] else { return }
        buffer.frameLength = buffer.frameCapacity
        pcm.copyBytes(to: UnsafeMutableRawBufferPointer(start: dst, count: pcm.count))
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.contextualStrings = ["Hey Wing", "Hey Freefall", "Jarvis", "Codex"]
        pending = true
        let token = generation
        let front = clip.front
        let busy = clip.busy
        let id = UUID()
        clipID = id
        recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard result?.isFinal == true || error != nil else { return }
            DispatchQueue.main.async {
                guard let self, self.generation == token, self.clipID == id else { return }
                self.clipID = nil
                self.recognition = nil
                guard self.valid() else { return }
                let text = result?.bestTranscription.formattedString ?? ""
                self.route(text, pcm: pcm, token: token, front: front, busy: busy)
            }
        }
        request.append(buffer)
        request.endAudio()
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.generation == token, self.clipID == id else { return }
            self.clipID = nil
            self.recognition?.cancel()
            self.recognition = nil
            self.pending = false
        }
    }
    private var clipID: UUID?
    private var queued: [Clip] = []

    private func route(_ local: String, pcm: Data, token: UUID, front: pid_t?, busy: Bool) {
        pending = false
        if !turns.awake(now) { draft.reset() }
        switch turns.evaluate(local, now: now) {
        case .stop: state?.stop(); return
        case .sleep, .ignore:
            if !turns.awake(now) { clearConversation(); state?.wingMessage = "Say “Hey Wing”" }
            return
        case .wake:
            guard !working else { return }
            state?.wingMessage = "Listening for a follow-up"
            LiltwingGroq.warmUp(transcriber)
            // A short chime instead of speech: a spoken reply mutes the microphone
            // until it ends, and people start the command right after the wake phrase.
            NSSound(named: "Tink")?.play()
            return
        case .transcribe: break
        case .command: return
        }
        guard !busy, !working, front != nil, front == foreground else {
            if front != foreground { clearConversation() }
            return
        }
        guard let s = state else { return }
        if transcriber == .device {
            // The Mac already heard the whole clip: no key, nothing leaves the Mac.
            switch turns.evaluate(local, now: now, cloud: true) {
            case .command(let command):
                s.wingMessage = "Listening for a follow-up"
                dispatch(command, local: local, front: front!, state: s)
            case .stop: s.stop()
            default: clearConversation(); s.wingMessage = "Say “Hey Wing”"
            }
            return
        }
        let storage = "liltwingGroqRequests"
        let limits = transcriber.limits
        var usage = WingUsage(s.defaults.array(forKey: storage) as? [Double] ?? [], day: limits.day, minute: limits.minute)
        guard usage.reserve(at: Date().timeIntervalSince1970) else {
            disable("Hands-free limit reached for today. Wait before restarting.")
            return
        }
        s.defaults.set(usage.timestamps, forKey: storage)
        s.wingCount = usage.timestamps.count
        pending = true
        state?.wingMessage = "Transcribing with \(transcriber.label)…"
        upload = Task { @MainActor [weak self] in
            guard let self, token == self.generation else { return }
            defer { if token == self.generation { self.pending = false; self.upload = nil } }
            do {
                let text = try await LiltwingGroq.transcribe(pcm, key: self.key, via: self.transcriber)
                guard token == self.generation, self.valid(), let s = self.state else { return }
                guard let front, front == self.foreground, !self.working else {
                    self.clearConversation()
                    s.wingMessage = "Focus changed. Request dropped."
                    return
                }
                switch self.turns.evaluate(text, now: self.now, cloud: true) {
                case .command(let command):
                    s.wingMessage = "Listening for a follow-up"
                    self.dispatch(command, local: local, front: front, state: s)
                case .stop: s.stop()
                default: self.clearConversation(); s.wingMessage = "Say “Hey Wing”"
                }
            } catch {
                guard token == self.generation else { return }
                switch error {
                case LiltwingGroq.Failure.empty:
                    self.clearConversation()
                    self.state?.wingMessage = "No speech detected. Say the wake phrase again."
                case LiltwingGroq.Failure.key: self.disable("\(self.transcriber.label) rejected the key. Check Settings > Keys.")
                case LiltwingGroq.Failure.quota: self.disable("\(self.transcriber.label) quota reached. Wait, or pick another speech service.")
                default: self.disable("Transcription unavailable. Request discarded.")
                }
            }
        }
    }
}

extension LiltwingVoice {
    private func clearConversation() {
        turns.reset()
        draft.reset()
        context = WingContext()
        navigation = nil
        activated = nil
        editor = nil
        inserted = nil
        receipt = WingReceipt()
        pendingButton = nil
        sendDeadline = 0
        verification = nil
    }

    private func reply(_ text: String) {
        state?.wingMessage = String(text.prefix(110))
        state?.showAnswer(text)
        if !LiltwingTurns.addressedElsewhere(text) && !WingContext.interrupt(text), let speaker = state?.session?.speaker {
            speaker.speak(text)
            // Cloud voices give no "still speaking" signal: mute the wake check for
            // about as long as the reply takes to say, so it cannot wake itself.
            if !(speaker is SystemSpeech) { blockedUntil = max(blockedUntil, now + 1.0 + Double(text.count) / 14) }
        }
    }

    private func endInterrupt() {
        guard interruptRequest != nil else { return }
        interruptRequest = nil
        interruptTask?.cancel()
        interruptTask = nil
        interruptFrames = 0
    }

    /// During output or upload, only an explicit local interrupt is recognized.
    private func listenForStop(_ data: Data) {
        guard let recognizer else { return }
        if interruptFrames >= 600 { endInterrupt() }
        if interruptRequest == nil {
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.requiresOnDeviceRecognition = true
            req.shouldReportPartialResults = true
            req.contextualStrings = ["Wing stop"]
            interruptRequest = req
            interruptTask = recognizer.recognitionTask(with: req) { [weak self, weak req] result, error in
                DispatchQueue.main.async {
                    guard let self, let req, self.interruptRequest === req else { return }
                    if let text = result?.bestTranscription.formattedString,
                       WingContext.interrupt(text) { self.state?.stop() }
                    if error != nil || result?.isFinal == true { self.endInterrupt() }
                }
            }
        }
        guard let b = AVAudioPCMBuffer(pcmFormat: PCMConverter.outputFormat, frameCapacity: AVAudioFrameCount(data.count / 2)),
              let dst = b.int16ChannelData?[0] else { return }
        b.frameLength = b.frameCapacity
        data.copyBytes(to: UnsafeMutableRawBufferPointer(start: dst, count: data.count))
        interruptRequest?.append(b)
        interruptFrames += 1
    }

    func taskUpdated(_ t: TaskUpdated) {
        guard t.origin == "user" else { return }
        navigation?.event(id: t.task_id, title: t.title, status: t.state)
        if t.state == "stopped" {
            clearConversation()
            state?.wingMessage = "Task stopped. Say the wake phrase to try again."
        }
    }

    private func advanceNavigation() {
        guard let plan = navigation else { return }
        if now >= plan.deadline {
            navigation = nil
            reply("I couldn't verify the browser. No shortcut sent.")
            return
        }
        guard plan.completed, !working else { return }
        if foreground != navigationOrigin && NSWorkspace.shared.frontmostApplication?.bundleIdentifier != plan.bundle {
            navigation = nil
            reply("The active app changed. Navigation stopped.")
            return
        }
        if plan.ready(bundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier, busy: working, now: now) {
            navigation = nil
            state?.session?.sendText(plan.next)
        } else if activated == nil, let app = NSRunningApplication.runningApplications(withBundleIdentifier: plan.bundle).first {
            activated = app.processIdentifier
            app.activate(options: [])
        }
    }

    private func dispatch(_ command: String, local: String, front: pid_t, state s: AppState) {
        let key = LiltwingTurns.words(command)
        let heard = LiltwingTurns.words(local)
        navigation = nil
        activated = nil
        if verification != nil { reply("Wait for the field check."); return }
        if sendDeadline > 0 {
            defer { pendingButton = nil; sendDeadline = 0; receipt = WingReceipt(); editor = nil; inserted = nil }
            guard now < sendDeadline, key == "confirm send", heard == key, let field = editor,
                  let text = inserted, field.isCodex, s.mode == .background, s.confirmRisky,
                  let prior = pendingButton, let button = field.sendButton(),
                  CFEqual(prior.element, button.element), field.matches(text), button.perform("AXPress") else {
                reply("Submission cancelled. Check the draft.")
                return
            }
            let token = generation
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self, token == self.generation else { return }
                self.reply(field.matches("") ? "The composer cleared." : "Check Codex. Submission is unverified.")
            }
            return
        }
        if key == "send it" || key == "confirm send" || heard == "send it" || heard == "confirm send" {
            let button = editor?.sendButton()
            guard let field = editor, let text = inserted, field.isCodex, s.mode == .background,
                  receipt.consume(local: local, remote: command, current: text,
                                  sameEditor: field.matches(text), buttons: button == nil ? 0 : 1, now: now)
            else { reply("No verified Codex draft. Nothing sent."); return }
            pendingButton = button
            sendDeadline = now + 15
            reply("Review the Codex draft. Say confirm send within fifteen seconds or cancel.")
            return
        }
        if !draft.active {
            editor = nil
            inserted = nil
            receipt = WingReceipt()
        }
        if !draft.active && ["start dictation", "take dictation"].contains(key) {
            guard s.mode == .background, let field = WingEditor() else {
                reply("Focus an empty editable field in Background mode first.")
                return
            }
            editor = field
        }
        if draft.active && !draft.validateFocus(editor?.matches("") == true) {
            clearConversation()
            reply("The field changed. Draft discarded.")
            return
        }
        switch draft.process(command, front: front) {
        case .reply(let message):
            if !draft.active { editor = nil }
            reply(message)
        case .insert(let body):
            guard let field = editor, field.matches(""), s.session?.insertVoiceDraft(body, editor: field) == true else {
                clearConversation()
                reply("The editor changed or is unavailable. Nothing inserted.")
                return
            }
            let ticket = UUID()
            verification = ticket
            checkInsertion(field, body, ticket, remaining: 48)
        case .forward(let request):
            if s.mode == .background, s.captureMode != .app, let plan = WingNavigation(command, now: now) {
                navigationOrigin = front
                navigation = plan
                s.session?.sendText(plan.first)
                return
            }
            switch context.route(request, pid: front, now: now) {
            case .request(let text): s.session?.sendText(text)
            case .clarify: reply("Which button? Please say its name.")
            case .showHelp: reply("Ask where a button is, open Safari, start dictation, or say go to sleep.")
            case .preferences:
                guard s.companion.memoryEnabled else { reply("Memory is off."); return }
                let saved = s.memory.contents.preferences.map(\.text)
                reply(saved.isEmpty ? "No saved preferences." : saved.joined(separator: ". "))
            case .remember(let text):
                guard s.companion.memoryEnabled else { reply("Memory is off."); return }
                let before = s.memory.contents
                s.remember(task: text)
                reply(s.memory.contents != before && s.memory.load() == s.memory.contents ?
                      "Preference saved." : "I couldn't save that preference.")
            }
        }
    }

    private func checkInsertion(_ field: WingEditor, _ text: String, _ ticket: UUID, remaining: Int) {
        guard verification == ticket, valid() else { return }
        if field.matches(text) {
            verification = nil
            inserted = text
            receipt.issue(text, now: now)
            reply("Text verified in the field.")
        } else if remaining == 0 {
            clearConversation()
            state?.stop()
            reply("Insertion unverified. Check the field before trying again.")
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.checkInsertion(field, text, ticket, remaining: remaining - 1)
            }
        }
    }
}
