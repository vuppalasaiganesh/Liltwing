import CoreImage
import Foundation
import FreefallCore

/// Single-session, serial client. If a worker dies, end the session instead of
/// mixing landmark coordinate systems under an already fitted gaze map.
final class WingLandmarks {
    struct Measurement {
        var eyes: WingEyes?
        var ratio: Double?
        var extensions: [Double] = []
    }
    private let worker = Process()
    private let input = Pipe(), output = Pipe()
    private let context = CIContext(options:[.cacheIntermediates:false])
    private var pixels = [UInt8](repeating:0,count:640*360*4)
    private var reply = [Float](repeating:0,count:1003)
    private let color = CGColorSpaceCreateDeviceRGB()
    private var first = true
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    static var contents: URL { Bundle.main.bundleURL.appendingPathComponent("Contents") }
    static var bundled: Bool {
        FileManager.default.isExecutableFile(atPath:contents.appendingPathComponent("MacOS/landmarks").path)
    }

    init?(root: URL = WingLandmarks.contents) {
        worker.executableURL = root.appendingPathComponent("MacOS/landmarks")
        worker.arguments = ["Frameworks/libmediapipe.dylib","Resources/face.task","Resources/hand.task",
                            "Frameworks/libonnxruntime.dylib","Resources/gaze.onnx"]
            .map { root.appendingPathComponent($0).path }
        worker.standardInput = input
        worker.standardOutput = output
        worker.standardError = FileHandle.nullDevice
        worker.environment = ["PATH":"/usr/bin:/bin"]
        do { try worker.run() } catch { return nil }
        let fd = input.fileHandleForWriting.fileDescriptor
        guard fcntl(fd,F_SETNOSIGPIPE,1) == 0,
              fcntl(fd,F_SETFL,O_NONBLOCK) == 0 else { stop(); return nil }
        var byte: UInt8 = 0
        let ok = withUnsafeMutableBytes(of:&byte) { exchange($0,writing:false,until:now+6) }
        guard ok, byte == 1 else { stop(); return nil }
    }
    func stop() {
        try? input.fileHandleForWriting.close()
        if worker.isRunning { worker.terminate() }
    }
    deinit { stop() }

    private func exchange(_ bytes: UnsafeMutableRawBufferPointer, writing: Bool, until: Double) -> Bool {
        let file = writing ? input.fileHandleForWriting : output.fileHandleForReading
        var item = pollfd(fd:file.fileDescriptor,events:Int16(writing ? POLLOUT : POLLIN),revents:0)
        var offset = 0
        while offset < bytes.count {
            let remaining = until-now
            guard remaining > 0, poll(&item,1,Int32(remaining*1000)) > 0,
                  item.revents & item.events != 0 else { return false }
            let ptr = bytes.baseAddress!.advanced(by:offset)
            let n = writing ? Darwin.write(item.fd,ptr,bytes.count-offset) : Darwin.read(item.fd,ptr,bytes.count-offset)
            if n < 0 && (errno == EINTR || errno == EAGAIN) { continue }
            guard n > 0 else { return false }
            offset += n
        }
        return true
    }

    func measure(_ frame: CIImage) -> Measurement? {
        let bounds = frame.extent
        guard !bounds.isEmpty, bounds.isFiniteRect, worker.isRunning else { return nil }
        let scale = min(640/bounds.width,360/bounds.height)
        let transform = CGAffineTransform(a:scale,b:0,c:0,d:scale,
                                          tx:320-bounds.midX*scale,ty:180-bounds.midY*scale)
        let image = frame.transformed(by:transform).composited(over:CIImage(color:.black))
        let deadline = now + (first ? 3 : 0.8)
        first = false
        let ctx = context, space = color
        pixels.withUnsafeMutableBytes { raw in
            ctx.render(image,toBitmap:raw.baseAddress!,rowBytes:2560,
                       bounds:CGRect(x:0,y:0,width:640,height:360),format:.RGBA8,colorSpace:space)
        }
        guard pixels.withUnsafeMutableBytes({ exchange($0,writing:true,until:deadline) }),
              reply.withUnsafeMutableBytes({ exchange($0,writing:false,until:deadline) }) else { return nil }
        return Self.decode(reply)
    }

    static func decode(_ data: [Float]) -> Measurement {
        var result = Measurement()
        guard data.count == 1003, data.allSatisfy({ $0.isFinite }) else { return result }
        func p(_ i: Int, _ start: Int = 2) -> CGPoint {
            CGPoint(x:Double(data[start+2*i])*640,y:Double(data[start+2*i+1])*360)
        }
        func eye(_ left: Int,_ right: Int,_ top: Int,_ bottom: Int,_ iris: Int) -> (Double,Double,Double,Double)? {
            // Express pupil displacement in the eye's rotated coordinate system.
            let a = p(left), b = p(right), c = p(iris)
            let dx = b.x-a.x, dy = b.y-a.y, d = dx*dx+dy*dy
            guard d > 12*12, dx > 0 else { return nil }
            func vertical(_ q: CGPoint) -> Double { ((q.y-a.y)*dx-(q.x-a.x)*dy)/d }
            let x = ((c.x-a.x)*dx+(c.y-a.y)*dy)/d
            let high = vertical(p(top)), low = vertical(p(bottom))
            let y = vertical(c)
            guard low-high > 0.09, (0.1...0.9).contains(x), y >= high, y <= low else { return nil }
            return (Double(x),y,low-high,(y-high)/(low-high))
        }
        if data[0] == 1, data[1000] == 1, abs(data[1001]) < 1.4, abs(data[1002]) < 1.4,
           let a = eye(33,133,159,145,468), let b = eye(362,263,386,374,473),
           abs(a.0-b.0) < 0.32, abs(a.1-b.1) < 0.15 {
            let width = (p(454).x-p(234).x)/640
            let center = p(168)
            if (0.10...0.95).contains(width), (0...640).contains(center.x), (0...360).contains(center.y) {
                // Use only learned yaw/pitch for the screen fit. Landmarks
                // gate blinks and head movement, never supply a fallback angle.
                result.eyes = WingEyes(Double(data[1001]),Double(data[1002]),center.x/640,center.y/360,width)
            }
        }
        if data[1] == 1 {
            func span(_ i: Int,_ j: Int) -> Double {
                let a = p(i,958), b = p(j,958)
                return hypot(a.x-b.x,a.y-b.y)
            }
            let palm = span(5,17)
            func visible(_ i: Int) -> Bool {
                let point = p(i,958)
                return (1..<639).contains(point.x) && (1..<359).contains(point.y)
            }
            // A cropped wrist does not invalidate a fully visible pinch.
            // Keep wrist-dependent palm gestures gated independently.
            if [4,8,5,9,17].allSatisfy(visible) && palm > 18 {
                result.ratio = span(4,8)/palm
            }
            if result.ratio != nil && visible(0) && span(0,9) > 18 {
                for tip in [8,12,16,20] where span(0,tip-2) > 11 {
                    result.extensions.append(span(0,tip)/span(0,tip-2))
                }
            }
        }
        return result
    }
}

private extension CGRect {
    var isFiniteRect: Bool { width.isFinite && height.isFinite && midX.isFinite && midY.isFinite }
}
