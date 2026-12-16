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
    static let account = "LILTWING_GROQ_FREE"
    static func transcribe(_ pcm: Data, key: String) async throws -> String {
        struct Response: Decodable { let text: String }
        let client = URLSession(configuration: .ephemeral, delegate: DirectOnly(), delegateQueue: nil)
        defer { client.invalidateAndCancel() }
        let (data, response) = try await client.data(for: LiltwingUpload.request(pcm, key: key))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Response.self, from: data).text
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
    private var working: Bool {
        guard let s = state else { return true }
        return s.session?.busy != false || [.thinking, .working, .waiting, .paused].contains(s.label)
    }
    private var generation = UUID()
    private var blockedUntil = 0.0
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var key = ""
    private var owner: ObjectIdentifier?
    private var mode: InputMode?
    private var pending = false
    private var wasBusy = false
    private var foreground: pid_t? { NSWorkspace.shared.frontmostApplication?.processIdentifier }

    init(_ state: AppState) { self.state = state }

    private func eligible(_ s: AppState) -> Bool {
        s.status == .connected && s.disclosureAccepted && s.confirmRisky && !s.live && !s.listening &&
        s.useChatGPTPlan && s.voiceEngine == .system && !s.voiceKeptLocal && s.forcedMode == nil &&
        s.brainURL == Freefall.defaultBrainURL && s.session?.stopped == false && s.mode != .drive
    }

    func enable() {
        guard let s = state, eligible(s), let client = s.session else {
            state?.wingMessage = "Connect the ChatGPT plan on the default local endpoint. Enable confirmations, choose system voice and leave Live, local-only speech and Drive off."
            return
        }
        guard let secret = KeychainStore.read(account: LiltwingGroq.account), secret.hasPrefix("gsk_") else {
            s.wingMessage = "Save your Groq Free key first."
            return
        }
        guard let local = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), local.supportsOnDeviceRecognition else {
            s.wingMessage = "English on-device speech recognition is unavailable."
            return
        }
        recognizer = local
        key = secret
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
        mic.onChunk = nil
        mic.stop()
        recognition?.cancel()
        recognition = nil
        upload?.cancel()
        upload = nil
        clips = LiltwingClips()
        turns.reset()
        draft.reset()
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
        do { try mic.start(); state?.wingMessage = "Say “Hey Liltwing”" }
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
        guard !pending, now >= blockedUntil else { clips = LiltwingClips(); return }
        if !turns.awake(now) && !pending { draft.reset() }
        if !turns.awake(now) && s.wingMessage == "Listening for a follow-up" { s.wingMessage = "Say “Hey Liltwing”" }
        guard let pcm = clips.push(data), let recognizer,
              let buffer = AVAudioPCMBuffer(pcmFormat: PCMConverter.outputFormat, frameCapacity: AVAudioFrameCount(pcm.count / 2)),
              let dst = buffer.int16ChannelData?[0] else { return }
        buffer.frameLength = buffer.frameCapacity
        pcm.copyBytes(to: UnsafeMutableRawBufferPointer(start: dst, count: pcm.count))
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.contextualStrings = ["Hey Liltwing", "Hey Freefall", "Jarvis", "Codex"]
        pending = true
        let token = generation
        let front = foreground
        let busy = working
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

    private func route(_ local: String, pcm: Data, token: UUID, front: pid_t?, busy: Bool) {
        pending = false
        if !turns.awake(now) { draft.reset() }
        switch turns.evaluate(local, now: now) {
        case .stop: state?.stop(); return
        case .sleep, .ignore:
            if !turns.awake(now) { draft.reset(); state?.wingMessage = "Say “Hey Liltwing”" }
            return
        case .wake:
            guard !working else { return }
            state?.wingMessage = "Listening for a follow-up"
            state?.session?.speaker?.speak("I'm listening.")
            return
        case .transcribe: break
        case .command: return
        }
        guard !busy, !working, front != nil, front == foreground else { return }
        pending = true
        state?.wingMessage = "Transcribing with Groq…"
        upload = Task { @MainActor [weak self] in
            guard let self, token == self.generation else { return }
            defer { if token == self.generation { self.pending = false; self.upload = nil } }
            do {
                let text = try await LiltwingGroq.transcribe(pcm, key: self.key)
                guard token == self.generation, self.valid(), let s = self.state else { return }
                guard let front, front == self.foreground, !self.working else {
                    self.turns.reset()
                    s.wingMessage = "Focus changed. Request dropped."
                    return
                }
                switch self.turns.evaluate(text, now: self.now, cloud: true) {
                case .command(let command):
                    s.wingMessage = "Listening for a follow-up"
                    switch self.draft.process(command, front: front) {
                    case .forward(let request):
                        s.session?.sendText(request)
                    case .reply(let reply):
                        s.wingMessage = reply
                        s.showAnswer(reply)
                        s.session?.speaker?.speak(reply)
                    }
                case .stop: s.stop()
                default: self.turns.reset(); s.wingMessage = "Say “Hey Liltwing”"
                }
            } catch {
                if token == self.generation { self.disable("Groq unavailable or quota reached. No action taken.") }
            }
        }
    }
}
