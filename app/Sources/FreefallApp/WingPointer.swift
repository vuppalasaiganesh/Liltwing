import AppKit
import AVFoundation
import Speech
import FreefallCore
import FreefallClient

/// Main-thread, time-limited camera session. No transcript is sent to a planner.
final class WingPointer {
    private let mic = MicStreamer()
    private var clips = LiltwingClips()
    private var recognition: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var utterance: UUID?
    private var requestID: UUID?
    private var dwell = WingDwell()
    private var intent = WingIntent()
    private var pinch = WingPinch()
    private var pinchModel: WingPinchModel?
    private var candidate: WingControl?
    private var point = CGPoint.zero
    private let screen: NSScreen
    private let grid: CGRect
    private let outline = NSPanel(contentRect: .zero, styleMask: [.borderless,.nonactivatingPanel],
                                  backing: .buffered, defer: false)
    private let bar = NSPanel(contentRect: .zero, styleMask: [.borderless,.nonactivatingPanel],
                              backing: .buffered, defer: false)
    private let status = NSTextField(labelWithString: "")
    private let allowed: () -> Bool
    private let end: () -> Void
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var stopped = false
    private var lastFrame = 0.0
    private var lastScan = 0.0
    private var watchdog: Timer?
    private var activation: NSObjectProtocol?

    init(screen: NSScreen, grid: CGRect, allowed: @escaping () -> Bool, end: @escaping () -> Void) {
        self.screen = screen; self.grid = grid; self.allowed = allowed; self.end = end
    }

    func start(voice: Bool, device: UInt32?, model: WingPinchModel?) throws {
        pinchModel = model
        if voice {
            guard let local = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
                  local.supportsOnDeviceRecognition, local.isAvailable else { throw CocoaError(.featureUnsupported) }
            recognizer = local
            mic.deviceID = device
            mic.onChunk = { [weak self] data in DispatchQueue.main.async { self?.audio(data) } }
            try mic.start()
        }
        for panel in [outline,bar] {
            panel.level = .floating
            panel.sharingType = .none
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
        }
        outline.ignoresMouseEvents = true
        outline.isOpaque = false
        outline.backgroundColor = .clear
        outline.hasShadow = false
        outline.contentView?.wantsLayer = true
        outline.contentView?.layer?.borderColor = NSColor.systemTeal.cgColor
        outline.contentView?.layer?.borderWidth = 3
        outline.contentView?.layer?.cornerRadius = 7
        let frame = screen.visibleFrame
        bar.setFrame(CGRect(x: frame.midX-215,y: frame.minY+8,width: 430,height: 40), display: true)
        status.frame = CGRect(x: 12,y: 10,width: 328,height: 20)
        status.lineBreakMode = .byTruncatingTail
        status.stringValue = "Switch to a supported app and look at a button"
        let button = NSButton(title: "Stop", target: self, action: #selector(cancel))
        button.frame = CGRect(x: 345,y: 4,width: 76,height: 32)
        bar.contentView?.addSubview(status); bar.contentView?.addSubview(button)
        bar.orderFrontRegardless()
        lastFrame = now
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.clear() }
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            if !self.valid || !self.bar.isVisible || self.now - self.lastFrame > 2 { self.end() }
            else if self.now - self.lastFrame >= 0.5 { self.clear() }
        }
    }
    @objc private func cancel() { end() }
    private var valid: Bool {
        !stopped && allowed() && NSScreen.screens.count == 1 && NSScreen.screens.first == screen &&
        screen.frame == grid && AXIsProcessTrusted()
    }
    func stop() {
        stopped = true
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        activation = nil
        watchdog?.invalidate(); watchdog = nil
        mic.onChunk = nil; mic.stop()
        requestID = nil; recognition?.cancel(); recognition = nil
        outline.orderOut(nil); bar.orderOut(nil)
    }
    private func clear() {
        candidate = nil; intent = WingIntent(); pinch = WingPinch(); dwell.observe(nil,now: now)
        outline.orderOut(nil)
        status.stringValue = mic.running ? "Camera + mic • Waiting for one clear target" : "Camera • Waiting for one clear target"
    }

    func update(_ gaze: CGPoint?, ratio: Double?, captured: Double) {
        guard valid else { end(); return }
        if captured - lastFrame > 0.5 { clear() }
        lastFrame = captured
        guard let gaze, now - captured < 0.45 else { clear(); return }
        point = gaze
        if now - lastScan >= 0.20 {
            lastScan = now
            guard let next = WingControl.resolve(gaze: gaze,grid: grid) else { clear(); return }
            if candidate?.same(next) != true { clear(); candidate = next }
            dwell.observe(candidate?.id,now: now)
            if dwell.ticket == nil { outline.orderOut(nil); pinch = WingPinch() }
            else {
                let r = next.frame
                let frame = CGRect(x:r.minX,y:grid.height-r.maxY,width:r.width,height:r.height).insetBy(dx:-4,dy:-4)
                guard !bar.frame.intersects(frame) else { clear(); return }
                outline.setFrame(frame, display: true)
                outline.orderFrontRegardless()
                let waiting = dwell.ticket.map { intent.waiting($0,now: now) } ?? false
                let instruction = waiting ? "Repeat to confirm" : (mic.running ? "Click that or pinch" : "Pinch")
                status.stringValue = (mic.running ? "Cam + mic • " : "Cam • ") + instruction + " • " + next.name
            }
        }
        guard let ticket = dwell.ticket else { return }
        if pinch.update(ratio, model: pinchModel) { select(ticket, via: .pinch) }
    }

    private func select(_ token: UUID?, via: WingIntent.Input) {
        guard valid, outline.isVisible, bar.isVisible, now - lastFrame < 0.5, let target = candidate,
              let token, token == dwell.ticket else { return }
        guard intent.confirm(token,via: via,repeatRequired: target.repeatRequired,now: now) else {
            status.stringValue = "Repeat same input in 5s • " + target.name
            pinch = WingPinch()
            return
        }
        guard dwell.consume(token,now: now) else { return }
        outline.orderOut(nil)
        let pressed = target.press(gaze: point,grid: grid) { self.valid && self.now - self.lastFrame < 0.5 }
        clear()
        status.stringValue = pressed ? "Press requested • " + target.name : "Target changed • No retry"
    }

    private func audio(_ data: Data) {
        guard !stopped, requestID == nil, let recognizer else { return }
        let collecting = clips.collecting
        let pcm = clips.push(data)
        if !collecting && clips.collecting { utterance = dwell.speechTicket(now: now) }
        guard let pcm, let buffer = AVAudioPCMBuffer(pcmFormat: PCMConverter.outputFormat,
                frameCapacity: AVAudioFrameCount(pcm.count / 2)), let dst = buffer.int16ChannelData?[0] else { return }
        buffer.frameLength = buffer.frameCapacity
        pcm.copyBytes(to: UnsafeMutableRawBufferPointer(start: dst, count: pcm.count))
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = false
        req.contextualStrings = ["click that","select that","stop"]
        let token = utterance, id = UUID()
        requestID = id
        recognition = recognizer.recognitionTask(with: req) { [weak self] result,error in
            guard result?.isFinal == true || error != nil else { return }
            DispatchQueue.main.async {
                guard let self, self.requestID == id else { return }
                self.requestID = nil; self.recognition = nil
                guard error == nil, let text = result?.bestTranscription.formattedString else { return }
                if WingSelection.voice(text) { self.select(token, via: .voice) }
                else if ["stop","stop tracking","go to sleep","liltwing stop"].contains(LiltwingTurns.words(text)) {
                    self.end()
                }
            }
        }
        req.append(buffer); req.endAudio()
        DispatchQueue.main.asyncAfter(deadline:.now()+4) { [weak self] in
            guard let self, self.requestID == id else { return }
            self.requestID = nil; self.recognition?.cancel(); self.recognition = nil
        }
    }
}
