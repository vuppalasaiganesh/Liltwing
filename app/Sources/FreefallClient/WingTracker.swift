import Foundation
import CoreGraphics

/// A session-local, nearest-centroid pixel classifier and sparse shape template.
/// Fit once on a clear target. Never learn from a partly hidden frame.
struct WingTracker: Equatable {
    struct Pixel: Equatable {
        let r, g, b: Int
        func distance(_ p: Pixel) -> Int {
            let x = r-p.r, y = g-p.g, z = b-p.b
            return x*x + y*y + z*z
        }
    }
    struct Raster {
        let width, height: Int
        let bytes: [UInt8]
        init?(_ image: CGImage, crop: CGRect) {
            guard crop.width >= 16, crop.width <= 400, crop.height >= 16, crop.height <= 200 else { return nil }
            width = Int(crop.width); height = Int(crop.height)
            guard let ctx = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
                let data = ctx.data else { return nil }
            ctx.draw(image,in:CGRect(x:0,y:0,width:width,height:height))
            bytes = Array(UnsafeBufferPointer(start:data.assumingMemoryBound(to:UInt8.self),count:width*height*4))
        }
        func pixel(_ i: Int) -> Pixel {
            Pixel(r:Int(bytes[i*4]),g:Int(bytes[i*4+1]),b:Int(bytes[i*4+2]))
        }
    }
    struct Sample: Equatable { let x,y: Int }
    let ink, background: Pixel
    let positive, negative: [Sample]
    let size: CGSize
    let offset: CGPoint
    let clearance: Double

    private static func center(_ pixels: [Pixel]) -> Pixel {
        let n = pixels.count
        return Pixel(r:pixels.reduce(0){$0+$1.r}/n,g:pixels.reduce(0){$0+$1.g}/n,b:pixels.reduce(0){$0+$1.b}/n)
    }
    private static func classified(_ p: Pixel, ink: Pixel, background: Pixel) -> Bool {
        let d = p.distance(ink)
        return d <= 48*48 && d*2 < p.distance(background)
    }

    init?(_ image: CGImage, crop: CGRect, frame: CGRect, point: CGPoint, clearance: Double) {
        guard frame.contains(point), crop.insetBy(dx:4,dy:4).contains(frame),
              min(frame.width,frame.height) >= 12, max(frame.width,frame.height) <= 112,
              clearance >= 3, let raster = Raster(image,crop:crop) else { return nil }
        let x = Int(frame.minX-crop.minX), y = Int(frame.minY-crop.minY)
        let w = Int(frame.width), h = Int(frame.height)
        let px = Int(point.x-crop.minX), py = Int(point.y-crop.minY)
        guard px >= x+1, py >= y+1, px < x+w-1, py < y+h-1 else { return nil }
        var fg: [Pixel] = [], bg: [Pixel] = []
        for j in -1...1 { for i in -1...1 { fg.append(raster.pixel((py+j)*raster.width+px+i)) } }
        for i in stride(from:0,to:w,by:3) {
            bg.append(raster.pixel((y-3)*raster.width+x+i))
            bg.append(raster.pixel((y+h+2)*raster.width+x+i))
        }
        for j in stride(from:0,to:h,by:3) {
            bg.append(raster.pixel((y+j)*raster.width+x-3))
            bg.append(raster.pixel((y+j)*raster.width+x+w+2))
        }
        let a = Self.center(fg), b = Self.center(bg)
        guard a.distance(b) > 90*90, fg.allSatisfy({ $0.distance(a) < 30*30 }) else { return nil }
        var inside: [Sample] = [], outside: [Sample] = []
        let step = max(1,Int(ceil(sqrt(Double(w*h)/360))))
        for j in stride(from:-2,through:h+1,by:step) {
            for i in stride(from:-2,through:w+1,by:step) {
                let p = raster.pixel((y+j)*raster.width+x+i)
                if Self.classified(p,ink:a,background:b) { inside.append(Sample(x:i,y:j)) }
                else if p.distance(a) > 80*80 { outside.append(Sample(x:i,y:j)) }
            }
        }
        guard inside.count >= 20, outside.count >= 12 else { return nil }
        ink = a; background = b; positive = inside; negative = outside
        size = frame.size; offset = CGPoint(x:point.x-frame.minX,y:point.y-frame.minY)
        self.clearance = clearance
    }

    struct Match {
        let frame: CGRect
        let point: CGPoint
        let ready: Bool
    }

    /// Search only where the gaze and the predicted motion can both be true.
    /// Reject competing peaks instead of picking an overlapping lookalike.
    func locate(_ image: CGImage, crop: CGRect, gaze: CGPoint, expected: CGPoint, radius: Double) -> Match? {
        guard crop.contains(gaze), crop.insetBy(dx:-72,dy:-72).contains(expected), radius > 0, radius <= 72,
              let r = Raster(image,crop:crop) else { return nil }
        let w = Int(size.width), h = Int(size.height)
        let gx = Int(gaze.x-crop.minX), gy = Int(gaze.y-crop.minY)
        let ex = Int(expected.x-crop.minX-size.width/2), ey = Int(expected.y-crop.minY-size.height/2)
        let d = Int(radius)
        let x0 = max(2,gx-w,ex-d), x1 = min(r.width-w-2,gx,ex+d)
        let y0 = max(2,gy-h,ey-d), y1 = min(r.height-h-2,gy,ey+d)
        guard x0 <= x1, y0 <= y1 else { return nil }
        let mask: [UInt8] = (0..<(r.width*r.height)).map { Self.classified(r.pixel($0),ink:ink,background:background) ? 1 : 0 }
        let pos = positive.map { $0.y*r.width+$0.x }, neg = negative.map { $0.y*r.width+$0.x }
        func score(_ x:Int,_ y:Int) -> Double {
            let base = y*r.width+x
            var n = 0
            for i in pos { n += Int(mask[base+i]) }
            if n*2 < pos.count { return 0 }
            var extra = 0
            for i in neg { extra += Int(mask[base+i]) }
            return Double(n)/Double(pos.count) - 0.65*Double(extra)/Double(neg.count)
        }
        var best = 0.0, bx = x0, by = y0
        var peaks: [(Int,Int,Double)] = []
        for j in stride(from:y0,through:y1,by:2) {
            for i in stride(from:x0,through:x1,by:2) {
                let s = score(i,j)
                if s > 0.54 { peaks.append((i,j,s)) }
                if s > best { best = s; bx = i; by = j }
            }
        }
        let cx = bx, cy = by
        for j in max(cy-2,y0)...min(cy+2,y1) {
            for i in max(cx-2,x0)...min(cx+2,x1) {
                let s = score(i,j)
                if s > best { best = s; bx = i; by = j }
            }
        }
        guard best >= 0.72 else { return nil }
        // A stride-two scan can undershoot the second peak by one pixel.
        // Compare both candidates at native resolution before accepting either.
        for (x,y,coarse) in peaks where coarse >= best-0.26 {
            guard abs(x-bx) > max(3,w/5) || abs(y-by) > max(3,h/5) else { continue }
            for j in max(y-1,y0)...min(y+1,y1) {
                for i in max(x-1,x0)...min(x+1,x1) {
                    if score(i,j) >= best-0.10 { return nil }
                }
            }
        }
        let frame = CGRect(x:crop.minX+CGFloat(bx),y:crop.minY+CGFloat(by),width:size.width,height:size.height)
        let point = CGPoint(x:frame.minX+offset.x,y:frame.minY+offset.y)
        let hit = (by+Int(offset.y))*r.width+bx+Int(offset.x)
        var clear = best >= 0.965
        let margin = min(5,Int(clearance)-2)
        for dy in -margin...margin {
            for dx in -margin...margin {
                let i = hit+dy*r.width+dx
                if !mask.indices.contains(i) || mask[i] == 0 { clear = false }
            }
        }
        return Match(frame:frame,point:point,ready:clear)
    }
}

/// Fit a short constant-velocity model with least squares. Predictions only
/// narrow the search. The click position must come from a fresh observation.
struct WingTrajectory {
    private var history: [(Double,CGPoint)] = []
    mutating func add(_ frame: CGRect, time: Double) {
        if let last = history.last, time <= last.0 || time-last.0 > 0.65 { history.removeAll() }
        history.append((time,CGPoint(x:frame.midX,y:frame.midY)))
        if history.count > 4 { history.removeFirst() }
    }
    func search(time: Double) -> (CGPoint,Double)? {
        guard let last = history.last, time >= last.0, time-last.0 <= 0.65 else { return nil }
        let age = time-last.0
        guard history.count >= 2 else { return (last.1,min(64,12+age*320)) }
        let mean = history.reduce(0.0){$0+$1.0}/Double(history.count)
        var xx = 0.0, x = 0.0, y = 0.0
        for (t,p) in history {
            xx += (t-mean)*(t-mean)
            x += (t-mean)*(p.x-last.1.x)
            y += (t-mean)*(p.y-last.1.y)
        }
        guard xx > 0.00001 else { return nil }
        let scale = min(age/xx,64/max(0.000001,hypot(x,y)))
        // Include a sudden stop in the search when velocity was high.
        let radius = max(min(36,12+age*60),hypot(x,y)*scale+2)
        return (CGPoint(x:last.1.x+x*scale,y:last.1.y+y*scale),radius)
    }
}
