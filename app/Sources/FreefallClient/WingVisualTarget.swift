import AppKit
import FreefallCore
import ScreenCaptureKit
import CoreText

/// A visual candidate exists only inside one foreground window. ScreenCaptureKit
/// excludes other apps and Liltwing's outline. The window stack is checked separately.
public struct WingVisualTarget {
    public private(set) var id = UUID()
    public let visual: WingVisual
    private let surface: Surface
    private let sampled: Double
    private var trajectory = WingTrajectory()
    private struct Search {
        let visual: WingVisual
        let expected: CGPoint
        let radius: Double
        let verify: Bool
    }
    // Vision performs synchronous work. Never overlap cold starts or run them
    // on the main thread, even when the user looks away and cancels a scan.
    private actor Reader {
        static let shared = Reader()
        private var prepared = false
        func prepare() {
            guard !prepared, let ctx = CGContext(data:nil,width:800,height:400,bitsPerComponent:8,
                bytesPerRow:3200,space:CGColorSpaceCreateDeviceRGB(),
                bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.setFillColor(gray:1,alpha:1)
            ctx.fill(CGRect(x:0,y:0,width:800,height:400))
            ctx.textPosition = CGPoint(x:290,y:180)
            let text = NSAttributedString(string:"Search",attributes:[.font:CTFontCreateWithName("Helvetica" as CFString,60,nil)])
            CTLineDraw(CTLineCreateWithAttributedString(text),ctx)
            guard let image = ctx.makeImage() else { return }
            prepared = true
            _ = WingVisual.detect(image,in:CGRect(x:0,y:0,width:400,height:200),gaze:CGPoint(x:200,y:100))
        }

        func read(_ image: CGImage, crop: CGRect, gaze: CGPoint, search: Search?) -> WingVisual? {
            guard !Task.isCancelled else { return nil }
            if let search {
                return search.visual.following(image,crop:crop,gaze:gaze,expected:search.expected,
                                               radius:search.radius,verify:search.verify)
            }
            return WingVisual.detect(image,in:crop,gaze:gaze)
        }
    }

    /// Start Vision on generated pixels while the user calibrates. No screen
    /// access or clicks. Real observations still have their original deadlines.
    public static func prepareOCR() async { await Reader.shared.prepare() }

    struct Surface: Equatable {
        let pid: pid_t
        let window: CGWindowID
        let frame: CGRect
        let bundle: String
    }

    static func visible(_ rows: [[String:Any]], at point: CGPoint, pid: pid_t,
                        bundle: String, ignoring: CGWindowID?) -> Surface? {
        for row in rows {
            if let a = row[kCGWindowAlpha as String] as? Double, a <= 0 { continue }
            guard let b = row[kCGWindowBounds as String] as? [String:CGFloat],
                  let x = b["X"], let y = b["Y"], let w = b["Width"], let h = b["Height"] else { return nil }
            let frame = CGRect(x:x,y:y,width:w,height:h)
            guard frame.contains(point) else { continue }
            guard let id = row[kCGWindowNumber as String] as? CGWindowID else { return nil }
            if id == ignoring { continue }
            guard row[kCGWindowOwnerPID as String] as? pid_t == pid,
                  row[kCGWindowLayer as String] as? Int == 0,
                  point.y >= frame.minY + 28 else { return nil }
            return Surface(pid:pid,window:id,frame:frame,bundle:bundle)
        }
        return nil
    }

    /// A missing application accessibility tree is allowed. An exposed action,
    /// secure input or modal surface is never a reason to bypass the AX policy.
    @MainActor private static func inspect(_ p: CGPoint, ignoring: CGWindowID?) -> Surface? {
        guard CGPreflightScreenCaptureAccess(), AXIsProcessTrusted(),
              let app = NSWorkspace.shared.frontmostApplication, let bundle = app.bundleIdentifier,
              app.activationPolicy == .regular, app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              WingHit.permitsApp(bundle),
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],0) as? [[String:Any]],
              let surface = visible(rows,at:p,pid:app.processIdentifier,bundle:bundle,ignoring:ignoring)
        else { return nil }
        let root = AXNode.application(pid:surface.pid)
        AXUIElementSetMessagingTimeout(root.element,0.06)
        if let window = root.node(kAXFocusedWindowAttribute) {
            guard window.subrole == "AXStandardWindow", window.attr(kAXModalAttribute) as? Bool != true,
                  window.frame == surface.frame else { return nil }
        }
        if let field = root.focused, field.subrole == "AXSecureTextField" ||
            field.attr("AXProtectedContent") as? Bool == true { return nil }
        guard var node = AXNode.systemWide.element(at:p) else { return surface }
        var web = false
        for _ in 0..<32 {
            guard node.pid == surface.pid, node.attr("AXProtectedContent") as? Bool != true,
                  !node.actions.contains(kAXPressAction) else { return nil }
            let role = node.role
            if role == "AXWindow" || role == "AXApplication" { return surface }
            guard ["AXGroup","AXStaticText","AXImage","AXScrollArea","AXWebArea","AXLayoutArea",
                   "AXUnknown","AXSplitGroup","AXCanvas"].contains(role) else { return nil }
            if role == "AXWebArea" {
                guard !web else { return nil }
                web = true
                if let url = node.attr(kAXURLAttribute) as? URL, !WingHit.safeURL(url.absoluteString) { return nil }
            }
            guard let parent = node.parent else { return nil }
            node = parent
        }
        return nil
    }

    private static func capture(_ surface: Surface, crop: CGRect, gaze: CGPoint, search: Search? = nil) async -> WingVisual? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
            guard !Task.isCancelled, content.displays.count == 1, let display = content.displays.first,
                  let w = content.windows.first(where: { $0.windowID == surface.window }),
                  w.owningApplication?.processID == surface.pid, w.frame == surface.frame else { return nil }
            let filter = SCContentFilter(display:display,including:[w])
            let config = SCStreamConfiguration()
            config.sourceRect = crop
            let scale = search?.verify == false ? 1 : 2
            config.width = Int(crop.width)*scale; config.height = Int(crop.height)*scale
            config.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
            guard !Task.isCancelled else { return nil }
            return await Reader.shared.read(image,crop:crop,gaze:gaze,search:search)
        } catch { return nil }
    }

    @MainActor public static func find(gaze: CGPoint, grid: CGRect, ignoring: CGWindowID? = nil) async -> Self? {
        let began = ProcessInfo.processInfo.systemUptime
        guard let source = inspect(gaze,ignoring:ignoring) else { return nil }
        let crop = CGRect(x:gaze.x.rounded()-200,y:gaze.y.rounded()-100,width:400,height:200)
            .intersection(grid).intersection(source.frame)
        guard crop.width >= 48, crop.height >= 32,
              let result = await capture(source,crop:crop,gaze:gaze), !Task.isCancelled else { return nil }
        var hit = Self(visual:result,surface:source,sampled:began)
        hit.trajectory.add(result.frame,time:began)
        return hit.current(gaze:gaze,ignoring:ignoring) ? hit : nil
    }

    @MainActor public func tracked(gaze: CGPoint, grid: CGRect, ignoring: CGWindowID?,
                                    verify: Bool = false) async -> Self? {
        if visual.learned {
            let began = ProcessInfo.processInfo.systemUptime
            guard let (expected,radius) = trajectory.search(time:began),
                  Self.inspect(gaze,ignoring:ignoring) == surface else { return nil }
            let w: CGFloat = verify ? 400 : 192, h: CGFloat = verify ? 200 : 160
            let crop = CGRect(x:gaze.x.rounded()-w/2,y:gaze.y.rounded()-h/2,width:w,height:h)
                .intersection(grid).intersection(surface.frame)
            let search = Search(visual:visual,expected:expected,radius:radius,verify:verify)
            guard crop.width >= 48, crop.height >= 32,
                  let result = await Self.capture(surface,crop:crop,gaze:gaze,search:search),
                  !Task.isCancelled, ProcessInfo.processInfo.systemUptime-began < 0.45,
                  hypot(result.frame.midX-visual.frame.midX,result.frame.midY-visual.frame.midY)
                    <= min(72,12+(began-sampled)*360) else { return nil }
            var next = Self(visual:result,surface:surface,sampled:began)
            next.id = id
            next.trajectory = trajectory
            next.trajectory.add(result.frame,time:began)
            return next.current(gaze:gaze,ignoring:ignoring) ? next : nil
        }
        guard var next = await Self.find(gaze:gaze,grid:grid,ignoring:ignoring),
              next.surface == surface, next.visual.follows(visual),
              next.sampled - sampled < 1, ProcessInfo.processInfo.systemUptime - next.sampled < 0.5 else { return nil }
        next.id = id
        return next
    }

    @MainActor public func current(gaze: CGPoint, ignoring: CGWindowID?) -> Bool {
        let center = visual.point
        return visual.frame.insetBy(dx:-3,dy:-3).contains(gaze) &&
            Self.inspect(gaze,ignoring:ignoring) == surface && Self.inspect(center,ignoring:ignoring) == surface
    }

    @MainActor public func press(gaze: CGPoint, grid: CGRect, allowed: (CGRect) -> Bool) async -> Bool {
        guard visual.ready, allowed(visual.frame), CGEventPoster.canPost,
              let fresh = await tracked(gaze:gaze,grid:grid,ignoring:nil,verify:true), fresh.visual.ready,
              !Task.isCancelled, fresh.current(gaze:gaze,ignoring:nil), allowed(fresh.visual.frame),
              WingMotion.canPost(from:visual.frame,to:fresh.visual.frame,elapsed:fresh.sampled-sampled,
                                 latency:ProcessInfo.processInfo.systemUptime-fresh.sampled,
                                 clearance:fresh.visual.clearance) else { return false }
        return Self.post(fresh.visual.frame,point:fresh.visual.point,pid:surface.pid,poster:CGEventPoster())
    }

    static func post(_ frame: CGRect, point: CGPoint? = nil, pid: pid_t, poster: EventPoster) -> Bool {
        let p = point ?? CGPoint(x:frame.midX,y:frame.midY)
        guard pid > 0, !frame.isEmpty, frame.contains(p) else { return false }
        do {
            try poster.post(OSEvent(.mouseDown,x:p.x,y:p.y),to:.process(pid))
            try poster.post(OSEvent(.mouseUp,x:p.x,y:p.y),to:.process(pid))
            return true
        } catch { return false }
    }
}
