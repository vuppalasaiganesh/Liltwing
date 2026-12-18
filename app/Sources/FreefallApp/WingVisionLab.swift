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
    private var samples: [WingEyes] = []
    private var training: [WingEyes] = []
    private var reference: WingEyes?
    @Published var poseHint = ""
    private var retried = Set<Int>()
    private var focus = WingFixation()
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

    private let commands = WingCommands()
    private var trialPinch = WingPinch()
    private(set) var trial = false
    var eyesOnlyTrial: Bool { trial && CommandLine.arguments.contains("--eyes-only") }
    var targetTrial: Bool { trial && CommandLine.arguments.contains("--targets") }
    private var iconDwell = WingDwell()
    private let iconIDs = (0..<9).map { _ in UUID() }
    private var acquired = false, observed = false
    private var iconFrames = 0, focusedFrames = 0, nearbyFrames = 0
    private var sensorPinch = WingPinch()
    @Published var gazePoint: CGPoint?
    @Published var cue = ""
    private var iconRound = 0, iconHits = 0
    private let iconOrder = [4,2,6,4]
    @Published var iconGoal: Int?
    private var gestures = 0, spoken = 0
    @Published var counts = ""
    @Published var feedback = ""
    private var voiceCheck = false
    private var secondPhrase = false
    private var phraseCount = 0
    private var handTestArmed = false
    private var preflight = false
    private var firstFrame = true
    private var handFrames = 0, spreadFrames = 0, closedFrames = 0
    private func report() {
        if targetTrial {
            counts = "Voice check \(spoken) • Pinch check \(gestures)"
        } else {
            counts = eyesOnlyTrial ? "Camera only • Keep your head still" : "Pinches \(gestures) • Voice clicks \(spoken)"
        }
        print(counts)
        fflush(stdout)
    }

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
        if t - start > (preflight ? 15 : 8) {
            learning = false; poses = []
            prompt = "Training timed out. Previous settings retained."
            return
        }
        guard t - start > 1.2, let ratio else { return }
        if preflight {
            if ratio > 4 || (poses.count < 10 && ratio < 0.55) { return }
            if poses.count >= 10 && ratio > 0.4 { return }
        }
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

    func open(_ state: AppState?) {
        trial = state == nil
        if trial {
            voice = !eyesOnlyTrial
            prompt = "Press Start again after each permission. Follow the yellow dots."
            counts = "Follow the instructions in the center. Lower your hand for the dots."
        }
        if targetTrial {
            prompt = "Start camera test • Check voice and pinch, then follow dots"
            counts = "Local speech and camera • No desktop input"
        }
        if eyesOnlyTrial {
            prompt = "Choose Eyes only, then follow each yellow dot with your eyes."
            counts = "Camera only • Keep your head still • No desktop clicks"
        }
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
    func windowWillClose(_ notification: Notification) { stop(); window = nil; if trial { NSApp.terminate(nil) } }
    func windowDidResignKey(_ notification: Notification) { if active && pointer == nil { stop() } }
    func stop(_ reason: String = "Camera off") {
        commands.stop()
        focus = WingFixation(); gazePoint = nil; cue = ""; sensorPinch = WingPinch()
        iconGoal = nil; iconRound = 0; iconHits = 0; iconDwell = WingDwell()
        preflight = false
        voiceCheck = false
        feedback = ""
        if trial && active {
            print("Frames with hand / spread / closed",handFrames,spreadFrames,closedFrames)
            print("Trial ended",reason,score,counts); fflush(stdout)
        }
        pointer?.stop(); pointer = nil
        // Retain the explicit trial choice for retries. Starting the mic
        // still requires a new Start press and a fresh permission check.
        if !trial { voice = false }
        visual = false
        poses = []; learning = false; pinchModel = nil
        sessionID = UUID()
        camera?.stop()
        camera = nil
        active = false
        training = []; reference = nil; poseHint = ""; retried = []; samples = []; model = nil
        target = nil; live = nil; selected = nil; held = nil
        stable = 0; palm = WingPalm(); pinch = WingPinch()
        prompt = reason
    }
    func begin(eyesOnly: Bool = false) {
        guard !active, window?.isKeyWindow == true else { return }
        guard Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil else {
            prompt = "Camera test requires the bundled client."; return
        }
        if trial && (eyesOnly || eyesOnlyTrial) { voice = false }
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
        if trial {
            gestures = 0; spoken = 0; trialPinch = WingPinch()
            handFrames = 0; spreadFrames = 0; closedFrames = 0
            learning = !eyesOnly && !eyesOnlyTrial && !targetTrial
            voiceCheck = voice
            secondPhrase = false; phraseCount = 0; handTestArmed = false
            print("Camera model",WingLandmarks.bundled ? "MobileGaze S0 + MediaPipe" : "Vision","voice enabled",voice)
            if voice {
                commands.onEvent = { event in print("Speech",event.rawValue); fflush(stdout) }
                do {
                    try commands.start(device:nil,ticket:{ [weak self] in
                        guard let self, self.iconGoal != nil else { return nil }
                        return self.iconDwell.speechTicket(now:self.now)
                    },click:{ [weak self] token in
                        guard let self, self.active else { return }
                        if self.iconGoal != nil { self.recordIcon(token,via:.voice); return }
                        guard self.voiceCheck else { return }
                        self.spoken += 1; self.report()
                    },end:{ [weak self] in self?.close() })
                } catch {
                    commands.stop()
                    prompt = "Local speech unavailable. Turn off voice and retry."
                    return
                }
            }
            report()
        }
        active = true
        tested = 0; hits = 0; rejected = 0; score = ""
        firstFrame = true
        preflight = trial && !eyesOnly && !eyesOnlyTrial
        target = preflight ? nil : 4
        prompt = preflight ? "Starting camera…" : "Look straight at the center dot and hold your head still"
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
        if visual && !trial { Task(priority:.utility) { await WingVisualTarget.prepareOCR() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 180) { [weak self] in
            if self?.sessionID == id { self?.close() }
        }
    }
    // This trial can score a local selection only. The expected icon
    // is never used to rank frames, issue a ticket or resolve an input.
    private func beginIcon() {
        acquired = false; observed = false
        iconFrames = 0; focusedFrames = 0; nearbyFrames = 0
        focus = WingFixation(); sensorPinch = WingPinch(); gazePoint = nil; cue = "Look here"
        iconGoal = iconOrder[iconRound]; live = nil; samples = []
        start = now; iconDwell = WingDwell(); pinch = WingPinch()
        prompt = "Round \(iconRound+1)/4 • Look at yellow and follow its cue"
        print("Icon round",iconRound+1); fflush(stdout)
    }
    private func recordIcon(_ token: UUID?,via: WingIntent.Input) {
        guard let iconGoal, iconRound.isMultiple(of:2) == (via == .voice) else { return }
        observed = true
        guard let live, iconDwell.consume(token,now:now) else {
            print("Icon input rejected",token == nil ? "no highlight at onset" : "highlight changed or expired")
            fflush(stdout)
            return
        }
        if live == iconGoal { iconHits += 1 }
        finishIcon(live == iconGoal ? "correct" : "wrong")
    }
    private func finishIcon(_ result:String) {
        print("Frames total / stable / near",iconFrames,focusedFrames,nearbyFrames)
        print("Icon",iconRound.isMultiple(of:2) ? "voice" : "pinch",result,"highlighted",acquired,"input",observed); fflush(stdout)
        iconRound += 1
        if iconRound < iconOrder.count { beginIcon(); return }
        score += " • Icons \(iconHits)/4"
        stop("Icon trial complete • Camera off")
    }
    private func tick(_ eyes: WingEyes?, _ ratio: Double?, _ extensions: [Double], _ captured: Double) {
        let t = now
        if t - last > 0.6 { trialPinch = WingPinch(); handTestArmed = false; samples = []; stable = 0; palm = WingPalm(); pinch = WingPinch(); live = nil }
        last = t
        if firstFrame && t - captured < 0.45 { firstFrame = false; start = t }
        if trial {
            if t - captured > 0.45 {
                trialPinch = WingPinch(); handTestArmed = false
                if iconGoal != nil { focus = WingFixation(); gazePoint = nil; cue = ""; sensorPinch = WingPinch(); iconDwell.observe(nil,now:t); live = nil; pinch = WingPinch(); samples = [] }
                return
            }
            let hand = ratio.map { $0 > 0.65 ? "Spread" : ($0 < 0.30 ? "Closed" : "Move fingers farther apart or together") } ?? "Show one hand closer to camera"
            feedback = (eyes == nil ? "Eyes missing" : "Eyes visible") + (preflight && !voiceCheck ? " • " + hand : "")
            if let ratio {
                handFrames += 1
                if ratio > 0.65 { spreadFrames += 1 }
                if ratio < 0.30 { closedFrames += 1 }
            }
            if voiceCheck {
                let elapsed = t-start
                let phrase = secondPhrase ? "select that" : "click that"
                if spoken > phraseCount || elapsed >= 9 {
                    if secondPhrase || targetTrial { voiceCheck = false }
                    else { secondPhrase = true; phraseCount = spoken }
                    start = t
                } else if elapsed < 5 {
                    prompt = "Say “\(phrase)” once"
                } else {
                    prompt = "No match yet. Repeat “\(phrase)” clearly"
                }
                return
            }
            if preflight && learning {
                if ratio == nil {
                    prompt = "Show your whole hand beside your face, palm facing the camera"
                } else if poses.count < 10 {
                    prompt = "Hold thumb and index finger wide apart • \(poses.count)/10"
                } else {
                    prompt = "Touch thumb to index finger and hold • \(poses.count-10)/10"
                }
                trainFrame(ratio,at:t)
                if !learning {
                    print("Pinch trained",pinchModel != nil)
                    fflush(stdout)
                    start = t
                }
                return
            }
            if preflight {
                if ratio == nil { handTestArmed = false }
                if let ratio, pinchModel?.predict(ratio) == .spread || (pinchModel == nil && ratio > 0.65) {
                    handTestArmed = true
                }
                if trialPinch.update(ratio,model:pinchModel) {
                    gestures += 1; handTestArmed = false; report()
                }
                if targetTrial && (gestures > 0 || t-start >= 12) {
                    print("Input check • voice",spoken,"pinch",gestures); fflush(stdout)
                    preflight = false; start = t; target = 4
                    prompt = "Lower hand and look straight at the center dot"
                    return
                }
                let left = max(0,12-Int(t-start))
                let action = handTestArmed ? "Pinch and hold" : "Spread thumb and index finger"
                if targetTrial {
                    prompt = ratio == nil ? "Show one hand beside your face • \(left)s" : "\(action) • \(left)s"
                    return
                }
                prompt = gestures >= 2 ? "Lower hand. Follow dots in \(left)s." : "\(action) • \(gestures)/2 • \(left)s"
                if left > 0 { return }
                preflight = false; start = t; target = 4
                prompt = "Lower hand and look straight at the center dot"
                return
            }
        }
        if let target {
            guard captured - start >= 0.85, t - captured < 0.45 else { return }
            // Establish a neutral pose before showing corner targets. This
            // filter sees only head position, never the expected gaze region.
            let hint: String
            if let eyes {
                hint = reference.map { eyes.poseHint(relativeTo:$0) } ?? ""
                if hint.isEmpty { samples.append(eyes) }
            } else { hint = "Face the camera" }
            if hint != poseHint { poseHint = hint }

            if samples.count < 9 && t - start < 8 { return }
            let sample = samples.count >= 6 ? WingEyes.median(samples) : nil
            samples = []; start = t
            poseHint = ""
            if let model {
                let guess = sample.flatMap(model.region)
                if trial {
                    let reason = sample == nil ? "no stable sample" :
                        (sample.flatMap(model.position) == nil ? "outside range" :
                            (guess == nil ? "boundary" : (guess == target ? "correct" : "wrong")))
                    print("Validation",tested+1,reason)
                    fflush(stdout)
                }
                if guess == nil { rejected += 1 }
                if guess == target { hits += 1 }
                tested += 1
                if tested < 9 {
                    self.target = order[tested]
                    prompt = "Checking \(tested + 1)/9 • Follow the dot"
                } else {
                    self.target = nil
                    score = "Fresh samples • \(hits)/9 regions correct • \(rejected) uncertain"
                    if trial { print(score); fflush(stdout) }
                    // Score inert icons even on a poor fit so misses can be
                    // measured. This path has no desktop arming or click sink.
                    if targetTrial {
                        if hits < 7 { score += " • Below threshold" }
                        beginIcon(); return
                    }
                    if hits < 7 { stop("Low accuracy. Adjust lighting and try again."); return }
                    if trial { stop("Calibration passed • Camera off. Close to finish."); return }
                    prompt = "Preview only. Arming enables real presses. Hold a palm to stop."
                }
            } else {
                guard let sample else {
                    if reference != nil, retried.count < 5, retried.insert(target).inserted {
                        prompt = "Rechecking dot • Face forward and hold still"
                        if trial { print("Training retries",retried.count); fflush(stdout) }
                        return
                    }
                    stop("No stable eye sample. Face forward and retry."); return
                }
                if reference == nil {
                    reference = sample
                    self.target = 0
                    prompt = "Calibrating 1/9 • Follow the dot"
                    return
                }
                if training.count == 9 {
                    training[target] = sample
                } else {
                    training.append(sample)
                }
                if trial { print("Calibration dot",training.count); fflush(stdout) }
                if training.count < 9 {
                    self.target = training.count
                    prompt = "Calibrating \(training.count + 1)/9 • Follow the dot"
                } else {
                    if trial, let center = WingEyes.median(training) {
                        let axes = WingGaze.axisScores(training)
                        print("Training column / row scores",axes.columns,axes.rows)
                        print("Stable head samples",training.filter { $0.near(center) }.count)
                        fflush(stdout)
                    }
                    model = WingGaze(training)
                    if model == nil {
                        guard let next = WingGaze.retryTarget(training,attempted:retried) else {
                            stop("Unstable calibration. Could not distinguish the targets."); return
                        }
                        retried.insert(next)
                        self.target = next
                        prompt = "Rechecking dot • Face forward and move only your eyes"
                        if trial { print("Training retries",retried.count); fflush(stdout) }
                        return
                    }
                    self.target = order[0]
                    prompt = "Checking 1/9 • Follow the dot"
                }
            }
            return
        }
        if iconGoal != nil {
            iconFrames += 1
            if !iconRound.isMultiple(of:2), sensorPinch.update(ratio) { observed = true }
            if t-start >= 15 { finishIcon("timeout"); return }
            gazePoint = nil; cue = "Look here"
            guard let eyes, let model, let window else {
                cue = "Face the camera"
                focus = WingFixation(); iconDwell.observe(nil,now:t); live = nil; pinch = WingPinch(); samples = []; return
            }
            if let reference {
                let hint = eyes.poseHint(relativeTo:reference)
                if !hint.isEmpty { cue = hint }
            }
            var choice: Int?
            if let pos = focus.update(eyes,model:model,at:captured) {
                let size = window.contentLayoutRect.size
                let grid = CGRect(origin:.zero,size:size)
                let dx = (size.width-36)/3, dy = (size.height-103)/3
                let frames = (0..<9).map { i -> CGRect in
                    let x = 18 + (Double(i%3)+0.5)*dx
                    let y = 85 + (Double(i/3)+0.5)*dy
                    return CGRect(x:x-12,y:y-12,width:24,height:24)
                }
                let point = CGPoint(x:18+(pos.x+0.5)*dx,y:85+(pos.y+0.5)*dy)
                gazePoint = point
                focusedFrames += 1
                choice = WingSelection.smallTarget(frames,to:point,grid:grid)
                if choice != nil { nearbyFrames += 1 }
            }
            iconDwell.observe(choice.map { iconIDs[$0] },now:t)
            live = iconDwell.ticket == nil ? nil : choice
            if iconDwell.ticket != nil { acquired = true }
            if choice == iconGoal {
                cue = "Hold gaze"
                if live != nil {
                    if iconRound.isMultiple(of:2) {
                        if iconDwell.speechTicket(now:t) != nil { cue = "Say “click that”" }
                    } else {
                        cue = ratio == nil ? "Show hand" : (pinch.isArmed ? "Pinch and hold" : "Spread fingers")
                    }
                }
            }
            if let ticket = iconDwell.ticket {
                if pinch.update(ratio) { recordIcon(ticket,via:.pinch) }
            } else { pinch.prepare(choice == nil ? nil : ratio) }
            return
        }
        if learning { trainFrame(ratio, at: t); return }
        if let pointer {
            guard let window, let screen = NSScreen.screens.first else { close(); return }
            if palm.update(spread: ratio, extensions: extensions) { close(); return }
            guard let eyes, t - captured < 0.45 else {
                focus = WingFixation(); samples = []; pointer.update(nil, ratio: nil, captured: captured); return
            }
            guard let model, let pos = focus.update(eyes,model:model,at:captured) else {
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
                    if lab.trial {
                        Text((lab.active && lab.voice ? "Mic on • " : "Mic off • ") + lab.counts +
                             (lab.feedback.isEmpty ? "" : " • " + lab.feedback))
                    }
                    Text(lab.score.isEmpty ? (lab.trial ? "Local preview only • Close when finished" : "Local preview • No clicks until armed") : lab.score)
                }
                Spacer()
                if !lab.active && !lab.eyesOnlyTrial && !lab.targetTrial {
                    VStack(alignment: .leading) {
                        Toggle("Local voice for clicks", isOn: $lab.voice)
                        if !lab.trial {
                            Toggle("Visual clicks • read screen near gaze", isOn: $lab.visual)
                                .help("Local OCR and shape detection. Repeat to click the highlighted coordinates.")
                        }
                    }.fixedSize()
                }
                if lab.calibrated && !lab.learning && !lab.trial {
                    Button("Train pinch") { lab.trainPinch() }
                    if !lab.trial { Button("Arm desktop clicks") { lab.arm() } }
                }
                if lab.active { Button("Stop camera") { lab.stop() } }
                else {
                    if lab.trial && !lab.targetTrial { Button("Eyes only") { lab.begin(eyesOnly: true) } }
                    if !lab.eyesOnlyTrial { Button("Start camera test") { lab.begin() } }
                }
                Button("Close") { lab.close() }.keyboardShortcut(.cancelAction)
            }.frame(height: 55)
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 12) {
                    ForEach(0..<3, id: \.self) { column in
                        tile(row * 3 + column)
                    }
                }
            }
        }.padding(24).overlay(alignment:.topLeading) {
            if let point = lab.gazePoint {
                Circle().stroke(.cyan,lineWidth:2).frame(width:18,height:18)
                    .position(point).allowsHitTesting(false)
            }
        }.background(Color.black).foregroundStyle(.white).preferredColorScheme(.dark)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in lab.stop() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidResignActiveNotification)) { _ in lab.stop() }
    }
    func tile(_ id: Int) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18).fill(lab.live == id ? Color.teal : Color.white.opacity(0.09))
            if let goal = lab.iconGoal {
                Image(systemName:id.isMultiple(of:2) ? "magnifyingglass" : "arrow.right")
                    .frame(width:24,height:24).background(id == goal ? Color.yellow : Color.gray)
                    .foregroundStyle(.black)
                    .overlay {
                        if id == goal { Text(lab.cue).font(.headline).fixedSize().offset(y:32) }
                    }
            } else if lab.trial && lab.active && lab.target == nil && !lab.calibrated && id == 4 {
                Text(lab.prompt).multilineTextAlignment(.center).font(.title2).padding(12)
            } else if lab.target == id {
                Circle().fill(.yellow).frame(width:24,height:24)
                    .overlay {
                        if !lab.poseHint.isEmpty {
                            Text(lab.poseHint).font(.headline).fixedSize().offset(y:34)
                        }
                    }
            }
            else if lab.selected == id { Image(systemName: "checkmark.circle.fill").font(.largeTitle) }
            else if lab.target == nil { Text(String(id+1)).font(.title).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
