import AppKit
import AVFoundation
import Speech
import FreefallCore
import FreefallClient

/// Main-thread, time-limited camera session. No transcript is sent to a planner.
final class WingPointer {
    private let mic = WingCommands()
    private var dwell = WingDwell()
    private var intent = WingIntent()
    private var pinch = WingPinch()
    private var pinchModel: WingPinchModel?
    private var candidate: WingControl?
    private var visualEnabled = false
    private var pixel: WingVisualTarget?
    private var scan: Task<Void,Never>?
    private var verifying = false
    private var lastVisual = 0.0
    private var foundAt = 0.0
    private var point = CGPoint.zero
    private let screen: NSScreen
    private let grid: CGRect
    private let outline = NSPanel(contentRect: .zero, styleMask: [.borderless,.nonactivatingPanel],
                                  backing: .buffered, defer: false)
    private let bar = NSPanel(contentRect: .zero, styleMask: [.borderless,.nonactivatingPanel],
                              backing: .buffered, defer: false)
    private let hitMark = NSView(frame:CGRect(x:0,y:0,width:7,height:7))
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

    func start(voice: Bool, visual: Bool, device: UInt32?, model: WingPinchModel?) throws {
        visualEnabled = visual
        pinchModel = model
        if voice {
            try mic.start(device:device,ticket:{ [weak self] in
                guard let self else { return nil }
                return self.dwell.speechTicket(now:self.now)
            },click:{ [weak self] in self?.select($0,via:.voice) },end:end)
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
        hitMark.wantsLayer = true
        hitMark.layer?.backgroundColor = NSColor.systemOrange.cgColor
        hitMark.layer?.cornerRadius = 3.5
        hitMark.layer?.borderColor = NSColor.white.cgColor
        hitMark.layer?.borderWidth = 1
        outline.contentView?.addSubview(hitMark)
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
        scan?.cancel(); scan = nil; pixel = nil
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        activation = nil
        watchdog?.invalidate(); watchdog = nil
        mic.stop()
        outline.orderOut(nil); bar.orderOut(nil)
    }
    private func clear() {
        scan?.cancel(); scan = nil; pixel = nil; verifying = false
        candidate = nil; intent = WingIntent(); pinch = WingPinch(); dwell.observe(nil,now: now)
        outline.orderOut(nil)
        status.stringValue = mic.running ? "Camera + mic • Waiting for one clear target" : "Camera • Waiting for one clear target"
    }

    private func lookForPixels(at gaze: CGPoint) {
        guard visualEnabled, scan == nil, now - lastVisual >= 0.70 else { return }
        lastVisual = now
        let grid = grid
        scan = Task { @MainActor [weak self] in
            guard !Task.isCancelled else { return }
            let hit = await WingVisualTarget.find(gaze:gaze,grid:grid)
            guard let self, !Task.isCancelled else { return }
            self.scan = nil
            guard self.valid, self.now - self.lastFrame < 0.45, self.now - self.lastVisual < 2,
                  let hit, hit.visual.frame.contains(self.point) else { return }
            self.pixel = hit
            self.foundAt = self.now
        }
    }

    private func followPixels(_ hit: WingVisualTarget, gaze: CGPoint) {
        guard scan == nil, now - lastVisual >= (hit.visual.learned ? 0.11 : 0.24) else { return }
        lastVisual = now
        let grid = grid
        let overlay = outline.isVisible ? CGWindowID(outline.windowNumber) : nil
        scan = Task { @MainActor [weak self] in
            guard !Task.isCancelled else { return }
            let moved = await hit.tracked(gaze:gaze,grid:grid,ignoring:overlay)
            guard let self, !Task.isCancelled else { return }
            self.scan = nil
            guard let moved, self.valid, self.pixel?.id == hit.id,
                  self.now - self.lastFrame < 0.45,
                  moved.visual.frame.insetBy(dx:-3,dy:-3).contains(self.point) else {
                self.clear()
                return
            }
            self.pixel = moved
            if !moved.visual.ready {
                self.dwell.observe(nil,now:self.now)
                self.intent = WingIntent()
                self.pinch = WingPinch()
                self.outline.orderOut(nil)
                self.status.stringValue = "Tracking • Waiting for a clear icon"
            } else if moved.visual.learned {
                self.refreshOutline()
            }
            self.foundAt = self.now
        }
    }

    private func pressPixels(_ hit: WingVisualTarget) {
        scan?.cancel()
        verifying = true
        status.stringValue = "Rechecking visual target…"
        scan = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            let posted = await hit.press(gaze:self.point,grid:self.grid) { frame in
                !Task.isCancelled && self.valid && self.pixel?.id == hit.id &&
                self.now - self.lastFrame < 0.45 && frame.contains(self.point)
            }
            guard !Task.isCancelled else { return }
            self.scan = nil
            self.clear()
            self.status.stringValue = posted ? "Visual click requested" : "Visual target changed • No click"
        }
    }

    func update(_ gaze: CGPoint?, ratio: Double?, captured: Double) {
        guard valid else { end(); return }
        if captured - lastFrame > 0.5 { clear() }
        lastFrame = captured
        guard let gaze, now - captured < 0.45 else { clear(); return }
        point = gaze
        let slack: CGFloat = pixel?.visual.learned == true && !verifying ? 48 : 3
        if let pixel, !pixel.visual.frame.insetBy(dx:-slack,dy:-slack).contains(gaze) || now - foundAt >= 0.85 {
            clear(); return
        }
        if verifying { return }
        if now - lastScan >= (pixel?.visual.learned == true ? 0.11 : 0.20) {
            lastScan = now
            if let next = WingControl.resolve(gaze: gaze,grid: grid) {
                if let previous = candidate, let moved = next.continuing(previous) {
                    candidate = moved
                } else { clear(); candidate = next }
            } else {
                if candidate != nil { clear() }
                guard let pixel else { lookForPixels(at:gaze); return }
                followPixels(pixel,gaze:gaze)
                guard pixel.visual.ready else { return }
            }
            if pixel?.visual.learned != true { refreshOutline() }
        }
        guard let ticket = dwell.ticket else {
            if candidate != nil || pixel?.visual.ready == true { pinch.prepare(ratio,model:pinchModel) }
            return
        }
        if pinch.update(ratio, model: pinchModel) { select(ticket, via: .pinch) }
    }

    private func refreshOutline() {
        guard let r = candidate?.frame ?? pixel?.visual.frame,
              let name = candidate?.name ?? pixel?.visual.label else { clear(); return }
        dwell.observe(candidate?.id ?? pixel?.id,now: now)
        if dwell.ticket == nil { outline.orderOut(nil); pinch = WingPinch() }
        else {
            outline.contentView?.layer?.borderColor = (pixel == nil ? NSColor.systemTeal : NSColor.systemOrange).cgColor
            let frame = CGRect(x:r.minX,y:grid.height-r.maxY,width:r.width,height:r.height).insetBy(dx:-4,dy:-4)
            guard !bar.frame.intersects(frame) else { clear(); return }
            outline.setFrame(frame, display: true)
            hitMark.isHidden = pixel == nil
            if let hit = pixel?.visual.point {
                hitMark.setFrameOrigin(CGPoint(x:hit.x-frame.minX-3.5,y:grid.height-hit.y-frame.minY-3.5))
            }
            outline.orderFrontRegardless()
            let waiting = dwell.ticket.map { intent.waiting($0,now: now) } ?? false
            let voiceReady = mic.running && dwell.speechTicket(now:now) != nil
            let instruction = waiting ? "Repeat to confirm" : (voiceReady ? "Click that or pinch" : (pinch.isArmed ? "Pinch" : "Spread fingers"))
            status.stringValue = (mic.running ? "Cam + mic • " : "Cam • ") + instruction + " • " + (pixel == nil ? "" : "Visual • ") + name
        }
    }

    private func select(_ token: UUID?, via: WingIntent.Input) {
        if let pixel, !pixel.visual.ready || !pixel.visual.frame.contains(point) { return }
        guard valid, outline.isVisible, bar.isVisible, now - lastFrame < 0.5, let name = candidate?.name ?? pixel?.visual.label,
              let token, token == dwell.ticket else { return }
        guard intent.confirm(token,via: via,repeatRequired: candidate?.repeatRequired ?? true,now: now) else {
            status.stringValue = "Repeat same input in 5s • " + name
            pinch = WingPinch()
            return
        }
        guard dwell.consume(token,now: now) else { return }
        outline.orderOut(nil)
        if let pixel { pressPixels(pixel); return }
        guard let target = candidate else { clear(); return }
        let pressed = target.press(gaze: point,grid: grid) { self.valid && self.now - self.lastFrame < 0.5 }
        clear()
        status.stringValue = pressed ? "Press requested • " + target.name : "Target changed • No retry"
    }
}

/// The trial and desktop paths must use the same local speech pipeline.
final class WingCommands {
    private let mic = MicStreamer()
    private var clips = WingCommandBuffer()
    private var recognition: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var generation = UUID()
    private var requestID: UUID?
    private var ticket: (() -> UUID?)?
    private var click: ((UUID?) -> Void)?
    private var end: (() -> Void)?
    enum Event: String { case submitted, failed, unrecognized, timedOut }
    var onEvent: ((Event) -> Void)?
    var running: Bool { mic.running }

    func start(device: UInt32?, ticket: @escaping () -> UUID?, click: @escaping (UUID?) -> Void,
               end: @escaping () -> Void) throws {
        self.ticket = ticket
        self.click = click
        self.end = end
        guard let local = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              local.supportsOnDeviceRecognition, local.isAvailable else { throw CocoaError(.featureUnsupported) }
        recognizer = local
        mic.deviceID = device
        let generation = UUID()
        self.generation = generation
        mic.onChunk = { [weak self] data in
            let captured = ProcessInfo.processInfo.systemUptime
            DispatchQueue.main.async {
                guard let self, self.generation == generation, self.mic.running else { return }
                if ProcessInfo.processInfo.systemUptime-captured > 0.25 {
                    self.clips = WingCommandBuffer()
                    return
                }
                let ticket = self.ticket
                self.clips.append(data,now:captured,ticket:{ ticket?() })
                self.drain()
            }
        }
        try mic.start()
    }
    func stop() {
        mic.onChunk = nil
        mic.stop()
        recognizer = nil
        requestID = nil
        recognition?.cancel()
        recognition = nil
        clips = WingCommandBuffer()
        onEvent = nil
        generation = UUID()
        ticket = nil
        click = nil
        end = nil
    }

    private func drain() {
        guard mic.running, requestID == nil, let recognizer, recognizer.isAvailable,
              let clip = clips.next(now:ProcessInfo.processInfo.systemUptime) else { return }
        let pcm = clip.pcm
        guard let buffer = AVAudioPCMBuffer(pcmFormat: PCMConverter.outputFormat,
                frameCapacity: AVAudioFrameCount(pcm.count / 2)), let dst = buffer.int16ChannelData?[0] else { return }
        buffer.frameLength = buffer.frameCapacity
        pcm.copyBytes(to: UnsafeMutableRawBufferPointer(start: dst, count: pcm.count))
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = false
        req.contextualStrings = ["click that","click it","select that","stop","stop tracking"]
        req.taskHint = .unspecified
        let token = clip.token, finished = clip.finished, id = UUID()
        requestID = id
        onEvent?(.submitted)
        recognition = recognizer.recognitionTask(with: req) { [weak self] result,error in
            guard result?.isFinal == true || error != nil else { return }
            DispatchQueue.main.async {
                guard let self, self.requestID == id else { return }
                self.requestID = nil; self.recognition = nil
                defer { self.drain() }
                guard error == nil, let text = result?.bestTranscription.formattedString else { self.onEvent?(.failed); return }
                if WingSelection.voice(text), ProcessInfo.processInfo.systemUptime-finished < 4 { self.click?(token) }
                else if ["stop","stop tracking","go to sleep","liltwing stop"].contains(LiltwingTurns.words(text)) {
                    self.end?()
                } else { self.onEvent?(.unrecognized) }
            }
        }
        req.append(buffer); req.endAudio()
        DispatchQueue.main.asyncAfter(deadline:.now()+4) { [weak self] in
            guard let self, self.requestID == id else { return }
            self.requestID = nil; self.recognition?.cancel(); self.recognition = nil
            self.onEvent?(.timedOut)
            self.drain()
        }
    }
}
