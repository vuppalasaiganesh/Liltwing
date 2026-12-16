import Foundation
import CoreGraphics

/// Segment isolated, contrasting symbols against a locally uniform background.
/// All geometry below uses top-left display points, independent of Retina scale.
struct WingGlyph {
    let frame: CGRect
    let point: CGPoint
    let clearance: Int
    let fill: Double

    static func detect(_ image: CGImage, crop: CGRect, gaze: CGPoint) -> Self? {
        guard crop.contains(gaze), crop.width >= 24, crop.height >= 24 else { return nil }
        let area = CGRect(x:gaze.x.rounded()-80, y:gaze.y.rounded()-80, width:160,height:160)
            .intersection(crop)
        let w = Int(area.width), h = Int(area.height)
        let sx = CGFloat(image.width)/crop.width, sy = CGFloat(image.height)/crop.height
        let region = CGRect(x:(area.minX-crop.minX)*sx,y:(area.minY-crop.minY)*sy,
                            width:area.width*sx,height:area.height*sy)
        guard w >= 24, h >= 24, let detail = image.cropping(to:region),
              let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                                  space:CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let memory = ctx.data else { return nil }
        ctx.draw(detail,in:CGRect(x:0,y:0,width:w,height:h))
        let bytes = memory.assumingMemoryBound(to:UInt8.self)
        var border: [Int] = []
        for x in 0..<w { border += [x, (h-1)*w+x] }
        for y in 1..<(h-1) { border += [y*w, y*w+w-1] }
        let base = (0..<3).map { c in border.map { Int(bytes[4*$0+c]) }.sorted()[border.count/2] }
        func contrast(_ i: Int) -> Int {
            let j = i*4
            return max(abs(Int(bytes[j])-base[0]),abs(Int(bytes[j+1])-base[1]),abs(Int(bytes[j+2])-base[2]))
        }
        guard border.filter({ contrast($0) < 24 }).count * 5 >= border.count * 4 else { return nil }
        var mask = (0..<(w*h)).map { contrast($0) >= 58 && bytes[$0*4+3] >= 200 }
        var candidates: [WingGlyph] = []
        let directions = [-w-1,-w,-w+1,-1,1,w-1,w,w+1]
        for seed in mask.indices where mask[seed] {
            var queue = [seed], i = 0, clipped = false
            var left = w, top = h, right = 0, bottom = 0
            mask[seed] = false
            while i < queue.count {
                let p = queue[i], x = p % w, y = p / w
                i += 1
                left = min(left,x); top = min(top,y); right = max(right,x); bottom = max(bottom,y)
                if x == 0 || x == w-1 || y == 0 || y == h-1 { clipped = true; continue }
                for delta in directions where mask[p+delta] {
                    mask[p+delta] = false
                    queue.append(p+delta)
                }
            }
            let frame = CGRect(x:area.minX+CGFloat(left), y:area.minY+CGFloat(top),
                               width:CGFloat(right-left+1),height:CGFloat(bottom-top+1))
            guard !clipped, frame.insetBy(dx:-5,dy:-5).contains(gaze), queue.count >= 60,
                  min(frame.width,frame.height) >= 12, max(frame.width,frame.height) <= 128,
                  CGFloat(queue.count) >= frame.width*frame.height*0.09 else { continue }
            // A distance transform picks a thick interior pixel, even for hollow
            // or concave shapes whose bounding-box center is background.
            var depth = [Int](repeating:0,count:w*h)
            for p in queue { depth[p] = 999 }
            var edge: [Int] = []
            for p in queue where directions.contains(where:{ depth[p+$0] == 0 }) {
                depth[p] = 1; edge.append(p)
            }
            i = 0
            while i < edge.count {
                let p = edge[i]; i += 1
                for d in directions where depth[p+d] == 999 {
                    depth[p+d] = depth[p]+1; edge.append(p+d)
                }
            }
            let best = queue.max { a,b in
                if depth[a] != depth[b] { return depth[a] < depth[b] }
                func distance(_ p: Int) -> Double {
                    hypot(area.minX+CGFloat(p%w)+0.5-frame.midX,area.minY+CGFloat(p/w)+0.5-frame.midY)
                }
                return distance(a) > distance(b)
            }!
            guard depth[best] >= 3 else { continue }
            let point = CGPoint(x:area.minX+CGFloat(best%w)+0.5,y:area.minY+CGFloat(best/w)+0.5)
            candidates.append(Self(frame:frame,point:point,clearance:depth[best],
                                        fill:Double(queue.count)/(frame.width*frame.height)))
        }
        return candidates.count == 1 ? candidates[0] : nil
    }
}
