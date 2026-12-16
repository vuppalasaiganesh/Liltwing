import AppKit
import WebKit
import FreefallCore
import FreefallClient

// Test only the private window. No global events, browser profile or network.
@main @MainActor final class Trial: NSObject, NSApplicationDelegate, WKNavigationDelegate {
    let window = NSWindow(contentRect:NSRect(x:0,y:0,width:960,height:640),
                          styleMask:[.titled,.closable],backing:.buffered,defer:false)
    let web: WKWebView = {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        return WKWebView(frame:NSRect(x:0,y:0,width:960,height:640),configuration:config)
    }()
    var nativeHits = [String]()
    var checks = 0, failed = 0
    static func main() {
        setbuf(stdout,nil)
        let app = NSApplication.shared
        let trial = Trial()
        app.delegate = trial
        app.setActivationPolicy(.regular)
        withExtendedLifetime(trial) { app.run() }
    }

    func check(_ success: Bool, _ name: String) {
        print(success ? "PASS" : "FAIL", name)
        checks += 1
        if !success { failed += 1 }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "Liltwing • Local control tests"
        window.isReleasedWhenClosed = false
        window.center()
        DispatchQueue.global().asyncAfter(deadline:.now()+300) { exit(2) }
        Task {
            do {
                try await run()
                print("Control checks: \(checks-failed)/\(checks)")
                exit(failed == 0 ? 0 : 1)
            } catch { print("Trial error",error); exit(2) }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    @objc func clicked(_ button: NSButton) { nativeHits.append(button.title) }

    func run() async throws {
        print("AppKit ready")
        // Vision can take tens of seconds on first launch. Keep the test
        // window offscreen until ready, then verify focus before each event.
        await WingVisualTarget.prepareOCR()
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
        try await Task.sleep(for:.milliseconds(250))
        let view = window.contentView!
        for (i,name) in ["Search","Next page","Delete item","Send","Disabled"].enumerated() {
            let button = NSButton(title:name,target:self,action:#selector(clicked))
            button.isEnabled = i != 4
            button.frame = NSRect(x:340,y:490-85*i,width:280,height:60)
            view.addSubview(button)
            let p = CGPoint(x:button.frame.midX,y:button.frame.midY)
            guard let hit = view.hitTest(p) as? NSButton else { check(false,name); continue }
            let candidate = WingHit.match([WingHit("AXButton",names:[hit.title],enabled:hit.isEnabled,
                                                    pressable:true),WingHit("AXWindow")],app:"dev.liltwing.trial")
            let before = nativeHits
            if candidate?.repeatRequired == false { _ = hit.accessibilityPerformPress() }
            try await Task.sleep(for:.milliseconds(200))
            check(nativeHits == (i < 2 ? before+[name] : before) && (candidate != nil) == (i < 2),"AppKit "+name)
        }
        view.subviews.forEach { $0.removeFromSuperview() }
        view.addSubview(web)
        web.navigationDelegate = self
        for file in ["index","canvas"] {
            let url = URL(fileURLWithPath:"tests/fixtures/liltwing/"+file+".html")
            let html = try String(contentsOf:url,encoding:.utf8)
            loaded = false
            print("WebKit loading",file)
            web.loadHTMLString(html,baseURL:nil)
            for _ in 0..<100 where !loaded { try await Task.sleep(for:.milliseconds(50)) }
            guard loaded else { throw CocoaError(.fileReadUnknown) }
            try await Task.sleep(for:.milliseconds(350))
            if file == "index" {
                for (i,name) in ["Search","Read guide","Next page"].enumerated() {
                    let point = try await coordinates("document.querySelector('main').children[\(i)]",0.5,0.5)
                    try await press(point,expected:name,count:i+1)
                }
            } else {
                for (i,name) in ["Search","Rectangle","Delete"].enumerated() {
                    // Read the fixture's actual canvas backing store. WebKit
                    // layer snapshots can be blank during a navigation or repaint.
                    let js = "document.querySelector('canvas').toDataURL('image/png').split(',')[1]"
                    let area = CGRect(x:10+300*i,y:25,width:280,height:180)
                    guard let png = try await web.evaluateJavaScript(js) as? String,
                          let bytes = Data(base64Encoded:png),
                          let bitmap = NSBitmapImageRep(data:bytes)?.cgImage,
                          bitmap.width == 900, bitmap.height == 480,
                          let detail = bitmap.cropping(to:area),
                          let ctx = CGContext(data:nil,width:560,height:360,bitsPerComponent:8,bytesPerRow:2240,
                            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
                    else { throw CocoaError(.fileReadUnknown) }
                    ctx.draw(detail,in:CGRect(x:0,y:0,width:560,height:360))
                    guard let cg = ctx.makeImage() else { throw CocoaError(.fileReadUnknown) }
                    let crop = area
                    let gaze = CGPoint(x:area.midX,y:area.midY)
                    let start = ProcessInfo.processInfo.systemUptime
                    let visual = await Task.detached { WingVisual.detect(cg,in:crop,gaze:gaze) }.value
                    print("Vision ms",Int((ProcessInfo.processInfo.systemUptime-start)*1000))
                    if name == "Delete" { check(visual == nil,"Canvas blocked Delete"); continue }
                    let label = i == 0 ? "Search" : "Unlabelled shape"
                    guard let visual, visual.label == label else {
                        check(false,"Canvas "+name+" detection: "+(visual?.label ?? "none")); continue
                    }
                    let local = try await coordinates("document.querySelector('canvas')",visual.point.x/900,visual.point.y/480)
                    try await press(local,expected:name,count:i+1)
                }
            }
        }
    }

    var loaded = false
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded = true }

    func coordinates(_ element: String, _ x: Double, _ y: Double) async throws -> CGPoint {
        let js = "(()=>{const r=\(element).getBoundingClientRect();return [r.x+r.width*\(x),r.y+r.height*\(y)]})()"
        guard let xy = try await web.evaluateJavaScript(js) as? [Double], xy.count == 2 else { throw CocoaError(.fileReadUnknown) }
        return CGPoint(x:xy[0],y:xy[1])
    }

    func press(_ point: CGPoint, expected: String, count: Int) async throws {
        guard web.bounds.contains(point), web.window === window, window.isVisible, window.isKeyWindow else { throw CocoaError(.userCancelled) }
        let local = CGPoint(x:point.x,y:web.isFlipped ? point.y : web.bounds.height-point.y)
        let location = web.convert(local,to:nil)
        for kind in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with:kind,location:location,modifierFlags:[],
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                context:nil,eventNumber:0,clickCount:1,pressure:1) else { throw CocoaError(.fileReadUnknown) }
            window.sendEvent(event)
        }
        try await Task.sleep(for:.milliseconds(350))
        let output = try await web.evaluateJavaScript("document.querySelector('output').textContent") as? String ?? ""
        check(output.hasPrefix("\(count) ") && output.hasSuffix(expected),"WebKit "+expected+" received "+output)
    }
}
