import AVFoundation
import FreefallCore
import SwiftUI
import Speech
import FreefallClient

/// Calibration is foreground-only. Desktop selection requires a separate opt-in.
final class WingVisionLab: NSObject, ObservableObject, NSWindowDelegate {
    private var window: NSWindow?
    private var camera: WingCamera?
    private var sessionID = UUID()
    private var start = 0.0, last = 0.0
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var samples: [WingEyes] = [], training: [WingEyes] = []
    private var model: WingGaze?
    private var pinch = WingPinch()
    private var palm = WingPalm()
    private var held: Int?, stable = 0
    private let order = [4,0,8,2,6,1,7,3,5]
    private var tested = 0, hits = 0, rejected = 0
    @Published var target: Int?
    @Published var live: Int?
    @Published var selected: Int?
    @Published var prompt = "Camera off"
    @Published var score = ""
    @Published var active = false

    private weak var state: AppState?
    private var pointer: WingPointer?
    @Published var voice = false
    @Published var visual = false
    @Published var learning = false
    private var poses: [Double] = []
    private var pinchModel: WingPinchModel?

    func trainPinch() {
        guard calibrated, pointer == nil else { return }
        poses = []; learning = true; start = now
        pinch = WingPinch()
        prompt = "Hold thumb and index finger apart in view"
    }

    private func trainFrame(_ ratio: Double?, at t: Double) {
        if t - start > 8 {
            learning = false; poses = []
            prompt = "Training timed out. Previous settings retained."
            return
        }
        guard t - start > 1.2, let ratio else { return }
        poses.append(ratio)
        if poses.count == 10 {
            prompt = "Now pinch thumb and index finger together and hold"
            start = t
        } else if poses.count == 20 {
            learning = false
            if let fit = WingPinchModel(spread: Array(poses.prefix(10)),closed: Array(poses.suffix(10))) {
                pinchModel = fit
                prompt = "Pinch learned for this session. Try it on a tile."
            } else { prompt = "Inconsistent samples. Previous settings retained. Try again." }
            poses = []
        }
    }
    var calibrated: Bool { model != nil && tested == 9 && hits >= 7 }

    private var eligible: Bool {
        guard let s = state else { return false }
        return s.mode == .background && s.captureMode == .screen && s.confirmRisky &&
            s.status == .connected && s.session?.stopped == false && s.session?.busy == false &&
            s.forcedMode == nil && s.disclosureAccepted && !s.live && !s.listening && !s.wingActive &&
            ![.thinking,.working,.waiting,.paused].contains(s.label) &&
            (s.session?.speaker as? SystemSpeech)?.isSpeaking != true
    }

    func arm() {
        guard calibrated, !learning, pointer == nil, let window, window.isKeyWindow, let screen = window.screen,
              NSScreen.screens.count == 1, eligible, AXIsProcessTrusted() else {
            prompt = "Connect in Background and Screen mode with confirmations, Accessibility and one display."
            return
        }
        if voice && (MicStreamer.permission != .authorized || SFSpeechRecognizer.authorizationStatus() != .authorized) {
            stop("Voice permission changed. Camera off."); return
        }
        if visual && !CGPreflightScreenCaptureAccess() {
            prompt = "Visual clicks need Screen Recording permission. Stop to change settings."
            return
        }
        let owner = state?.session
        let input = WingPointer(screen: screen, grid: screen.frame,
            allowed: { [weak self, weak owner] in
                guard let self, let owner else { return false }
                return self.active && self.eligible && self.state?.session === owner
            }, end: { [weak self] in self?.close() })
        do { try input.start(voice: voice, visual: visual, device: state?.chosenMicrophone, model: pinchModel) }
        catch { input.stop(); prompt = "On-device English speech unavailable. Try pinch only."; return }
        pointer = input
        stable = 0; palm = WingPalm(); samples = []
        window.orderOut(nil)
    }

    func open(_ state: AppState) {
        if pointer != nil { close(); return }
        self.state = state
        if let window { window.makeKeyAndOrderFront(nil); return }
        guard let screen = NSScreen.main else { return }
        let w = NSWindow(contentRect: .zero, styleMask: [.titled,.closable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.title = "Liltwing • Local gaze lab"
        w.sharingType = .none
        w.contentView = NSHostingView(rootView: WingGrid(lab: self))
        w.setFrame(screen.visibleFrame, display: true)
        w.delegate = self
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }
    func close() { window?.close() }
    func windowWillClose(_ notification: Notification) { stop(); window = nil }
    func windowDidResignKey(_ notification: Notification) { if active && pointer == nil { stop() } }
    func stop(_ reason: String = "Camera off") {
        pointer?.stop(); pointer = nil
        voice = false; visual = false
        poses = []; learning = false; pinchModel = nil
        sessionID = UUID()
        camera?.stop()
        camera = nil
        active = false
        training = []; samples = []; model = nil
        target = nil; live = nil; selected = nil; held = nil
        stable = 0; palm = WingPalm(); pinch = WingPinch()
        prompt = reason
    }
    func begin() {
        guard !active, window?.isKeyWindow == true else { return }
        guard Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil else {
            prompt = "Camera test requires the bundled client."; return
        }
        if voice {
            if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
                prompt = "Allow Speech, then start again."
                SFSpeechRecognizer.requestAuthorization { _ in }
                return
            }
            if MicStreamer.permission == .notDetermined {
                prompt = "Allow microphone, then start again."
                AVCaptureDevice.requestAccess(for: .audio) { _ in }
                return
            }
            guard MicStreamer.permission == .authorized, SFSpeechRecognizer.authorizationStatus() == .authorized else {
                prompt = "Voice permissions missing. Uncheck voice for pinch only."; return
            }
        }
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                prompt = "Allow camera access, then choose Start again."
                AVCaptureDevice.requestAccess(for: .video) { _ in }
            } else { prompt = "Camera permission unavailable. Check Privacy & Security." }
            return
        }
        let requestedVoice = voice, requestedVisual = visual
        stop()
        voice = requestedVoice; visual = requestedVisual
        active = true
        tested = 0; hits = 0; rejected = 0; score = ""
        target = 0
        prompt = "Calibrating 1/9 • Look at the dot and hold your head still"
        let id = sessionID
        start = now; last = now
        camera = WingCamera { [weak self] eyes, ratio, extensions, error, captured in
            DispatchQueue.main.async {
                guard let self, self.sessionID == id else { return }
                if let error { self.stop(error); return }
                self.tick(eyes, ratio, extensions, captured)
            }
        }
        camera?.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 180) { [weak self] in
            if self?.sessionID == id { self?.close() }
        }
    }
    private func tick(_ eyes: WingEyes?, _ ratio: Double?, _ extensions: [Double], _ captured: Double) {
        let t = now
        if t - last > 0.6 { samples = []; stable = 0; palm = WingPalm(); pinch = WingPinch(); live = nil }
        last = t
        if let target {
            guard t - start >= 0.85 else { return }
            if let eyes { samples.append(eyes) }
            if samples.count < 6 && t - start < 5 { return }
            let sample = samples.count >= 6 ? WingEyes.median(samples) : nil
            samples = []; start = t
            if let model {
                let guess = sample.flatMap(model.region)
                if guess == nil { rejected += 1 }
                if guess == target { hits += 1 }
                tested += 1
                if tested < 9 {
                    self.target = order[tested]
                    prompt = "Checking \(tested + 1)/9 • Follow the dot"
                } else {
                    self.target = nil
                    score = "Fresh samples • \(hits)/9 regions correct • \(rejected) uncertain"
                    if hits < 7 { stop("Low accuracy. Adjust lighting and try again."); return }
                    prompt = "Preview only. Arming enables real presses. Hold a palm to stop."
                }
            } else {
                guard let sample else { stop("Eyes not visible. Face the camera and try again."); return }
                training.append(sample)
                if training.count < 9 {
                    self.target = training.count
                    prompt = "Calibrating \(training.count + 1)/9 • Follow the dot"
                } else {
                    model = WingGaze(training)
                    guard model != nil else { stop("Unstable calibration. Keep your head steady and retry."); return }
                    self.target = order[0]
                    prompt = "Checking 1/9 • Follow the dot"
                }
            }
            return
        }
        if learning { trainFrame(ratio, at: t); return }
        if let pointer {
            guard let window, let screen = NSScreen.screens.first else { close(); return }
            if palm.update(spread: ratio, extensions: extensions) { close(); return }
            guard let eyes, t - captured < 0.45 else {
                samples = []; pointer.update(nil, ratio: nil, captured: captured); return
            }
            samples.append(eyes)
            if samples.count > 3 { samples.removeFirst() }
            guard samples.count == 3, let sample = WingEyes.median(samples),
                  let model, let pos = model.position(sample), let raw = model.position(eyes),
                  hypot(pos.x-raw.x,pos.y-raw.y) < 0.32 else {
                pointer.update(nil, ratio: nil, captured: captured); return
            }
            // Map the measured grid centers to Quartz points, including the header and padding.
            let rect = window.convertToScreen(window.contentLayoutRect)
            let dx = (rect.width - 48 + 12) / 3
            let dy = (rect.height - 48 - 55 - 12 + 12) / 3
            let pt = CGPoint(x: rect.minX + 18 + (pos.x + 0.5) * dx,
                             y: screen.frame.maxY - rect.maxY + 85 + (pos.y + 0.5) * dy)
            pointer.update(pt, ratio: ratio, captured: captured)
            return
        }
        if palm.update(spread: ratio, extensions: extensions) { selected = nil }
        guard let eyes, let region = model?.region(eyes) else {
            stable = 0; live = nil; pinch = WingPinch(); return
        }
        if held != region { held = region; stable = 0; palm = WingPalm(); pinch = WingPinch() }
        stable += 1
        live = stable >= 3 ? region : nil
        if pinch.update(ratio, model: pinchModel), live != nil { selected = region }
    }
}

private struct WingGrid: View {
    @ObservedObject var lab: WingVisionLab
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading) {
                    Text(lab.prompt).font(.headline)
                    Text(lab.score.isEmpty ? "Local preview • No clicks until armed" : lab.score)
                }
                Spacer()
                if !lab.active {
                    VStack(alignment: .leading) {
                        Toggle("Local voice for clicks", isOn: $lab.voice)
                        Toggle("Visual clicks • read screen near gaze", isOn: $lab.visual)
                            .help("Local OCR and shape detection. Repeat to click the highlighted coordinates.")
                    }.fixedSize()
                }
                if lab.calibrated && !lab.learning {
                    Button("Train pinch") { lab.trainPinch() }
                    Button("Arm desktop clicks") { lab.arm() }
                }
                if lab.active { Button("Stop camera") { lab.stop() } }
                else { Button("Start camera test") { lab.begin() } }
                Button("Close") { lab.close() }.keyboardShortcut(.cancelAction)
            }.frame(height: 55)
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 12) {
                    ForEach(0..<3, id: \.self) { column in
                        tile(row * 3 + column)
                    }
                }
            }
        }.padding(24).background(Color.black).foregroundStyle(.white).preferredColorScheme(.dark)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in lab.stop() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidResignActiveNotification)) { _ in lab.stop() }
    }
    func tile(_ id: Int) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18).fill(lab.live == id ? Color.teal : Color.white.opacity(0.09))
            if lab.target == id { Circle().fill(.yellow).frame(width: 24,height: 24) }
            else if lab.selected == id { Image(systemName: "checkmark.circle.fill").font(.largeTitle) }
            else if lab.target == nil { Text(String(id+1)).font(.title).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
